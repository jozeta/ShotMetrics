import AVFoundation
import Foundation
import Observation
import ShotMetricsCore

/// One session's times and scores, and what the user does with them. Every change is saved at once and can be undone.
@MainActor
@Observable
final class EditorModel {
    enum State {
        case analysing
        case ready
        case failed(any Error)
    }

    /// Everything that undo brings back.
    private struct Version: Equatable {
        var document: SessionDocument
        var division: Division?
    }

    private(set) var state = State.analysing
    private(set) var document = SessionDocument()
    private(set) var division: Division?
    private(set) var video: URL?
    /// Length of the whole video in seconds.
    private(set) var duration = 0.0
    private(set) var peaks: WaveformPeaks?
    var selection: MarkerReference?
    /// Dragged markers jump to the start of a sound when they come close.
    var snaps = true
    /// Follows the sliders. The shots change at once; `saveSettings` stores them.
    var settings = DetectionSettings() {
        didSet {
            if settings != oldValue, !isRestoring { detect() }
        }
    }
    /// The last change is on screen but could not be stored.
    var saveError: (any Error)?

    private let session: Session
    private let store: SessionStore
    private let analyser: RecordingAnalyser
    private let detector = SignalShotDetector()
    private var analysis: SoundAnalysis?
    private var history = EditHistory(Version(document: SessionDocument()))
    /// The settings come from a saved version, whose shots are already right.
    private var isRestoring = false

    init(session: Session, store: SessionStore, analyser: RecordingAnalyser = .standard) {
        self.session = session
        self.store = store
        self.analyser = analyser
    }

    func load() async {
        guard analysis == nil else { return }
        state = .analysing
        do {
            var loaded = try store.document(of: session)
            guard let video = try store.originalVideo(of: session) else { throw CocoaError(.fileNoSuchFile) }
            let measurements = try await analyser.measure(video, id: session.id)
            let length = try await AVURLAsset(url: video).load(.duration).seconds
            let isFirstTime = loaded.audio == nil
            loaded.audio = measurements.analysis.timeline
            analysis = measurements.analysis
            peaks = measurements.peaks
            duration = length.isFinite ? length : 0
            self.video = video
            show(Version(document: loaded, division: session.division))
            if isFirstTime {
                detect()
                save(currentVersion)
            }
            // Finding the shots isn't something the user did, so it can't be undone.
            history = EditHistory(currentVersion)
            state = .ready
        } catch is CancellationError {
            // The screen was closed. The next visit starts over.
        } catch {
            state = .failed(error)
        }
    }

    // MARK: What is shown

    /// Shots that can't be timed, because there is no beep or because they came before it.
    var shotsWithoutTime: [Shot] {
        Self.shotsWithoutTime(in: document.markers)
    }

    static func shotsWithoutTime(in track: MarkerTrack) -> [Shot] {
        guard let timing = RunTiming(track) else { return track.shots }
        let early = Set(timing.shotsBeforeBeep)
        return track.shots.filter { early.contains($0.id) }
    }

    /// Other tones that could be the start signal.
    var otherBeeps: [BeepCandidate] {
        analysis?.beepCandidates.filter { $0.position != document.markers.beep?.position } ?? []
    }

    var scoreSummary: ScoreSummary { document.score(in: division) }

    var selectedSeconds: Double? {
        selection.flatMap(document.markers.position(of:)).map(seconds(of:))
    }

    func shot(_ id: Shot.ID) -> Shot? {
        document.markers.shots.first { $0.id == id }
    }

    /// Seconds into the video.
    func seconds(of position: AudioPosition) -> Double {
        document.audio?.assetSeconds(of: position) ?? 0
    }

    func position(atSeconds seconds: Double) -> AudioPosition? {
        guard let position = document.audio?.position(atAssetSeconds: seconds) else { return nil }
        // The picture can start before the sound does.
        return max(position, AudioPosition(sampleIndex: 0, sampleRate: position.sampleRate))
    }

    /// The next or previous marker, seen from the playhead.
    func step(forward: Bool, fromSeconds playhead: Double) -> MarkerReference? {
        // The player doesn't stop exactly where it was told to, so close to the selected marker counts as on it.
        let isOnSelection = selectedSeconds.map { abs($0 - playhead) < 0.02 } ?? false
        let start = isOnSelection ? selection.flatMap(document.markers.position(of:)) : position(atSeconds: playhead)
        guard let start else { return nil }
        return forward ? document.markers.marker(after: start) : document.markers.marker(before: start)
    }

    /// Where a marker lands when it is let go.
    func target(for marker: MarkerReference, near position: AudioPosition, within seconds: Double) -> AudioPosition {
        guard snaps, let analysis else { return position }
        let sounds = marker == .beep ? analysis.beepCandidates.map(\.position) : analysis.shotCandidates.map(\.position)
        return position.snapped(to: sounds, within: seconds)
    }

    // MARK: Markers

    func nudge(byMilliseconds milliseconds: Int) {
        guard let selection, let position = document.markers.position(of: selection) else { return }
        move(selection, to: position.moved(byMilliseconds: milliseconds))
    }

    func move(_ marker: MarkerReference, to position: AudioPosition) {
        document.markers.move(marker, to: position)
        // A moved suggestion has become a shot.
        if case .suggestion(let id) = marker { selection = .shot(id) }
        // Another beep means another start of the run, so other sounds count.
        if marker == .beep { detect() }
        commit()
    }

    func addShot(atSeconds seconds: Double) {
        guard let position = position(atSeconds: seconds) else { return }
        selection = .shot(document.markers.addShot(at: position))
        // An uncertain sound in the same place is now a shot.
        detect()
        commit()
    }

    func setBeep(atSeconds seconds: Double) {
        guard let position = position(atSeconds: seconds) else { return }
        chooseBeep(at: position)
    }

    func chooseBeep(at position: AudioPosition) {
        document.markers.setBeep(at: position)
        selection = .beep
        detect()
        commit()
    }

    /// Removes a shot or ignores a suggestion. The beep can only be moved, because every time depends on it.
    func removeSelected() {
        switch selection {
        case .shot(let id): removeShot(id)
        case .suggestion(let id): dismissSuggestion(id)
        case .beep, nil: break
        }
    }

    func removeShot(_ id: Shot.ID) {
        document.markers.removeShot(id)
        // A shot right after a noise only counts once the noise is gone.
        detect()
        commit()
    }

    func acceptSuggestion(_ id: Marker.ID) {
        document.markers.acceptSuggestion(id)
        selection = .shot(id)
        commit()
    }

    func dismissSuggestion(_ id: Marker.ID) {
        document.markers.dismissSuggestion(id)
        commit()
    }

    // MARK: Score, trim and settings

    /// Scores the selected shot and goes on to the next one. The same score again takes it away.
    func score(_ score: ShotScore) {
        guard case .shot(let id) = selection, let shot = shot(id) else { return }
        let isRemoving = shot.score == score
        document.markers.setScore(isRemoving ? nil : score, for: id)
        if !isRemoving, case .shot(let next) = document.markers.marker(after: shot.marker.position) {
            selection = .shot(next)
        }
        commit()
    }

    func apply(_ details: RunDetails) {
        details.apply(to: &document)
        division = details.division
        commit()
    }

    func trimStart(atSeconds seconds: Double) {
        document.trimStart(at: seconds, duration: duration)
        commit()
    }

    func trimEnd(atSeconds seconds: Double) {
        document.trimEnd(at: seconds, duration: duration)
        commit()
    }

    func removeTrim() {
        document.trim = nil
        commit()
    }

    func saveSettings() {
        commit()
    }

    // MARK: Undo

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func undo() {
        history.undo()
        restore()
    }

    func redo() {
        history.redo()
        restore()
    }

    private func restore() {
        show(history.current)
        save(history.current)
    }

    // MARK: Keeping it together

    private var currentVersion: Version { Version(document: document, division: division) }

    private func show(_ version: Version) {
        document = version.document
        division = version.division
        isRestoring = true
        settings = version.document.detection ?? DetectionSettings()
        isRestoring = false
        dropLostSelection()
    }

    private func dropLostSelection() {
        if let selection, document.markers.position(of: selection) == nil { self.selection = nil }
    }

    private func commit() {
        if settings != document.detection ?? DetectionSettings() { document.detection = settings }
        dropLostSelection()
        guard currentVersion != history.current else { return }
        history.record(currentVersion)
        save(currentVersion)
    }

    private func detect() {
        guard let analysis else { return }
        let beep = document.markers.beep
        let chosenBeep = beep?.origin == .detected ? nil : beep?.position
        document.markers.apply(detector.pickMarkers(
            from: analysis, settings: settings, startingAt: chosenBeep,
            ignoring: document.markers.dismissedDetections
        ))
        dropLostSelection()
    }

    private func save(_ version: Version) {
        do {
            try store.save(version.document, division: version.division, to: session)
        } catch {
            saveError = error
        }
    }
}

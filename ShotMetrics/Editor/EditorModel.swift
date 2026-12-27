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
        var names = RunNames()
        /// What was selected just before and after the change that led here. Undo and redo go back to it, so that the
        /// next score lands on the shot the user is thinking of.
        var selectedBefore: MarkerReference?
        var selectedAfter: MarkerReference?

        /// A selection alone is not a change, and how the video is exported isn't something to undo.
        static func == (left: Version, right: Version) -> Bool {
            var document = left.document
            document.export = right.document.export
            return document == right.document && left.division == right.division && left.names == right.names
        }
    }

    private(set) var state = State.analysing
    private(set) var document = SessionDocument()
    private(set) var division: Division?
    private(set) var names = RunNames()
    private(set) var video: URL?
    /// `nil` if the picture can't be read. The times can still be edited then.
    private(set) var source: VideoSource?
    /// Length of the whole video in seconds.
    private(set) var duration = 0.0
    private(set) var peaks: WaveformPeaks?
    private(set) var selection: MarkerReference?
    /// Counts up with every selection, so that choosing the same marker again also brings the video back to it.
    private(set) var focusRequests = 0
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

    let session: Session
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
            source = try? await VideoSource(video)
            show(Version(document: loaded, division: session.division, names: RunNames(session)))
            if isFirstTime {
                detect()
                save(currentVersion)
            }
            // Finding the shots isn't something the user did, so it can't be undone.
            history = EditHistory(currentVersion)
            self.video = video
            state = .ready
        } catch is CancellationError {
            // The screen was closed. The next visit starts over.
        } catch {
            state = .failed(error)
        }
    }

}

// MARK: - What is shown

extension EditorModel {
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
        document.audio.map { insideVideo($0.position(atAssetSeconds: seconds)) }
    }

    private func insideVideo(_ position: AudioPosition) -> AudioPosition {
        // The picture can start before the sound does.
        let start = AudioPosition(sampleIndex: 0, sampleRate: position.sampleRate)
        guard duration > 0, let end = document.audio?.position(atAssetSeconds: duration) else { return max(position, start) }
        return max(min(position, end), start)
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
        // A sound that already is another shot can't be this one too.
        let sounds = marker == .beep ? analysis.beepCandidates.map(\.position) : analysis.shotCandidates.map(\.position).filter {
            guard let taken = document.markers.shot(at: $0) else { return true }
            return marker == .shot(taken)
        }
        return position.snapped(to: sounds, within: seconds)
    }

}

// MARK: - Changes

extension EditorModel {
    func select(_ marker: MarkerReference?) {
        selection = marker
        focusRequests += 1
    }

    func nudge(byMilliseconds milliseconds: Int) {
        guard let selection, let position = document.markers.position(of: selection) else { return }
        move(selection, to: position.moved(byMilliseconds: milliseconds))
    }

    func move(_ marker: MarkerReference, to position: AudioPosition) {
        edit {
            document.markers.move(marker, to: insideVideo(position))
            // A moved suggestion has become a shot.
            if case .suggestion(let id) = marker { selection = .shot(id) }
            // Another beep means another start of the run, so other sounds count.
            if marker == .beep { detect() }
        }
    }

    /// Selects the shot that is there already, if there is one.
    func addShot(atSeconds seconds: Double) {
        guard let position = position(atSeconds: seconds) else { return }
        if let existing = document.markers.shot(at: position) {
            select(.shot(existing))
        } else {
            edit { selection = .shot(document.markers.addShot(at: position)) }
        }
    }

    func setBeep(atSeconds seconds: Double) {
        guard let position = position(atSeconds: seconds) else { return }
        chooseBeep(at: position)
    }

    func chooseBeep(at position: AudioPosition) {
        edit {
            document.markers.setBeep(at: position)
            selection = .beep
            detect()
        }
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
        edit {
            document.markers.removeShot(id)
            // A shot right after a noise only counts once the noise is gone.
            detect()
        }
    }

    func acceptSuggestion(_ id: Marker.ID) {
        edit {
            document.markers.acceptSuggestion(id)
            selection = .shot(id)
        }
    }

    func dismissSuggestion(_ id: Marker.ID) {
        edit { document.markers.dismissSuggestion(id) }
    }

    // MARK: Score, trim and settings

    /// Scores the selected shot and goes on to the next one. The same score again takes it away.
    func score(_ score: ShotScore) {
        guard case .shot(let id) = selection, let shot = shot(id) else { return }
        let isRemoving = shot.score == score
        edit {
            document.markers.setScore(isRemoving ? nil : score, for: id)
            if !isRemoving, case .shot(let next) = document.markers.marker(after: shot.marker.position) {
                selection = .shot(next)
            }
        }
    }

    func apply(_ details: RunDetails) {
        edit {
            details.apply(to: &document)
            division = details.division
            names = details.names.trimmed
        }
    }

    func trimStart(atSeconds seconds: Double) {
        edit { document.trimStart(at: seconds, duration: duration) }
    }

    func trimEnd(atSeconds seconds: Double) {
        edit { document.trimEnd(at: seconds, duration: duration) }
    }

    func removeTrim() {
        edit { document.trim = nil }
    }

    /// - Parameter isFinal: false while the user is still dragging or typing. It is shown, but not yet saved.
    func setOverlay(_ template: OverlayTemplate, isFinal: Bool = true) {
        document.overlay = template
        if isFinal { edit {} }
    }

    func setNames(_ new: RunNames) {
        edit { names = new.trimmed }
    }

    func setExport(_ settings: ExportSettings) {
        document.export = settings
        save(currentVersion)
    }

    /// Stores what the sliders have changed.
    func saveSettings() {
        edit {}
    }

    /// Every change goes through here, so that all of them are saved and can be undone.
    private func edit(_ change: () -> Void) {
        let before = selection
        change()
        if settings != document.detection ?? DetectionSettings() { document.detection = settings }
        dropLostSelection()
        var version = currentVersion
        version.selectedBefore = before
        version.selectedAfter = selection
        guard version != history.current else { return }
        history.record(version)
        save(version)
    }

    // MARK: Undo

    var undoCount: Int { history.undoCount }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func undo() {
        guard canUndo else { return }
        let marker = history.current.selectedBefore
        history.undo()
        restore(selecting: marker)
    }

    func redo() {
        guard canRedo else { return }
        history.redo()
        restore(selecting: history.current.selectedAfter)
    }

    private func restore(selecting marker: MarkerReference?) {
        selection = marker
        var version = history.current
        version.document.export = document.export
        show(version)
        save(version)
    }

    // MARK: Keeping it together

    private var currentVersion: Version { Version(document: document, division: division, names: names) }

    private func show(_ version: Version) {
        document = version.document
        division = version.division
        names = version.names
        isRestoring = true
        settings = version.document.detection ?? DetectionSettings()
        isRestoring = false
        dropLostSelection()
    }

    private func dropLostSelection() {
        if let selection, document.markers.position(of: selection) == nil { self.selection = nil }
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
            try store.save(version.document, division: version.division, names: version.names, to: session)
        } catch {
            saveError = error
        }
    }
}

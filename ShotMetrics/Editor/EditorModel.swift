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
    /// Changed through `edit`, which saves it.
    var document = SessionDocument()
    private(set) var division: Division?
    private(set) var names = RunNames()
    private(set) var video: URL?
    /// `nil` if the picture can't be read. The times can still be edited then.
    private(set) var source: VideoSource?
    /// Length of the whole video in seconds.
    private(set) var duration = 0.0
    private(set) var peaks: WaveformPeaks?
    private(set) var selection: MarkerReference? {
        didSet {
            marksOtherBeeps = selection == .beep
            // Only shots have a score.
            guard case .shot = selection else { return isScoring = false }
        }
    }
    /// While the beep is selected, and while the user then looks around for a better one.
    private(set) var marksOtherBeeps = false
    /// Counts up with every selection, so that choosing the same marker again also brings the video back to it.
    private(set) var focusRequests = 0
    /// The timeline shows the whole video with a handle at each end.
    var isTrimming = false {
        didSet { if isTrimming { isScoring = false } }
    }
    /// What is kept while a handle is being dragged. Stored as the trim when it is let go.
    var draggedTrim: ClosedRange<Double>?
    /// The score buttons lie over the timeline.
    var isScoring = false
    /// Dragged markers jump to the start of a sound when they come close.
    var snaps = true
    /// Follows the sliders. The shots change at once; `saveSettings` stores them.
    var settings = DetectionSettings() {
        didSet {
            if settings != oldValue, !isRestoring { detect() }
        }
    }
    private var isReady: Bool { if case .ready = state { true } else { false } }
    /// The last change is on screen but could not be stored.
    var saveError: (any Error)?

    let session: Session
    let store: SessionStore
    let voiced = VoicedVideo()
    private let analyser: RecordingAnalyser
    let detector = SignalShotDetector()
    /// Until the video gets a design of its own. Read once, as the user's templates are files.
    let standardOverlay = StandardOverlay.chosen
    private(set) var analysis: SoundAnalysis?
    private var history = EditHistory(Version(document: SessionDocument()))
    /// The settings come from a saved version, whose shots are already right.
    private var isRestoring = false

    init(session: Session, store: SessionStore, analyser: RecordingAnalyser = .standard) {
        self.session = session
        self.store = store
        self.analyser = analyser
    }

    func load() async {
        guard analysis == nil, !isReady else { return }
        state = .analysing
        do {
            var loaded = try store.document(of: session)
            // The times are all there is.
            if session.videoIsRemoved {
                show(Version(document: loaded, division: session.division, names: RunNames(session)))
                history = EditHistory(currentVersion)
                state = .ready
                return
            }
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
            voiced.follow(source, spoken)
            await voiced.waitUntilMade()
            self.video = video
            state = .ready
        } catch is CancellationError {
            // The screen was closed. The next visit starts over.
        } catch {
            state = .failed(error)
        }
    }

}

// MARK: - Changes

extension EditorModel {
    func select(_ marker: MarkerReference?) {
        selection = marker
        focusRequests += 1
    }

    /// The user looks at another place in the video, so what can be done is about that place and no longer about the marker.
    /// While shots are scored it is, and the user only looks around.
    func leaveMarker() {
        guard selection != nil, !isScoring else { return }
        let marked = marksOtherBeeps
        select(nil)
        marksOtherBeeps = marked
    }

    func nudge(byMilliseconds milliseconds: Int) {
        guard let selection, let position = document.markers.position(of: selection) else { return }
        move(selection, to: position.moved(byMilliseconds: milliseconds))
    }

    func move(_ marker: MarkerReference, to position: AudioPosition) {
        let countedBefore = countedShots
        edit {
            document.markers.move(marker, to: insideVideo(position))
            // A moved suggestion has become a shot.
            if case .suggestion(let id) = marker {
                selection = .shot(id)
                recount()
            } else if countedShots != countedBefore {
                // Past the beep a shot gets a time, and before it, it has none.
                recount()
            }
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
            edit {
                selection = .shot(document.markers.addShot(at: position))
                recount()
            }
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
            recount()
        }
    }

    func dismissSuggestion(_ id: Marker.ID) {
        edit { document.markers.dismissSuggestion(id) }
    }

    /// The times of a real timer. The shots are known then, so they are not searched for again.
    func apply(_ match: TimerMatch) {
        edit {
            document.markers = match.track
            isRestoring = true
            settings.shotCount = nil
            isRestoring = false
            isScoring = false
        }
    }

    // MARK: Score, trim and settings

    /// Of the shots with a time, as in the list.
    var scoredShots: Int { document.timing?.shots.count { shot($0.id)?.score != nil } ?? 0 }

    func startScoring(_ id: Shot.ID) {
        guard shot(id) != nil else { return }
        isTrimming = false
        select(.shot(id))
        isScoring = true
    }

    /// Scores the selected shot and goes on to the next one. The same score again takes it away.
    func score(_ score: ShotScore) {
        guard case .shot(let id) = selection, let shot = shot(id) else { return }
        let isRemoving = shot.score == score
        edit {
            document.markers.setScore(isRemoving ? nil : score, for: id)
            guard !isRemoving else { return }
            if let next = document.markers.shots.first(where: { $0.marker.position > shot.marker.position }) {
                selection = .shot(next.id)
            } else {
                isScoring = false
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

    func setTrim(_ range: ClosedRange<Double>) {
        edit { document.setTrim(range, duration: duration) }
    }

    func trimToRun() {
        if let range = document.runRange(duration: duration) { setTrim(range) }
    }

    func removeTrim() {
        edit { document.trim = nil }
    }

    /// - Parameter isFinal: false while the user is still dragging or typing. It is shown, but not yet saved.
    func setOverlay(_ template: OverlayTemplate, isFinal: Bool) {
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
    func edit(_ change: () -> Void) {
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
        voiced.follow(source, spoken)
    }

    // MARK: Undo

    var historyPosition: Int { history.position }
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
        voiced.follow(source, spoken)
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

    /// With a known number of shots, one that the user adds takes the place of the least likely.
    private func recount() {
        if settings.shotCount != nil { detect() }
    }

    private func detect() {
        guard let analysis else { return }
        let beep = document.markers.beep
        let chosenBeep = beep?.origin == .detected ? nil : beep?.position
        document.markers.apply(detector.pickMarkers(
            from: analysis, settings: settings, startingAt: chosenBeep,
            ignoring: document.markers.dismissedDetections, keeping: document.markers.shotsLeftAlone.map(\.marker)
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

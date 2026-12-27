import Foundation
import Observation
import ShotMetricsCore

/// One session's times, and what the user does with them.
@MainActor
@Observable
final class ResultsModel {
    enum State {
        case analysing
        case ready
        case failed(any Error)
    }

    private(set) var state = State.analysing
    private(set) var document = SessionDocument()
    private(set) var video: URL?
    /// Follows the sliders. The shots change at once; `saveSettings` stores them.
    var settings = DetectionSettings() {
        didSet {
            if settings != oldValue { detect() }
        }
    }
    /// The last change is on screen but could not be stored.
    var saveError: (any Error)?

    private let session: Session
    private let store: SessionStore
    private let analyser: RecordingAnalyser
    private let detector = SignalShotDetector()
    private var analysis: SoundAnalysis?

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
            let analysis = try await analyser.analysis(of: video, id: session.id)
            let isFirstTime = loaded.audio == nil
            loaded.audio = analysis.timeline
            document = loaded
            // Set before the analysis, so that opening a session doesn't detect again.
            settings = loaded.detection ?? DetectionSettings()
            self.analysis = analysis
            self.video = video
            if isFirstTime {
                detect()
                save()
            }
            state = .ready
        } catch is CancellationError {
            // The screen was closed. The next visit starts over.
        } catch {
            state = .failed(error)
        }
    }

    /// Shots that can't be timed, because there is no beep or because they came before it.
    var shotsWithoutTime: [Shot] {
        Self.shotsWithoutTime(in: document.markers)
    }

    static func shotsWithoutTime(in track: MarkerTrack) -> [Shot] {
        guard let timing = RunTiming(track) else { return track.shots }
        let early = Set(timing.shotsBeforeBeep)
        return track.shots.filter { early.contains($0.id) }
    }

    // MARK: Changes

    func saveSettings() {
        document.detection = settings
        save()
    }

    /// Other tones that could be the start signal.
    var otherBeeps: [BeepCandidate] {
        analysis?.beepCandidates.filter { $0.position != document.markers.beep?.position } ?? []
    }

    func chooseBeep(at position: AudioPosition) {
        document.markers.setBeep(at: position)
        // Another beep means another start of the run, so other sounds count.
        detect()
        save()
    }

    func removeShot(_ id: Shot.ID) {
        document.markers.removeShot(id)
        // A shot right after a noise only counts once the noise is gone.
        detect()
        save()
    }

    func acceptSuggestion(_ id: Marker.ID) {
        document.markers.acceptSuggestion(id)
        save()
    }

    func dismissSuggestion(_ id: Marker.ID) {
        document.markers.dismissSuggestion(id)
        save()
    }

    /// Seconds into the video.
    func seconds(of position: AudioPosition) -> Double {
        document.audio?.assetSeconds(of: position) ?? 0
    }

    private func detect() {
        guard let analysis else { return }
        let beep = document.markers.beep
        let chosenBeep = beep?.origin == .detected ? nil : beep?.position
        document.markers.apply(detector.pickMarkers(
            from: analysis, settings: settings, startingAt: chosenBeep,
            ignoring: document.markers.dismissedDetections
        ))
    }

    private func save() {
        do {
            try store.save(document, to: session)
        } catch {
            saveError = error
        }
    }
}

import AVFoundation
import Foundation
import Observation
import ShotMetricsCore

/// Two runs, and how they are shown together. Every change is saved at once and can be undone. The runs are only read.
@MainActor
@Observable
final class ComparisonModel: VideoProject {
    /// Puts two recordings in one video.
    typealias Combine = (VideoSource, VideoSource, ComparisonTimeline, ComparisonDocument.Sound) async throws -> VideoSource

    enum State {
        case loading
        case ready
        case failed(any Error)
    }

    /// How a video is exported isn't something to undo.
    private struct Version: Equatable {
        var document: ComparisonDocument

        static func == (left: Version, right: Version) -> Bool {
            var document = left.document
            document.export = right.document.export
            return document == right.document
        }
    }

    /// Both recordings on one timeline. Made again when the timeline or the sound changes.
    private struct Film {
        let source: VideoSource
        let timeline: ComparisonTimeline
    }

    private(set) var state = State.loading
    private(set) var document = ComparisonDocument()
    private var film: Film?
    /// The film on screen is out of date.
    private(set) var isBuilding = false
    var saveError: (any Error)?

    let record: ComparisonRecord
    private let runs: BySide<EditorModel>
    private let sessions: BySide<Session>
    private let store: SessionStore
    private let combine: Combine
    private var history = EditHistory(Version(document: ComparisonDocument()))
    private var builder: Task<Void, Never>?

    /// `nil` if one of the runs isn't in the library.
    init?(
        record: ComparisonRecord, sessions: [Session], store: SessionStore, analyser: RecordingAnalyser = .standard,
        combine: @escaping Combine = { try await VideoSource.comparing($0, $1, timeline: $2, sound: $3) }
    ) {
        guard let first = sessions.first(where: { $0.id == record.firstID }),
              let second = sessions.first(where: { $0.id == record.secondID }) else { return nil }
        self.record = record
        self.store = store
        self.combine = combine
        self.sessions = BySide(first: first, second: second)
        runs = self.sessions.map { EditorModel(session: $0, store: store, analyser: analyser) }
    }

    func load() async {
        guard film == nil else { return }
        state = .loading
        do {
            let saved = try store.document(of: record)
            for side in RunSide.allCases {
                await runs[side].load()
                if case .failed(let error) = runs[side].state { throw error }
                guard runs[side].source != nil else { throw CocoaError(.fileReadCorruptFile) }
            }
            document = saved
            history = EditHistory(Version(document: saved))
            film = try await makeFilm()
            state = .ready
        } catch is CancellationError {
            // The screen was closed. The next visit starts over.
        } catch {
            state = .failed(error)
        }
    }

    // MARK: The runs

    /// Whatever tells the two apart. Only for the app itself, as it can tell when and where a run was filmed.
    func name(of side: RunSide) -> String {
        let written = writtenName(of: side), record = sessions[side].record
        return written.isEmpty ? record.name ?? record.date.dayAndTime : written
    }

    /// For what leaves the phone: only what the user wrote, never a date or a place that they weren't asked about.
    /// Empty when there is nothing but the letter to tell the runs apart.
    func writtenName(of side: RunSide) -> String {
        func difference(_ text: (Session) -> String) -> String? {
            let texts = sessions.map { text($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            return texts[side].isEmpty || texts.first.lowercased() == texts.second.lowercased() ? nil : texts[side]
        }
        return difference(\.shooter) ?? difference(\.title) ?? difference(\.drill) ?? ""
    }

    func run(_ side: RunSide) -> OverlayRun { runs[side].run(label: writtenName(of: side)) }

    var comparedRuns: ComparedRuns {
        ComparedRuns(first: run(.first), second: run(.second), timeline: film?.timeline ?? timeline, gaps: document.gaps)
    }

    var pairing: ShotPairing { ShotPairing(first: run(.first), second: run(.second), gaps: document.gaps) }
    var summary: ComparisonSummary { ComparisonSummary(first: run(.first), second: run(.second)) }
    var csv: String { ComparisonTable.csv(first: run(.first), second: run(.second), gaps: document.gaps) }

    /// Without it the recordings start together, whatever happens in them.
    var isInSync: Bool { document.syncPoints(first: run(.first), second: run(.second)) != nil }

    /// As the document says. The film follows a moment later.
    private var timeline: ComparisonTimeline {
        let clips = runs.map(\.shownRange)
        let sync = document.syncPoints(first: run(.first), second: run(.second)) ?? clips.map(\.lowerBound)
        return ComparisonTimeline(clips: clips, sync: sync, offset: document.offset)
    }

    private func makeFilm() async throws -> Film {
        guard let first = runs.first.source, let second = runs.second.source else { throw CocoaError(.fileReadCorruptFile) }
        let timeline = timeline
        return Film(source: try await combine(first, second, timeline, document.sound), timeline: timeline)
    }

    // MARK: Changes

    /// - Parameter isFinal: false while the user is still dragging. It is shown, but not yet saved.
    func change(isFinal: Bool = true, _ change: (inout ComparisonDocument) -> Void) {
        let before = document
        change(&document)
        rebuild(ifChangedFrom: before)
        guard isFinal else { return }
        let version = Version(document: document)
        guard version != history.current else { return }
        history.record(version)
        save()
    }

    private func rebuild(ifChangedFrom before: ComparisonDocument) {
        guard before.sync != document.sync || before.offset != document.offset || before.sound != document.sound else { return }
        isBuilding = true
        builder?.cancel()
        builder = Task {
            // While a control is being held, only the last place matters.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            do {
                let made = try await makeFilm()
                guard !Task.isCancelled else { return }
                film = made
            } catch {
                guard !Task.isCancelled else { return }
                // So that the next try starts over.
                film = nil
                state = .failed(error)
            }
            isBuilding = false
        }
    }

    func waitUntilBuilt() async { await builder?.value }

    private func save() {
        do {
            try store.save(document, to: record)
        } catch {
            saveError = error
        }
    }

    // MARK: As a video

    var template: OverlayTemplate { document.overlay }
    var exportSettings: ExportSettings { document.export ?? ExportSettings(preset: .messaging) }
    var painting: OverlayPainting { OverlayPainting(subject: .comparison(comparedRuns), template: template, renderer: .standard) }
    var source: VideoSource? { film?.source }
    var shownRange: ClosedRange<Double> { 0...max(film?.timeline.duration ?? 0, 0.1) }
    var filmedAt: Date { sessions.first.createdAt }
    var exportNames: [String] {
        let names = RunSide.allCases.map { side in
            let name = writtenName(of: side)
            return name.isEmpty ? side.letter : name
        }
        return [names[0], "vs", names[1]]
    }

    var moments: [VideoEffects.Moment] {
        guard let timeline = film?.timeline else { return [] }
        return RunSide.allCases.flatMap { side in
            // After its end, a run stands still while the other one goes on.
            run(side).moments.filter { timeline.clips[side].contains($0.seconds) }.map {
                .init(id: Self.momentID($0.id, side), seconds: timeline.outputTime(of: side, atSource: $0.seconds))
            }
        }
        .filter { shownRange.contains($0.seconds) }
        .sorted { $0.seconds < $1.seconds }
    }

    /// A run and its copy have shots with the same IDs, so those of the second run get others that are always the same.
    private static func momentID(_ shot: Shot.ID, _ side: RunSide) -> Shot.ID {
        guard side == .second else { return shot }
        var bytes = shot.uuid
        bytes.0 = ~bytes.0
        return UUID(uuid: bytes)
    }

    func title(of moment: VideoEffects.Moment) -> String {
        for side in RunSide.allCases {
            let shots = run(side).shotIDs.map { Self.momentID($0, side) }
            if let index = shots.firstIndex(of: moment.id) { return "\(side.letter) \(index + 1)" }
        }
        return ""
    }

    var sideNames: BySide<String>? { BySide(first: name(of: .first), second: name(of: .second)) }

    /// When both have fired their first shot.
    var openingSeconds: Double {
        guard let timeline = film?.timeline else { return 0 }
        let shots = RunSide.allCases.compactMap { side in
            run(side).firstShotSeconds.map { timeline.outputTime(of: side, atSource: $0) }
        }
        return min(max((shots.max() ?? 0) + 0.3, 0), shownRange.upperBound)
    }

    func layout(for settings: ExportSettings, shortSide: Int?) -> FrameLayout {
        let sizes = runs.map { $0.source?.pictures[0].layoutSize ?? FrameLayout.Size(width: 16, height: 9) }
        return FrameLayout(comparing: sizes.first, sizes.second, document: document, settings: settings, shortSide: shortSide)
    }

    func setOverlay(_ template: OverlayTemplate, isFinal: Bool) {
        change(isFinal: isFinal) { $0.setOverlay(template) }
    }

    func setExport(_ settings: ExportSettings) {
        document.export = settings
        save()
    }

    // MARK: Undo

    var historyPosition: Int { history.position }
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
        let before = document
        document = history.current.document
        document.export = before.export
        rebuild(ifChangedFrom: before)
        save()
    }
}

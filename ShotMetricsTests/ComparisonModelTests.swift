import AVFoundation
import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Compares two copies of the made-up recording, with a beep at 1 s and shots at 1.50, 1.75, 2.60 and 2.85 s after it.
@MainActor
final class ComparisonModelTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ComparisonModelTests-\(UUID())")
    private let store: SessionStore
    private let analyser: RecordingAnalyser

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func addRuns() throws -> [Session] {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try ["Kim", "Robin"].map { name in
            let copy = root.appending(path: "\(UUID()).mov")
            try FileManager.default.copyItem(at: repository.appending(path: "Fixtures/Synthetic/sample.mov"), to: copy)
            let session = try store.addVideo(copy, filmedAt: nil)
            session.shooter = name
            return session
        }
    }

    private func opened() async throws -> ComparisonModel {
        let sessions = try addRuns()
        let model = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ))
        await model.load()
        guard case .ready = model.state else { throw CocoaError(.fileReadUnknown) }
        return model
    }

    // MARK: Storage

    @Test func aPairIsOnlyComparedOnce() throws {
        let sessions = try addRuns()
        let record = try store.compare(sessions[0], with: sessions[1])
        #expect(try store.compare(sessions[1], with: sessions[0]) === record && store.comparisons().count == 1)
        #expect(throws: SessionStore.SameRun.self) { try store.compare(sessions[0], with: sessions[0]) }
    }

    @Test func deletingARunTakesItsComparisonsAway() throws {
        let sessions = try addRuns()
        let record = try store.compare(sessions[0], with: sessions[1])
        #expect(ComparisonModel(record: record, sessions: [sessions[0]], store: store) == nil)
        try store.delete(sessions[1])
        #expect(try store.comparisons().isEmpty && store.sessions() == [sessions[0]])
    }

    @Test func aComparisonFromANewerVersionIsNotReplaced() throws {
        let sessions = try addRuns()
        let record = try store.compare(sessions[0], with: sessions[1])
        let newer = Data(#"{"version":99,"document":{}}"#.utf8)
        record.documentData = newer
        #expect(throws: SessionDocument.LoadingError.newerVersion(99)) { try store.save(ComparisonDocument(), to: record) }
        #expect(record.documentData == newer)
    }

    // MARK: Model

    @Test func aRunAndItsCopyHaveShotsOfTheirOwn() async throws {
        let session = try addRuns()[0]
        let editor = EditorModel(session: session, store: store, analyser: analyser)
        await editor.load()
        let sessions = [session, try store.duplicate(session)]
        let model = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ))
        await model.load()
        #expect(model.moments.count == 8 && Set(model.moments.map(\.id)).count == 8)
        #expect(Set(model.moments.map(model.title(of:))) == Set((1...4).flatMap { ["A \($0)", "B \($0)"] }))
    }

    /// The other run goes on after it, so there is still a picture at that time.
    @Test func aShotThatIsTrimmedAwayIsNoMoment() async throws {
        let sessions = try addRuns()
        let editor = EditorModel(session: sessions[0], store: store, analyser: analyser)
        await editor.load()
        editor.trimEnd(atSeconds: 3.7)
        let model = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ))
        await model.load()
        #expect(model.moments.map(model.title(of:)).sorted() == ["A 1", "A 2", "A 3", "B 1", "B 2", "B 3", "B 4"])
    }

    /// Each run's texts have to be where the run is, whichever way round the template was saved.
    @Test func ownTemplatesFollowTheRunsWhenTheySwapPlaces() async throws {
        let model = try await opened(), templates = TemplateStore(folder: root.appending(path: "Templates"))
        let sides = model.template.elements.map(\.side)
        try templates.save(model.template, name: "Straight", from: model)
        model.change { $0.swapPlaces() }
        let swapped = model.template.elements.map(\.side)
        #expect(swapped != sides)
        try templates.save(model.template, name: "Swapped", from: model)
        #expect(templates.templates(for: model).map { $0.elements.map(\.side) } == [swapped, swapped])
        model.change { $0.swapPlaces() }
        #expect(templates.templates(for: model).map { $0.elements.map(\.side) } == [sides, sides])
    }

    /// Nothing in it tells that it was made for two runs.
    @Test func aTemplateFromAComparisonStaysWithComparisons() async throws {
        let model = try await opened(), templates = TemplateStore(folder: root.appending(path: "Templates"))
        var design = model.template
        design.elements.removeAll { $0.kind != .clock || $0.side == .second }
        #expect(!design.elements.isEmpty)
        try templates.save(design, name: "Clock", from: model)
        #expect(templates.templates(for: model).map(\.name) == ["Clock"])
        #expect(TemplateStore(folder: root.appending(path: "Templates")).templates(for: model).map(\.name) == ["Clock"])
    }

    @Test func aFailedChangeCanBeTriedAgain() async throws {
        let sessions = try addRuns()
        var fails = false
        let model = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ) { first, second, timeline, sound in
            if fails { throw CocoaError(.fileReadUnknown) }
            return try await VideoSource.comparing(first, second, timeline: timeline, sound: sound)
        })
        await model.load()
        fails = true
        model.change { $0.sound = .both }
        await model.waitUntilBuilt()
        guard case .failed = model.state else { return #expect(Bool(false), "It didn't fail") }
        fails = false
        await model.load()
        guard case .ready = model.state else { return #expect(Bool(false), "Still not ready") }
        #expect(model.document.sound == .both && !model.isBuilding && model.source != nil)
    }

    @Test func theRunsAreAnalysedAndPaired() async throws {
        let model = try await opened()
        #expect(model.pairing.rows.count == 4 && model.pairing.rows.allSatisfy { $0.lead?.side == nil })
        #expect(model.name(of: .first) == "Kim" && model.name(of: .second) == "Robin" && model.isInSync)
        #expect(model.source?.pictures.count == 2 && model.shownRange.upperBound > 4)
        // Both have fired their first shot.
        #expect(abs(model.openingSeconds - 2.8) < 0.05)
    }

    @Test func twoRunsOfTheSameShooterAreToldApart() async throws {
        let sessions = try addRuns()
        sessions[1].shooter = "kim"
        sessions[0].title = "Before"
        let model = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ))
        #expect(model.name(of: .first) == "Before" && model.name(of: .second) == sessions[1].createdAt.dayAndTime)
    }

    /// The user is never asked whether these may be told, so they must not leave the phone.
    @Test func theDateAndThePlaceAreOnlyShownInTheApp() async throws {
        let sessions = try addRuns()
        for session in sessions { (session.shooter, session.place) = ("", "Uppsala") }
        let model = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ))
        await model.load()
        let export = ExportModel(editor: model, folder: root.appending(path: "Exports"), freeBytes: { nil }, saveToPhotos: { _ in })
        let year = String(Calendar.current.component(.year, from: .now))
        #expect(export.fileName == "A vs B")
        #expect(!model.csv.contains("Uppsala") && !model.csv.contains(year))
        #expect(model.run(.first).label.isEmpty && model.run(.second).label.isEmpty)
        #expect(!model.name(of: .first).isEmpty)
        // What the user has written is theirs to share.
        sessions[1].title = "After practice"
        #expect(export.fileName == "A vs After practice")
    }

    @Test func anOffsetMakesTheVideoLongerAndCanBeUndone() async throws {
        let model = try await opened()
        let length = model.shownRange.upperBound
        model.change { $0.offset = 1.5 }
        await model.waitUntilBuilt()
        #expect(abs(model.shownRange.upperBound - length - 1.5) < 0.01 && !model.isBuilding)
        #expect(try store.document(of: model.record).offset == 1.5)
        model.undo()
        await model.waitUntilBuilt()
        #expect(abs(model.shownRange.upperBound - length) < 0.01 && model.canRedo)
        #expect(try store.document(of: model.record).offset == 0)
    }

    @Test func draggingIsShownButNotSaved() async throws {
        let model = try await opened()
        model.change(isFinal: false) { $0.arrangement = .ghost }
        #expect(model.document.arrangement == .ghost && !model.canUndo)
        #expect(try store.document(of: model.record).arrangement == .sideBySide)
        model.change { $0.ghost.x = 0.1 }
        #expect(try store.document(of: model.record).arrangement == .ghost && model.canUndo)
    }

    /// The same way out as for a run, with the overlay about both.
    @Test func itIsExportedWithItsOverlay() async throws {
        let model = try await opened()
        let export = ExportModel(editor: model, folder: root.appending(path: "Exports"), freeBytes: { nil }, saveToPhotos: { _ in })
        #expect(export.fileName == "Kim vs Robin")
        export.start()
        await export.waitUntilDone()
        guard case .finished(let file) = export.state else { throw CocoaError(.fileWriteUnknown) }
        let video = try await VideoSource(file)
        #expect(abs(video.duration - model.shownRange.upperBound) < 0.1)
        #expect(video.size.width > video.size.height)
    }

    @Test func theDesignerChangesTheOverlayOfTheArrangement() async throws {
        let model = try await opened()
        let designer = DesignerModel(editor: model)
        let count = designer.template.elements.count
        #expect(designer.boxes(at: model.openingSeconds).count == count)
        designer.add(.shotNumber)
        #expect(model.template.elements.count == count + 1)
        model.change { $0.arrangement = .stacked }
        #expect(model.template.elements.count == count)
    }
}

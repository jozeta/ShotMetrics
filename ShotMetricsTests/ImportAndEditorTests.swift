import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Imports a small made-up recording with a beep at 1 s and shots at 2.5, 2.75, 3.6 and 3.85 s.
@MainActor
final class ImportAndEditorTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ImportAndEditorTests-\(UUID())")
    private let folders: SessionFolders
    private let store: SessionStore
    private let analyser: RecordingAnalyser

    init() throws {
        folders = SessionFolders(root: root.appending(path: "Sessions"))
        store = try SessionStore(container: SessionStore.makeContainer(inMemory: true), folders: folders)
        analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func sampleCopy() throws -> URL {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let copy = root.appending(path: "\(UUID()).mov")
        try FileManager.default.copyItem(at: repository.appending(path: "Fixtures/Synthetic/sample.mov"), to: copy)
        return copy
    }

    private func openedSample() async throws -> (Session, EditorModel) {
        let session = try await VideoImporter(store: store).importVideo(at: sampleCopy())
        let model = EditorModel(session: session, store: store, analyser: analyser)
        await model.load()
        return (session, model)
    }

    @Test func importsWhatWasSharedAndSkipsWhatIsDamaged() async throws {
        let inbox = SharedInbox(folder: root.appending(path: "Inbox"))
        let damaged = root.appending(path: "damaged.mov")
        try Data(repeating: 1, count: 50).write(to: damaged)
        try inbox.add(damaged)
        try inbox.add(try sampleCopy())
        let model = ImportModel(importer: VideoImporter(store: store))
        var opened: Session?
        model.importShared(from: inbox) { opened = $0 }
        for _ in 0..<200 where model.isImporting { try await Task.sleep(for: .milliseconds(20)) }
        #expect(opened != nil)
        #expect(try store.sessions().count == 1)
        #expect(model.failure != nil)
        #expect(try inbox.waiting().isEmpty)
    }

    private func finish(_ model: ImportModel) async throws {
        for _ in 0..<200 where model.isImporting { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!model.isImporting)
    }

    /// One that is damaged doesn't stop the others, and none of several is opened.
    @Test func importsSeveralVideosFromFiles() async throws {
        let damaged = root.appending(path: "damaged.mov")
        try Data(repeating: 1, count: 50).write(to: damaged)
        let chosen = [try sampleCopy(), damaged, try sampleCopy()]
        let model = ImportModel(importer: VideoImporter(store: store))
        var opened: [Session] = []
        model.importFromFiles(.success(chosen)) { opened.append($0) }
        try await finish(model)
        #expect(try store.sessions().count == 2 && opened.isEmpty && model.progress == nil)
        let failure = String(localized: try #require(model.failure))
        #expect(failure.hasPrefix("1 of 3 videos") && failure.contains("isn't a video"))
        // Only the copies were moved.
        #expect(chosen.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func opensAVideoThatWasChosenAlone() async throws {
        let model = ImportModel(importer: VideoImporter(store: store))
        var opened: [Session] = []
        model.importFromFiles(.success([try sampleCopy()])) { opened.append($0) }
        try await finish(model)
        #expect(opened.count == 1 && model.failure == nil)
    }

    @Test func cancellingAlsoForgetsTheSharedVideosThatWait() async throws {
        let inbox = SharedInbox(folder: root.appending(path: "Inbox"))
        for _ in 0..<3 { try inbox.add(try sampleCopy()) }
        let model = ImportModel(importer: VideoImporter(store: store))
        model.importShared(from: inbox) { _ in }
        model.cancel()
        try await finish(model)
        #expect(try inbox.waiting().isEmpty)
        #expect(model.failure == nil)
    }

    @Test func alsoImportsWhatIsSharedMeanwhile() async throws {
        let inbox = SharedInbox(folder: root.appending(path: "Inbox"))
        try inbox.add(try sampleCopy())
        let model = ImportModel(importer: VideoImporter(store: store))
        model.importShared(from: inbox) { _ in }
        try inbox.add(try sampleCopy())
        try await finish(model)
        #expect(try store.sessions().count == 2)
    }

    private func times(_ model: EditorModel) -> [Int] {
        model.document.timing?.shots.map(\.time.hundredths) ?? []
    }

    @Test func importingGivesASessionWithTimes() async throws {
        let (session, model) = try await openedSample()
        #expect(times(model) == [150, 175, 260, 285])
        // Saved, so that opening it again needs no new detection.
        #expect(try store.document(of: session) == model.document)
        #expect(try folders.originalVideo(for: session.id) != nil)
    }

    @Test func aFileThatIsNotAVideoLeavesNothingBehind() async throws {
        let text = root.appending(path: "text.mov")
        try Data("hello".utf8).write(to: text)
        await #expect(throws: VideoInspector.Problem.notAVideo) {
            _ = try await VideoImporter(store: self.store).importVideo(at: text)
        }
        #expect(try store.sessions().isEmpty)
        #expect(try folders.sessionsOnDisk().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: text.path))
    }

    @Test func editsSurviveNewSettingsAndReopening() async throws {
        let (session, model) = try await openedSample()
        let second = try #require(model.document.timing?.shots[1].id)
        model.removeShot(second)
        model.settings.sensitivity = 0.9
        model.saveSettings()
        #expect(!times(model).contains(175))

        let reopened = EditorModel(session: session, store: store, analyser: analyser)
        await reopened.load()
        #expect(reopened.document == model.document)
        #expect(reopened.settings.sensitivity == 0.9)
    }

    @Test func choosingAnotherBeepMovesEveryTime() async throws {
        let (_, model) = try await openedSample()
        let later = try #require(model.document.audio?.position(atAssetSeconds: 2))
        model.chooseBeep(at: later)
        #expect(times(model) == [50, 75, 160, 185])
    }

    /// Without a beep there are no times, but the shots must not disappear from the screen.
    @Test func shotsWithoutATimeAreStillListed() async throws {
        let (_, model) = try await openedSample()
        #expect(model.shotsWithoutTime.isEmpty)
        let shots = model.document.markers.shots
        #expect(EditorModel.shotsWithoutTime(in: MarkerTrack(shots: shots)) == shots)

        // A beep between the second and the third shot.
        var track = MarkerTrack(shots: shots)
        track.setBeep(at: try #require(model.document.audio?.position(atAssetSeconds: 3)))
        #expect(EditorModel.shotsWithoutTime(in: track) == Array(shots.prefix(2)))
    }

    /// To look around a shot while it is scored. Otherwise a scroll is about another place in the video.
    @Test func scrollingWhileScoringKeepsTheShot() async throws {
        let (_, model) = try await openedSample()
        let id = model.document.markers.shots[1].id
        model.startScoring(id)
        model.leaveMarker()
        #expect(model.isScoring && model.selection == .shot(id))
        model.isScoring = false
        model.leaveMarker()
        #expect(model.selection == nil && !model.marksOtherBeeps)
        // The other tones are what the user scrolls to look for.
        model.select(.beep)
        model.leaveMarker()
        #expect(model.selection == nil && model.marksOtherBeeps)
        model.select(.shot(id))
        #expect(!model.marksOtherBeeps)
    }

    @Test func aMissingVideoIsReported() async throws {
        let session = try store.createSession()
        let model = EditorModel(session: session, store: store, analyser: analyser)
        await model.load()
        guard case .failed = model.state else {
            Issue.record("Expected a failure, got \(model.state)")
            return
        }
    }
}

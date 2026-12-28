import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import SwiftData
import Testing
@testable import ShotMetrics

/// A run whose video was removed to save space is still a run.
@MainActor
final class RemovedVideoTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "RemovedVideoTests-\(UUID())")
    private let folders: SessionFolders
    private let store: SessionStore
    private let analyser: RecordingAnalyser
    private let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Synthetic/sample.mov")

    init() throws {
        folders = SessionFolders(root: root.appending(path: "Sessions"))
        store = try SessionStore(container: SessionStore.makeContainer(inMemory: true), folders: folders)
        analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// With its times, as after a first visit to the editor.
    private func timedSession() async throws -> Session {
        let copy = root.appending(path: "\(UUID()).mov")
        try FileManager.default.copyItem(at: sample, to: copy)
        let session = try store.addVideo(copy, filmedAt: nil)
        await EditorModel(session: session, store: store, analyser: analyser).load()
        return session
    }

    @Test func theTimesStayWhenTheVideoGoes() async throws {
        let session = try await timedSession(), result = session.result, document = try store.document(of: session)
        #expect(session.canLoseVideo && !session.videoIsRemoved)
        try store.removeVideo(of: session)
        #expect(session.videoIsRemoved && !session.canLoseVideo)
        #expect(try store.originalVideo(of: session) == nil && folders.sessionsOnDisk().isEmpty)
        #expect(try session.result == result && store.document(of: session) == document)
        // Nothing for the next launch to bring back.
        let report = try store.recoverLeftovers()
        #expect(try report.problems.isEmpty && report.recoveredSessions == 0 && store.sessions().count == 1)
    }

    /// Without times there would be nothing left.
    @Test func aRunWithoutTimesKeepsItsVideo() throws {
        let copy = root.appending(path: "new.mov")
        try FileManager.default.copyItem(at: sample, to: copy)
        let session = try store.addVideo(copy, filmedAt: nil)
        #expect(!session.canLoseVideo)
        #expect(throws: (any Error).self) { try self.store.removeVideo(of: session) }
        #expect(try store.originalVideo(of: session) != nil && !session.videoIsRemoved)
    }

    @Test func itsComparisonsGoWithTheVideo() async throws {
        let first = try await timedSession(), second = try await timedSession(), third = try await timedSession()
        _ = try store.compare(first, with: second)
        _ = try store.compare(second, with: third)
        try store.removeVideo(of: first)
        #expect(try store.comparisons().map(\.firstID) == [second.id])
        #expect(throws: (any Error).self) { _ = try self.store.compare(first, with: third) }
    }

    @Test func itCanStillBeScoredAndCopied() async throws {
        let session = try await timedSession()
        try store.removeVideo(of: session)
        let model = EditorModel(session: session, store: store, analyser: analyser)
        await model.load()
        guard case .ready = model.state else { Issue.record("Not ready: \(model.state)"); return }
        #expect(model.video == nil && model.source == nil && model.document.markers.shots.count == 4 && !model.canUndo)
        model.startScoring(model.document.markers.shots[0].id)
        model.score(.alpha)
        #expect(session.result.hits == [.alpha: 1] && model.canUndo)
        // Another visit to the page must not take undo away.
        await model.load()
        #expect(model.canUndo)
        let copy = try store.duplicate(session)
        #expect(copy.videoIsRemoved && copy.result == session.result)
    }

    /// The app can be stopped at any point.
    @Test func aHalfFinishedRemovalIsCompletedOrUndone() async throws {
        let removed = try await timedSession(), kept = try await timedSession()
        _ = try folders.moveToTrash(removed.id)
        removed.videoIsRemoved = true
        _ = try folders.moveToTrash(kept.id)
        try store.saveOrRollBack()
        #expect(try store.recoverLeftovers().problems.isEmpty)
        #expect(try folders.trashedSessions().isEmpty)
        #expect(try store.originalVideo(of: removed) == nil && store.originalVideo(of: kept) != nil)
    }

    @Test func aLibraryInTheThirdFormatIsUpgraded() throws {
        let saved = sample.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Library/format-3.store")
        let file = root.appending(path: "library.store")
        try FileManager.default.copyItem(at: saved, to: file)
        let upgraded = try SessionStore(container: SessionStore.makeContainer(file: file), folders: folders)
        #expect(try upgraded.recoverLeftovers().problems.isEmpty)
        let sessions = try upgraded.sessions()
        #expect(sessions.map(\.title) == ["", "Best one"] && sessions.allSatisfy { !$0.videoIsRemoved && $0.shooter == "Kim" })
        #expect(sessions.last?.place == "Uppsala" && sessions.last?.result.hits == [.alpha: 2])
        #expect(try upgraded.comparisons().count == 1)
    }
}

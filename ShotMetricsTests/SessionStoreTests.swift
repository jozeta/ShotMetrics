import Foundation
import ShotMetricsCore
import SwiftData
import Testing
@testable import ShotMetrics

/// Uses a database in memory and a folder of its own on disk.
@MainActor
final class SessionStoreTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "SessionStoreTests-\(UUID())")
    private let folders: SessionFolders
    private let store: SessionStore

    init() throws {
        folders = SessionFolders(root: root)
        store = try SessionStore(container: SessionStore.makeContainer(inMemory: true), folders: folders)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func addVideo(to id: UUID) throws {
        try Data("video".utf8).write(to: folders.createFolder(for: id).appending(path: "original.mov"))
    }

    @Test func savesAndReloadsWhatTheUserEdited() throws {
        let session = try store.createSession()
        var document = try store.document(of: session)
        document.markers.setBeep(at: AudioPosition(sampleIndex: 1_000, sampleRate: 48_000))
        document.penalties.procedurals = 2
        try store.save(document, to: session)

        let reloaded = try #require(try store.sessions().first)
        #expect(try store.document(of: reloaded) == document)
    }

    @Test func listsTheNewestSessionFirst() throws {
        let older = try store.createSession(createdAt: Date(timeIntervalSince1970: 1_000))
        let newer = try store.createSession(createdAt: Date(timeIntervalSince1970: 2_000))
        #expect(try store.sessions().map(\.id) == [newer.id, older.id])
    }

    @Test func deletingRemovesTheSessionAndItsVideo() throws {
        let session = try store.createSession()
        try addVideo(to: session.id)
        try store.delete(session)
        #expect(try store.sessions().isEmpty)
        #expect(try folders.sessionsOnDisk().isEmpty)
        #expect(throws: (any Error).self) { try self.folders.restoreFromTrash(session.id) }
    }

    @Test func bringsBackAVideoThatIsMissingFromTheLibrary() throws {
        let known = try store.createSession()
        try addVideo(to: known.id)
        let lost = UUID()
        try addVideo(to: lost)

        #expect(try store.recoverLeftovers().recoveredSessions == 1)
        #expect(try Set(store.sessions().map(\.id)) == [known.id, lost])
        #expect(try store.sessions().first { $0.id == lost }?.wasRecovered == true)
        // A second launch finds nothing new.
        #expect(try store.recoverLeftovers().recoveredSessions == 0)
    }

    @Test func doesNotOverwriteASessionFromANewerVersion() throws {
        let session = try store.createSession()
        session.documentData = Data(#"{"version":999}"#.utf8)
        #expect(throws: SessionDocument.LoadingError.newerVersion(999)) { try self.store.document(of: session) }
        #expect(throws: SessionDocument.LoadingError.newerVersion(999)) {
            try self.store.save(SessionDocument(), to: session)
        }
    }

    @Test func aDeleteThatWasCutOffIsUndoneAtTheNextLaunch() throws {
        let session = try store.createSession()
        try addVideo(to: session.id)
        // The app died after the video went to the trash, but before the session left the library.
        try folders.moveToTrash(session.id)
        _ = try store.recoverLeftovers()
        #expect(try folders.sessionsOnDisk() == [session.id])
    }

    @Test func trashLeftByAFinishedDeleteIsEmptiedAtTheNextLaunch() throws {
        let deleted = UUID()
        try addVideo(to: deleted)
        try folders.moveToTrash(deleted)
        #expect(try store.recoverLeftovers().recoveredSessions == 0)
        #expect(try store.sessions().isEmpty)
        #expect(try folders.trashedSessions().isEmpty)
    }

    @Test func deletingOneSessionLeavesAnotherSessionsTrashedVideoAlone() throws {
        let stranded = try store.createSession()
        try addVideo(to: stranded.id)
        // An earlier delete failed and its video could not be moved back.
        try folders.moveToTrash(stranded.id)
        try store.delete(store.createSession())
        try folders.restoreFromTrash(stranded.id)
        #expect(try folders.originalVideo(for: stranded.id) != nil)
    }

    @Test func oneUnreadableFolderDoesNotStopTheRecoveryOfOthers() throws {
        try Data().write(to: folders.createFolder(for: UUID()).deletingLastPathComponent().appending(path: UUID().uuidString))
        let lost = UUID()
        try addVideo(to: lost)
        let report = try store.recoverLeftovers()
        #expect(report.recoveredSessions == 1)
        #expect(report.problems.count == 1)
        #expect(try store.sessions().map(\.id) == [lost])
    }

    @Test func aDamagedDocumentCanBeReplaced() throws {
        let session = try store.createSession()
        session.documentData = Data("nonsense".utf8)
        try store.save(SessionDocument(), to: session)
        #expect(try store.document(of: session) == SessionDocument())
    }

    @Test func aFailedDeleteReportsTheRealReasonAndKeepsTheVideo() throws {
        // A library on disk that can be read but not written makes every save fail.
        let database = root.appending(path: "library.store")
        let schema = Schema(versionedSchema: SessionSchemaV1.self)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let withVideo = UUID(), withoutVideo = UUID()
        do {
            let writable = SessionStore(
                container: try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: database)),
                folders: folders
            )
            try writable.createSession(id: withVideo)
            try writable.createSession(id: withoutVideo)
        }
        try addVideo(to: withVideo)
        let readOnly = SessionStore(
            container: try ModelContainer(
                for: schema, configurations: ModelConfiguration(schema: schema, url: database, allowsSave: false)
            ),
            folders: folders
        )
        for id in [withVideo, withoutVideo] {
            let session = try #require(try readOnly.sessions().first { $0.id == id })
            let error = #expect(throws: (any Error).self) { try readOnly.delete(session) }
            // A missing file is what the failed clean-up would report, not why the delete failed.
            #expect((error as? CocoaError)?.code != .fileNoSuchFile)
        }
        #expect(try folders.originalVideo(for: withVideo) != nil)
        #expect(try readOnly.sessions().count == 2)
    }
}

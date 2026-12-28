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
        let schema = Schema(versionedSchema: SessionSchemaV4.self)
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

extension SessionStoreTests {
    /// Times of 1.50 and 1.75 s, both hits scored A.
    private func scoredDocument() -> SessionDocument {
        var document = SessionDocument()
        let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        document.audio = audio
        document.markers.setBeep(at: audio.position(atAssetSeconds: 1))
        for seconds in [2.5, 2.75] {
            document.markers.setScore(.alpha, for: document.markers.addShot(at: audio.position(atAssetSeconds: seconds)))
        }
        return document
    }

    @Test func theResultIsSavedWithTheDocument() throws {
        let session = try store.createSession()
        try store.save(scoredDocument(), to: session)
        #expect(session.result == RunResult(scoredDocument(), division: nil) && session.result.total?.hundredths == 175)
    }

    /// Runs from before this was counted get it at the next launch.
    @Test func hitsAndFastestSplitAreSaved() throws {
        let session = try store.createSession()
        try store.save(scoredDocument(), to: session)
        #expect(session.result.hits == [.alpha: 2] && session.result.fastestSplit?.hundredths == 25)
        session.result = RunResult()
        session.resultVersion = 1
        _ = try store.recoverLeftovers()
        #expect(session.result.hits == [.alpha: 2] && session.result.fastestSplit?.hundredths == 25)
    }

    /// The same, from the version before this one.
    @Test func aLibraryInTheSecondFormatIsUpgraded() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let saved = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Library/format-2.store")
        let file = root.appending(path: "library.store")
        try FileManager.default.copyItem(at: saved, to: file)
        let upgraded = try SessionStore(container: SessionStore.makeContainer(file: file), folders: folders)
        #expect(try upgraded.recoverLeftovers().problems.isEmpty)
        let session = try #require(try upgraded.sessions().first)
        #expect(session.title == "Best one" && session.shooter == "Kim" && session.tags == ["Match"] && session.division == .open)
        #expect(session.result.total?.hundredths == 175 && session.result.hits == [.alpha: 2] && session.place.isEmpty)
    }

    /// What people have on their phones must open in the new version, with everything they wrote.
    @Test func aLibraryInTheFirstFormatIsUpgraded() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Written by the first version of the app. A database can't be made in an old format next to the new one.
        let saved = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Library/format-1.store")
        let file = root.appending(path: "library.store")
        try FileManager.default.copyItem(at: saved, to: file)
        let upgraded = try SessionStore(container: SessionStore.makeContainer(file: file), folders: folders)
        #expect(try upgraded.recoverLeftovers().problems.isEmpty)
        let session = try #require(try upgraded.sessions().first)
        #expect(session.shooter == "Kim" && session.drill == "Bill drill" && session.tags == ["Match"])
        #expect(session.division == .open && session.title.isEmpty)
        #expect(session.result.total?.hundredths == 175 && session.result.points == 10)
    }

    @Test func detailsAreCleanedAndSaved() throws {
        let session = try store.createSession()
        try store.save(scoredDocument(), to: session)
        var details = SessionDetails(session)
        details.title = "  Best one "
        details.names = RunNames(shooter: " Kim ", drill: "Bill drill")
        details.tags = ["#match", "Match", " "]
        details.notes = "Windy"
        details.division = .open
        try store.save(details, to: session)
        #expect(session.title == "Best one" && session.shooter == "Kim" && session.tags == ["match"] && session.notes == "Windy")
        #expect(session.result == RunResult(scoredDocument(), division: .open))
        #expect(session.record.name == "Best one")
    }

    /// Cutting them off would lose what the user wrote.
    @Test func tooLongNotesAreRefused() throws {
        let session = try store.createSession()
        var details = SessionDetails(session)
        details.title = "Name"
        details.notes = String(repeating: "a", count: SessionDetails.longestNotes + 1)
        #expect(throws: (any Error).self) { try self.store.save(details, to: session) }
        #expect(session.title.isEmpty && session.notes.isEmpty)
    }

    /// One problem at launch must not hide the results of every run.
    @Test func resultsAreFilledInAlthoughACopyCantBeRemoved() throws {
        let session = try store.createSession()
        try store.save(scoredDocument(), to: session)
        session.result = RunResult()
        session.resultVersion = 0
        let stuck = root.appending(path: "Copies/stuck")
        try FileManager.default.createDirectory(at: stuck, withIntermediateDirectories: true)
        try Data().write(to: stuck.appending(path: "video.mov"))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: stuck.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stuck.path) }
        #expect(try store.recoverLeftovers().problems.count == 1)
        #expect(session.result.total?.hundredths == 175)
    }

    @Test func aCopyIsIndependent() async throws {
        let session = try store.createSession(createdAt: Date(timeIntervalSince1970: 1_000))
        try addVideo(to: session.id)
        try store.save(scoredDocument(), division: .open, names: RunNames(shooter: "Kim", drill: "Bill drill"), to: session)
        let copy = try store.duplicate(session)
        #expect(copy.id != session.id && copy.createdAt == session.createdAt && copy.result == session.result)
        #expect(copy.drill == "Bill drill")
        #expect(await store.storageUsed(by: copy.id) == 5)
        try store.save(SessionDocument(), to: copy)
        try store.delete(session)
        #expect(try store.originalVideo(of: copy) != nil && store.sessions().map(\.id) == [copy.id])
    }

    @Test func aFailedCopyLeavesNothingBehind() throws {
        let session = try store.createSession()
        #expect(throws: (any Error).self) { try self.store.duplicate(session) }
        #expect(try store.sessions().count == 1 && folders.sessionsOnDisk().isEmpty)
    }
}

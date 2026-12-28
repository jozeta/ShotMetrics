import Foundation
import Testing
@testable import ShotMetricsCore

/// Each test gets its own folder on disk, removed afterwards.
final class SessionFoldersTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "SessionFoldersTests-\(UUID())")
    private lazy var folders = SessionFolders(root: root)

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func addVideo(to id: UUID, named name: String = "original.mov") throws {
        try Data("video".utf8).write(to: folders.createFolder(for: id).appending(path: name))
    }

    @Test func findsTheOriginalWhateverItsFileType() throws {
        let recorded = UUID(), imported = UUID(), empty = UUID()
        try addVideo(to: recorded)
        try addVideo(to: imported, named: "original.mp4")
        try folders.createFolder(for: empty)
        #expect(try folders.originalVideo(for: recorded)?.lastPathComponent == "original.mov")
        #expect(try folders.originalVideo(for: imported)?.lastPathComponent == "original.mp4")
        #expect(try folders.originalVideo(for: empty) == nil)
        #expect(try folders.originalVideo(for: UUID()) == nil)
    }

    @Test func takesInAVideoUnderAFixedName() throws {
        let incoming = root.appending(path: "My run.MP4")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("video".utf8).write(to: incoming)
        let id = UUID()
        let stored = try folders.moveIn(incoming, for: id)
        #expect(stored.lastPathComponent == "original.mp4")
        #expect(try folders.originalVideo(for: id)?.lastPathComponent == "original.mp4")
        #expect(!FileManager.default.fileExists(atPath: incoming.path))
    }

    @Test func neverReplacesAVideoThatIsAlreadyThere() throws {
        let id = UUID()
        try addVideo(to: id)
        let incoming = root.appending(path: "other.mp4")
        try Data("other".utf8).write(to: incoming)
        #expect(throws: (any Error).self) { try self.folders.moveIn(incoming, for: id) }
        #expect(FileManager.default.fileExists(atPath: incoming.path))
    }

    @Test func listsOnlySessionFolders() throws {
        let kept = UUID()
        try addVideo(to: kept)
        try FileManager.default.createDirectory(at: root.appending(path: "Not a session"), withIntermediateDirectories: true)
        #expect(try folders.sessionsOnDisk() == [kept])
    }

    @Test func aMissingRootMeansNoSessions() throws {
        #expect(try folders.sessionsOnDisk().isEmpty)
    }

    @Test func trashedSessionsAreHiddenAndCanBeRestored() throws {
        let id = UUID()
        try addVideo(to: id)
        try folders.moveToTrash(id)
        #expect(try folders.sessionsOnDisk().isEmpty)
        try folders.restoreFromTrash(id)
        #expect(try folders.sessionsOnDisk() == [id])
    }

    @Test func removingFromTheTrashTouchesOnlyThatSession() throws {
        let deleted = UUID(), kept = UUID()
        try addVideo(to: deleted)
        try addVideo(to: kept)
        try folders.moveToTrash(deleted)
        try folders.moveToTrash(kept)
        try folders.removeFromTrash(deleted)
        #expect(throws: (any Error).self) { try folders.restoreFromTrash(deleted) }
        try folders.restoreFromTrash(kept)
        #expect(try folders.sessionsOnDisk() == [kept])
    }

    @Test func trashingASessionWithoutAFolderIsNotAnError() throws {
        #expect(try folders.moveToTrash(UUID()) == false)
        try folders.removeFromTrash(UUID())
    }

    @Test func listsWhatIsInTheTrash() throws {
        let id = UUID()
        #expect(try folders.trashedSessions().isEmpty)
        try addVideo(to: id)
        try folders.moveToTrash(id)
        #expect(try folders.trashedSessions() == [id])
    }
}

struct VoiceFileTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "VoiceFileTests-\(UUID())")

    private func file(_ text: String, _ type: String) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "\(UUID()).\(type)")
        try Data(text.utf8).write(to: file)
        return file
    }

    @Test func liesNextToTheVideoAndIsCopiedWithIt() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SessionFolders(root: root.appending(path: "Sessions")), id = UUID(), copy = UUID(), clip = UUID()
        try folders.moveIn(file("video", "mov"), for: id)
        try folders.addVoice(file("voice", "m4a"), clip: clip, to: id)
        #expect(try folders.originalVideo(for: id)?.lastPathComponent == "original.mov")
        #expect(try String(contentsOf: folders.voice(clip, of: id), encoding: .utf8) == "voice")
        try folders.copyVideo(from: id, to: copy)
        #expect(try String(contentsOf: folders.voice(clip, of: copy), encoding: .utf8) == "voice")
    }

    @Test func thoseNobodyNeedsAreRemoved() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SessionFolders(root: root.appending(path: "Sessions")), id = UUID(), used = UUID(), unused = UUID()
        try folders.moveIn(file("video", "mov"), for: id)
        for clip in [used, unused] { try folders.addVoice(file("voice", "m4a"), clip: clip, to: id) }
        #expect(try folders.voices(of: id) == [used, unused])
        try folders.removeVoices(of: id, except: [used])
        #expect(try folders.voices(of: id) == [used] && folders.originalVideo(for: id) != nil)
    }

    /// Nobody would find a voice that is left behind without its run.
    @Test func aCopyThatFailsLeavesNoVoicesBehind() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SessionFolders(root: root.appending(path: "Sessions")), source = UUID(), copy = UUID()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let video = root.appending(path: "video.mov"), voice = root.appending(path: "voice.m4a")
        try Data("video".utf8).write(to: video)
        try Data("voice".utf8).write(to: voice)
        try folders.moveIn(video, for: source)
        try folders.addVoice(voice, clip: UUID(), to: source)
        let clip = try #require(try folders.voices(of: source).first)
        // Nobody may read it, so it can't be copied.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folders.voice(clip, of: source).path)
        #expect(throws: (any Error).self) { try folders.copyVideo(from: source, to: copy) }
        #expect(try !folders.sessionsOnDisk().contains(copy))
        #expect(try folders.originalVideo(for: source) != nil)
    }

    /// The app was closed in the middle of a copy.
    @Test func onlyFoldersWithNothingButVoicesAreRemoved() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SessionFolders(root: root.appending(path: "Sessions")), voices = UUID(), other = UUID()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for id in [voices, other] {
            let voice = root.appending(path: "voice.m4a")
            try Data("voice".utf8).write(to: voice)
            try folders.addVoice(voice, clip: UUID(), to: id)
        }
        let unknown = folders.voice(UUID(), of: other).deletingLastPathComponent().appending(path: "something")
        try Data("?".utf8).write(to: unknown)
        for id in [voices, other] { try folders.removeLeftoverVoices(of: id) }
        #expect(try folders.sessionsOnDisk() == [other])
        #expect(FileManager.default.fileExists(atPath: unknown.path))
    }
}

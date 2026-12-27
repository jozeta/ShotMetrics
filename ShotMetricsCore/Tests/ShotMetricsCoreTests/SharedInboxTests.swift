import Foundation
import Testing
@testable import ShotMetricsCore

final class SharedInboxTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "SharedInboxTests-\(UUID())")
    private let inbox: SharedInbox

    init() throws {
        inbox = SharedInbox(folder: root.appending(path: "Inbox"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func video(_ text: String, name: String = "clip.mov") throws -> URL {
        let file = root.appending(path: name)
        try Data(text.utf8).write(to: file)
        return file
    }

    @Test func isEmptyBeforeAnythingIsShared() throws {
        #expect(try inbox.waiting().isEmpty)
    }

    @Test func handsOverCopiesInTheOrderTheyWereShared() throws {
        let original = try video("first")
        try inbox.add(original)
        try inbox.add(try video("second", name: "other.MP4"))
        let waiting = try inbox.waiting()
        #expect(try waiting.map { try String(contentsOf: $0, encoding: .utf8) } == ["first", "second"])
        #expect(waiting.map(\.pathExtension) == ["mov", "mp4"])
        #expect(FileManager.default.fileExists(atPath: original.path))
    }

    /// The name comes from another app.
    @Test func keepsNothingButAPlainExtensionFromTheName() throws {
        try inbox.add(try video("x", name: "clip.m o"))
        #expect(try inbox.waiting().map(\.pathExtension) == ["mov"])
    }

    @Test func aHalfFinishedCopyIsNotHandedOver() throws {
        try inbox.add(try video("whole"))
        try Data("half".utf8).write(to: root.appending(path: "Inbox/\(UUID()).copying"))
        #expect(try inbox.waiting().count == 1)
    }

    @Test func aFailedCopyLeavesNothing() throws {
        #expect(throws: (any Error).self) { try inbox.add(root.appending(path: "missing.mov")) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Inbox").path).isEmpty)
    }

    /// The system can end the extension in the middle of a copy.
    @Test func oldHalfFinishedCopiesAreRemoved() throws {
        try inbox.add(try video("whole"))
        let old = root.appending(path: "Inbox/old.copying"), new = root.appending(path: "Inbox/new.copying")
        for file in [old, new] { try Data("half".utf8).write(to: file) }
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-7_200)], ofItemAtPath: old.path)
        _ = try inbox.waiting()
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: new.path))
    }
}

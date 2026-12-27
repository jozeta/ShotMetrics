import Foundation

/// Where videos wait that were sent to the app from another app's share menu.
///
/// The share menu runs a small program of its own, which can't open the library. It leaves a copy here, and the app
/// imports it the next time it is opened.
public struct SharedInbox: Sendable {
    /// Must be the same as in the entitlements of the app and the share extension.
    public static let appGroup = "group.app.shotmetrics"
    private static let unfinished = "copying"
    /// Far longer than any copy takes.
    private static let abandonedAfterSeconds = 3_600.0

    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// The folder that the app and the share extension have in common. `nil` if the app was signed without it.
    public static var shared: SharedInbox? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            .map { SharedInbox(folder: $0.appending(path: "Inbox")) }
    }

    /// - Returns: the copy, for the case that the user changes their mind.
    @discardableResult
    public func add(_ video: URL) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // The time comes first in the name, so that the names sort in the order the videos were shared.
        let name = "\(Int64(Date.now.timeIntervalSince1970 * 1_000_000))-\(UUID())"
        let copy = folder.appending(path: "\(name).\(Self.unfinished)")
        do {
            try files.copyItem(at: video, to: copy)
            // Renamed when complete, so that the app never picks up half a video.
            let complete = folder.appending(path: "\(name).\(video.plainVideoExtension)")
            try files.moveItem(at: copy, to: complete)
            return complete
        } catch {
            try? files.removeItem(at: copy)
            throw error
        }
    }

    /// Complete videos, in the order they were shared. The caller moves or removes them.
    public func waiting() throws -> [URL] {
        let files = FileManager.default
        guard files.fileExists(atPath: folder.path) else { return [] }
        let all = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        for file in all where file.pathExtension == Self.unfinished {
            let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            // The share extension was ended in the middle of a copy. The video is still in the other app.
            if let changed, changed.timeIntervalSinceNow < -Self.abandonedAfterSeconds { try? files.removeItem(at: file) }
        }
        return all.filter { $0.pathExtension != Self.unfinished }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

extension URL {
    /// The file extension if it is a plain one, otherwise `mov`. File names from outside can contain anything.
    public var plainVideoExtension: String {
        let type = pathExtension.lowercased()
        let isPlain = (1...4).contains(type.count) && type.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return isPlain ? type : "mov"
    }
}

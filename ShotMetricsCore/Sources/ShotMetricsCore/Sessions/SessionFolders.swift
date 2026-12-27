import Foundation

/// The files on disk: one folder per session, named after its ID, with the original video inside.
///
/// Deleting goes through a trash folder, so a delete that fails halfway can be undone instead of leaving a
/// session without its video.
public struct SessionFolders: Sendable {
    /// The original keeps its own file type, so the name is fixed and the extension is not.
    public static let originalVideoName = "original"

    private let root: URL
    private var trash: URL { root.appending(path: "Trash") }

    public init(root: URL) {
        self.root = root
    }

    @discardableResult
    public func createFolder(for id: UUID) throws -> URL {
        let folder = folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// `nil` when the session has no video. Throws when the folder is there but can't be read.
    public func originalVideo(for id: UUID) throws -> URL? {
        try contents(of: folder(for: id)).first {
            $0.deletingPathExtension().lastPathComponent == Self.originalVideoName
        }
    }

    /// Moves a video into a session's folder. The file must be complete, because a recording found here after a
    /// crash is added to the library.
    @discardableResult
    public func moveIn(_ file: URL, for id: UUID) throws -> URL {
        guard try originalVideo(for: id) == nil else { throw CocoaError(.fileWriteFileExists) }
        let destination = try createFolder(for: id)
            .appending(path: Self.originalVideoName)
            .appendingPathExtension(file.pathExtension.lowercased())
        try FileManager.default.moveItem(at: file, to: destination)
        return destination
    }

    /// Every session folder on disk, with or without a video. Used at launch to find recordings that never made
    /// it into the library, for example after a crash.
    public func sessionsOnDisk() throws -> Set<UUID> {
        Set(try contents(of: root).compactMap { UUID(uuidString: $0.lastPathComponent) })
    }

    // MARK: Deleting

    /// - Returns: `false` if there was nothing to move.
    @discardableResult
    public func moveToTrash(_ id: UUID) throws -> Bool {
        guard exists(folder(for: id)) else { return false }
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder(for: id), to: trashedFolder(for: id))
        return true
    }

    public func restoreFromTrash(_ id: UUID) throws {
        try FileManager.default.moveItem(at: trashedFolder(for: id), to: folder(for: id))
    }

    /// Sessions whose deletion may not have finished.
    public func trashedSessions() throws -> Set<UUID> {
        Set(try contents(of: trash).compactMap { UUID(uuidString: $0.lastPathComponent) })
    }

    /// Removes one session for good. There is no way to empty the whole trash, because it can hold the only
    /// video of a session whose delete failed.
    public func removeFromTrash(_ id: UUID) throws {
        guard exists(trashedFolder(for: id)) else { return }
        try FileManager.default.removeItem(at: trashedFolder(for: id))
    }

    // MARK: Helpers

    private func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString)
    }

    private func trashedFolder(for id: UUID) -> URL {
        trash.appending(path: id.uuidString)
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    /// A folder that doesn't exist yet counts as empty.
    private func contents(of folder: URL) throws -> [URL] {
        guard exists(folder) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    }
}

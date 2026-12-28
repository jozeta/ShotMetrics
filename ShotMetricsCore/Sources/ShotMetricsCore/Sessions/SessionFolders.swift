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
    private var copies: URL { root.appending(path: "Copies") }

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

    /// What a session takes up on the phone, in bytes.
    public func size(of id: UUID) throws -> Int {
        try contents(of: folder(for: id)).reduce(0) { sum, file in
            sum + (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        }
    }

    // MARK: Copying

    /// Gives a session a copy of another one's video. It is made somewhere else first, because a video in a session's folder
    /// has to be complete.
    public func copyVideo(from source: UUID, to id: UUID) throws {
        guard let video = try originalVideo(for: source) else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
        let copy = copies.appending(path: UUID().uuidString).appendingPathExtension(video.pathExtension)
        let isNew = !exists(folder(for: id))
        do {
            // The system shares the data between the two, so a copy takes almost no space.
            try FileManager.default.copyItem(at: video, to: copy)
            // Before the video, which makes the folder count as a session.
            for clip in try voices(of: source) {
                try createFolder(for: id)
                try FileManager.default.copyItem(at: voice(clip, of: source), to: voice(clip, of: id))
            }
            try moveIn(copy, for: id)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            // Or voices would stay without a run that anybody can delete.
            if isNew { try? FileManager.default.removeItem(at: folder(for: id)) }
            throw error
        }
    }

    /// Only at launch, when no copy is being made.
    public func removeUnfinishedCopies() throws {
        if exists(copies) { try FileManager.default.removeItem(at: copies) }
    }

    // MARK: Spoken comments

    private static let voicePrefix = "voice-"

    /// Where a comment is, or would be.
    public func voice(_ clip: UUID, of id: UUID) -> URL {
        folder(for: id).appending(path: "\(Self.voicePrefix)\(clip.uuidString).m4a")
    }

    public func addVoice(_ file: URL, clip: UUID, to id: UUID) throws {
        try createFolder(for: id)
        try FileManager.default.moveItem(at: file, to: voice(clip, of: id))
    }

    /// Of a copy that was never finished. A folder with anything else in it is left alone.
    public func removeLeftoverVoices(of id: UUID) throws {
        let files = try contents(of: folder(for: id))
        guard !files.isEmpty, files.allSatisfy({ $0.lastPathComponent.hasPrefix(Self.voicePrefix) }) else { return }
        try FileManager.default.removeItem(at: folder(for: id))
    }

    public func voices(of id: UUID) throws -> Set<UUID> {
        Set(try contents(of: folder(for: id)).compactMap { file in
            let name = file.deletingPathExtension().lastPathComponent
            return name.hasPrefix(Self.voicePrefix) ? UUID(uuidString: String(name.dropFirst(Self.voicePrefix.count))) : nil
        })
    }

    /// Only when nothing can be undone any more, as undo may bring one back.
    public func removeVoices(of id: UUID, except needed: Set<UUID>) throws {
        for clip in try voices(of: id).subtracting(needed) { try FileManager.default.removeItem(at: voice(clip, of: id)) }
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

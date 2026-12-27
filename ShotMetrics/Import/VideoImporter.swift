import CoreTransferable
import Foundation
import ShotMetricsMedia
import UniformTypeIdentifiers

/// Adds a video to the library after checking that it can be used.
@MainActor
struct VideoImporter {
    let store: SessionStore

    /// - Parameter file: a temporary copy. It is moved into the library, or removed if it can't be used.
    func importVideo(at file: URL) async throws -> Session {
        // Does nothing once the file has been moved.
        defer { try? FileManager.default.removeItem(at: file) }
        let facts = try await VideoInspector().inspect(file)
        try Task.checkCancellation()
        return try store.addVideo(file, filmedAt: facts.filmedAt)
    }
}

/// A video handed over by the system, copied to a place of our own because the system removes its file.
struct PickedVideo: Transferable {
    let file: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            PickedVideo(file: try copy(received.file))
        }
    }

    /// For the Files app, which gives access to its file only between these two calls.
    static func copyFromFiles(_ url: URL) async throws -> PickedVideo {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { url.stopAccessingSecurityScopedResource() }
        }
        // Coordinated reading downloads the file first if it is only in iCloud.
        var coordinationError: NSError?
        var result: Result<URL, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordinationError) { readable in
            result = Result { try copy(readable) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return PickedVideo(file: try result.get())
    }

    private static func copy(_ source: URL) throws -> URL {
        // The name comes from outside, so only a plain file extension is kept from it.
        let type = source.pathExtension
        let isPlain = (1...4).contains(type.count) && type.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).\(isPlain ? type : "mov")")
        do {
            try FileManager.default.copyItem(at: source, to: copy)
        } catch {
            // A copy that failed halfway takes up space.
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        return copy
    }
}

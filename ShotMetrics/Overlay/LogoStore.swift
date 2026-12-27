import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The user's own pictures for overlays. Shared by all sessions, because templates use them too.
struct LogoStore: Sendable {
    static let standard = LogoStore(folder: .applicationSupportDirectory.appending(path: "Logos"))
    /// Large enough for a logo in a 4K video, and small enough to keep in memory.
    private static let longestSide = 1_024

    struct NotAPicture: Error {}

    let folder: URL

    /// Decodes the picture and saves a new file, so that nothing else in the original comes along.
    func add(_ data: Data) throws -> UUID {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: Self.longestSide
              ] as CFDictionary)
        else { throw NotAPicture() }
        let id = UUID()
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil) else {
            throw NotAPicture()
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw NotAPicture() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try (result as Data).write(to: file(id), options: .atomic)
        return id
    }

    func image(_ id: UUID) -> CGImage? {
        CGImageSourceCreateWithURL(file(id) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    private func file(_ id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).png")
    }
}

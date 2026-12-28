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
    /// The same picture is only kept once.
    func add(_ data: Data) throws -> UUID {
        let picture = try Self.made(from: data)
        if let known = known(made: picture) { return known }
        let id = UUID()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try picture.write(to: file(id), options: .atomic)
        return id
    }

    /// The one that was added before, if it was.
    func known(_ data: Data) throws -> UUID? { known(made: try Self.made(from: data)) }

    private func known(made picture: Data) -> UUID? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.first { file in
            (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == picture.count && (try? Data(contentsOf: file)) == picture
        }.flatMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }
    }

    private static func made(from data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: Self.longestSide
              ] as CFDictionary)
        else { throw NotAPicture() }
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil) else {
            throw NotAPicture()
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw NotAPicture() }
        return result as Data
    }

    func image(_ id: UUID) -> CGImage? {
        CGImageSourceCreateWithURL(file(id) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    private func file(_ id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).png")
    }
}

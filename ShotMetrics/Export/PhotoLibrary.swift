import Photos

/// Adds videos to Photos. The app never asks to see what is there.
enum PhotoLibrary {
    struct NoAccess: Error {}

    static func save(_ video: URL) async throws {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else { throw NoAccess() }
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: video)
        }
    }
}

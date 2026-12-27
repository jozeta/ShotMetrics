import AVFoundation
import ShotMetricsCore
import SwiftUI

/// Small pictures from the videos. Made once and kept, because reading a video is slow.
struct ThumbnailStore: Sendable {
    static let standard = ThumbnailStore(folder: .cachesDirectory.appending(path: "Thumbnails"))

    let folder: URL

    private func file(for id: UUID) -> URL { folder.appending(path: "\(id).jpg") }

    /// `nil` when there is no video or it can't be read. A row without a picture still tells what the run is.
    @concurrent nonisolated func picture(of id: UUID, in folders: SessionFolders) async -> UIImage? {
        if let saved = UIImage(contentsOfFile: file(for: id).path(percentEncoded: false)) {
            // Unpacked here, so that scrolling doesn't have to.
            return await saved.byPreparingForDisplay() ?? saved
        }
        guard let video = try? folders.originalVideo(for: id) else { return nil }
        let grabber = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        grabber.appliesPreferredTrackTransform = true
        grabber.maximumSize = CGSize(width: 320, height: 320)
        // A picture nearby is much quicker than exactly this one. A time after the end gives the last one.
        grabber.requestedTimeToleranceBefore = .positiveInfinity
        grabber.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        guard let image = try? await grabber.image(at: CMTime(seconds: 2, preferredTimescale: 600)).image else { return nil }
        let picture = UIImage(cgImage: image)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // If it can't be kept, it is made again next time.
        try? picture.jpegData(compressionQuality: 0.7)?.write(to: file(for: id), options: .atomic)
        return picture
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: file(for: id))
    }
}

struct SessionThumbnail: View {
    let id: UUID
    let folders: SessionFolders
    @State private var picture: UIImage?

    var body: some View {
        Rectangle()
            .fill(Theme.selection)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    Image(systemName: "video").foregroundStyle(.secondary)
                }
            }
            .frame(width: 64, height: 64)
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
            .task(id: id) {
                // Rows that only fly past don't need one.
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                picture = await ThumbnailStore.standard.picture(of: id, in: folders)
            }
    }
}

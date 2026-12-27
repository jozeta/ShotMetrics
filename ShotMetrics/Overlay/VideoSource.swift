import AVFoundation

/// The facts about a recording that are needed to show it in another shape.
struct VideoSource: Sendable {
    let asset: AVURLAsset
    let track: CMPersistentTrackID
    /// As stored in the file, before it is turned.
    let naturalSize: CGSize
    /// Turns the stored picture the way the phone was held.
    let transform: CGAffineTransform
    let framesPerSecond: Double
    let duration: Double

    /// As it is shown.
    var size: CGSize {
        CGRect(origin: .zero, size: naturalSize).applying(transform).size
    }

    init(_ url: URL) async throws {
        asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let (size, transform, rate) = try await video.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let duration = try await asset.load(.duration).seconds
        guard size.width >= 1, size.height >= 1, duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        track = video.trackID
        naturalSize = size
        self.transform = transform
        framesPerSecond = rate > 0 ? Double(rate) : 30
        self.duration = duration
    }
}

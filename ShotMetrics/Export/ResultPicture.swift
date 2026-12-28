import AVFoundation
import CoreImage
import ShotMetricsCore
import UIKit

/// The result of a run as a still picture, drawn like the overlay.
struct ResultPicture: Sendable {
    struct Failed: Error {}

    /// The largest upright shape in feeds, and good in a message.
    static let size = CGSize(width: 1_080, height: 1_350)
    private static let context = CIContext()

    let run: OverlayRun
    let showsScores: Bool
    /// `nil` for a plain background.
    let source: VideoSource?

    var scene: OverlayScene {
        // It tells the whole result, also when the video is trimmed.
        var run = run
        run.follow([])
        return OverlayScene(at: run.end, run: run, template: .results(of: run, showsScores: showsScores).using(.chosen), aspect: .portrait)
    }

    /// Made from nothing, so the file says nothing about when or where the video was filmed.
    func jpeg() async throws -> Data {
        let frame = CGRect(origin: .zero, size: Self.size)
        let plain = CIImage(color: CIColor(red: 0.06, green: 0.07, blue: 0.08)).cropped(to: frame)
        var picture = plain
        if let source {
            picture = Self.darkened(try await still(of: source))
        }
        if let text = OverlayRenderer.standard.image(of: scene, in: Self.size) { picture = text.composited(over: picture) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = Self.context.createCGImage(picture, from: frame, format: .RGBA8, colorSpace: space),
              let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.9)
        else { throw Failed() }
        return data
    }

    /// Dark enough to read white text on, whatever was filmed.
    static func darkened(_ picture: CIImage) -> CIImage {
        CIImage(color: CIColor(red: 0.03, green: 0.04, blue: 0.05, alpha: 0.85)).cropped(to: picture.extent).composited(over: picture)
    }

    /// The moment of the last shot, filling the picture.
    private func still(of source: VideoSource) async throws -> CIImage {
        let generator = AVAssetImageGenerator(asset: source.asset)
        generator.appliesPreferredTrackTransform = true
        generator.dynamicRangePolicy = .forceSDR
        // Large enough to fill the height also when the video is wide.
        generator.maximumSize = CGSize(width: 0, height: Self.size.height * 1.5)
        let seconds = min(max(0, run.end), max(0, source.duration - 0.05))
        let image = CIImage(cgImage: try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
        let scale = max(Self.size.width / image.extent.width, Self.size.height / image.extent.height)
        let filled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return filled.transformed(by: CGAffineTransform(
            translationX: (Self.size.width - filled.extent.width) / 2, y: (Self.size.height - filled.extent.height) / 2
        )).cropped(to: CGRect(origin: .zero, size: Self.size))
    }
}

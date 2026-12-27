import AVFoundation
import CoreImage
import ShotMetricsCore

/// An overlay ready to be drawn at any time in the recording.
struct OverlayPainting: Sendable {
    let run: OverlayRun
    let template: OverlayTemplate
    let renderer: OverlayRenderer

    func scene(at seconds: Double, aspect: OverlayAspect) -> OverlayScene {
        OverlayScene(at: seconds, run: run, template: template, aspect: aspect)
    }
}

/// Tells the compositor what to do with the frames.
///
/// Unchecked because `NSValue` isn't marked as sendable. Nothing here changes after it is made.
final class OverlayInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    /// All of the recording, and a little more for rounding.
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    /// The clock moves also when the picture doesn't.
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid

    let track: CMPersistentTrackID
    let layout: FrameLayout
    let painting: OverlayPainting?
    private let naturalSize: CGSize
    private let transform: CGAffineTransform

    init(source: VideoSource, layout: FrameLayout, painting: OverlayPainting?) {
        timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: source.duration + 1, preferredTimescale: 600))
        track = source.track
        requiredSourceTrackIDs = [NSNumber(value: source.track)]
        self.layout = layout
        self.painting = painting
        naturalSize = source.naturalSize
        transform = source.transform
    }

    /// From the stored picture to its place in the frame, both with the origin at the bottom left.
    func placement(from stored: CGSize, in frame: CGSize) -> CGAffineTransform {
        let shown = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let scale = frame.width / Double(layout.width)
        let picture = layout.picture
        // The file counts from the top, and Core Image from the bottom, so it is turned over on the way in and out.
        return CGAffineTransform(scaleX: naturalSize.width / stored.width, y: naturalSize.height / stored.height)
            .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: naturalSize.height))
            .concatenating(transform)
            .concatenating(CGAffineTransform(translationX: -shown.minX, y: -shown.minY))
            .concatenating(CGAffineTransform(scaleX: picture.width / shown.width, y: picture.height / shown.height))
            .concatenating(CGAffineTransform(translationX: picture.x, y: picture.y))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: frame.height))
    }
}

/// Puts the recording and the overlay together. The same for the player, the frame grabber and the export, which is
/// why they can't show different things.
final class OverlayCompositor: NSObject, AVVideoCompositing {
    let sourcePixelBufferAttributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: [
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_32BGRA
        ]
    ]
    // swiftlint:disable:next identifier_name
    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ]

    // Half-transparent boxes look as they do elsewhere on the phone when colours are mixed in sRGB.
    private let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any, .cacheIntermediates: false
    ])

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    /// Each frame is finished before this returns, so there is never one waiting to be cancelled.
    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        autoreleasepool {
            guard let instruction = request.videoCompositionInstruction as? OverlayInstruction,
                  let output = request.renderContext.newPixelBuffer()
            else {
                request.finish(with: CocoaError(.featureUnsupported))
                return
            }
            let frame = CGSize(width: CVPixelBufferGetWidth(output), height: CVPixelBufferGetHeight(output))
            let bounds = CGRect(origin: .zero, size: frame)
            var image = CIImage(color: .black).cropped(to: bounds)
            if let buffer = request.sourceFrame(byTrackID: instruction.track) {
                let stored = CIImage(cvPixelBuffer: buffer)
                let placement = instruction.placement(from: stored.extent.size, in: frame)
                image = stored
                    .transformed(by: placement, highQualityDownsample: request.renderContext.highQualityRendering)
                    .composited(over: image)
            }
            if let painting = instruction.painting {
                // The composition runs on the recording's own time.
                let scene = painting.scene(at: request.compositionTime.seconds, aspect: instruction.layout.overlayAspect)
                if let overlay = painting.renderer.image(of: scene, in: frame) { image = overlay.composited(over: image) }
            }
            let destination = CIRenderDestination(pixelBuffer: output)
            destination.colorSpace = CGColorSpace(name: CGColorSpace.itur_709)
            do {
                // Waiting tells if it failed, as it does without access to the graphics chip in the background.
                _ = try context.startTask(toRender: image.cropped(to: bounds), to: destination).waitUntilCompleted()
                request.finish(withComposedVideoFrame: output)
            } catch {
                request.finish(with: error)
            }
        }
    }
}

extension AVVideoComposition {
    /// - Parameter painting: `nil` shows the recording without an overlay.
    static func overlay(
        on source: VideoSource, layout: FrameLayout, framesPerSecond: Double, painting: OverlayPainting?
    ) -> AVVideoComposition {
        let composition = AVMutableVideoComposition()
        composition.customVideoCompositorClass = OverlayCompositor.self
        composition.renderSize = CGSize(width: layout.width, height: layout.height)
        composition.frameDuration = CMTime(value: 1_000, timescale: CMTimeScale((framesPerSecond * 1_000).rounded()))
        composition.instructions = [OverlayInstruction(source: source, layout: layout, painting: painting)]
        // Standard colours, which every phone and app shows the same way.
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        return composition
    }
}

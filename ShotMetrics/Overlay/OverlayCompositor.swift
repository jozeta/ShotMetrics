import AVFoundation
import CoreImage
import ShotMetricsCore

/// An overlay ready to be drawn at any time in the recording.
struct OverlayPainting: Sendable {
    enum Subject: Hashable, Sendable {
        case run(OverlayRun)
        case comparison(ComparedRuns)
    }

    let subject: Subject
    let template: OverlayTemplate
    /// When the video doesn't run on the recording's own time.
    private var map: TimeMap?
    let renderer: OverlayRenderer
    /// Drawn on the recording by hand.
    private(set) var sketches: [Sketch] = []
    /// The name of the app is shown in a corner, as on free videos.
    private(set) var hasMark = false

    init(run: OverlayRun, template: OverlayTemplate, sketches: [Sketch] = [], renderer: OverlayRenderer) {
        self.init(subject: .run(run), template: template, renderer: renderer)
        self.sketches = sketches
    }

    init(subject: Subject, template: OverlayTemplate, renderer: OverlayRenderer) {
        self.subject = subject
        self.template = template
        self.renderer = renderer
    }

    func following(_ map: TimeMap?) -> OverlayPainting {
        var copy = self
        copy.map = map
        return copy
    }

    func marked(_ hasMark: Bool) -> OverlayPainting {
        var copy = self
        copy.hasMark = hasMark
        return copy
    }

    /// - Parameter time: where in the video.
    func sketches(at time: Double) -> [Sketch] {
        let seconds = map?.sourceTime(atOutput: time) ?? time
        return sketches.filter { $0.isShown(at: seconds) }
    }

    /// Just before and after the beep and every shot, in the time of the video. What shows only briefly shows then.
    var changes: [Double] {
        let changes = switch subject {
        case .run(let run): run.changes
        case .comparison(let runs): runs.changes
        }
        return changes.flatMap { [$0 - 0.05, $0 + 0.05] }.compactMap { map == nil ? $0 : map?.outputTime(atSource: $0) }
    }

    /// - Parameter time: where in the video. The clock shows real time, however slow the picture is.
    func scene(at time: Double, aspect: OverlayAspect) -> OverlayScene {
        let seconds = map?.sourceTime(atOutput: time) ?? time
        return switch subject {
        case .run(let run): OverlayScene(at: seconds, run: run, template: template, aspect: aspect)
        case .comparison(let runs): OverlayScene(at: seconds, runs: runs, template: template, aspect: aspect)
        }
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

    let pictures: [VideoSource.Picture]
    let layout: FrameLayout
    let painting: OverlayPainting?
    /// The same in every picture, so it is drawn once.
    let mark: CIImage?

    init(source: VideoSource, layout: FrameLayout, painting: OverlayPainting?) {
        timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: source.duration + 1, preferredTimescale: 600))
        pictures = source.pictures
        requiredSourceTrackIDs = source.pictures.map { NSNumber(value: $0.track) }
        self.layout = layout
        self.painting = painting
        mark = painting?.mark(seconds: source.duration, layout: layout)
    }

    /// From the stored picture to its place in the frame, both with the origin at the bottom left.
    func placement(of pane: FrameLayout.Pane, from stored: CGSize, in frame: CGSize) -> CGAffineTransform {
        let naturalSize = pictures[pane.source].naturalSize, transform = pictures[pane.source].transform
        let shown = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let scale = frame.width / Double(layout.width)
        let picture = pane.picture, centre = CGPoint(x: picture.x + picture.width / 2, y: picture.y + picture.height / 2)
        // The file counts from the top, and Core Image from the bottom, so it is turned over on the way in and out.
        return CGAffineTransform(scaleX: naturalSize.width / stored.width, y: naturalSize.height / stored.height)
            .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: naturalSize.height))
            .concatenating(transform)
            .concatenating(CGAffineTransform(translationX: -shown.minX, y: -shown.minY))
            .concatenating(CGAffineTransform(scaleX: picture.width / shown.width, y: picture.height / shown.height))
            .concatenating(CGAffineTransform(translationX: -picture.width / 2, y: -picture.height / 2))
            // Downwards is positive here, so this is clockwise.
            .concatenating(CGAffineTransform(rotationAngle: pane.rotation * .pi / 180))
            .concatenating(CGAffineTransform(translationX: centre.x, y: centre.y))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: frame.height))
    }

    /// The part of the frame that a recording is seen in, with the origin at the bottom left.
    func area(of pane: FrameLayout.Pane, in frame: CGSize) -> CGRect {
        let scale = frame.width / Double(layout.width), area = pane.area
        return CGRect(
            x: area.x * scale, y: frame.height - (area.y + area.height) * scale, width: area.width * scale, height: area.height * scale
        )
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

    private static func put(
        _ picture: CIImage, _ pane: FrameLayout.Pane, area: CGRect, in frame: CGSize, over below: CIImage
    ) -> CIImage {
        var picture = picture.cropped(to: area)
        if pane.opacity < 1 {
            picture = picture.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: pane.opacity)])
        }
        guard pane.hasOutline else { return picture.composited(over: below) }
        let line = max(1, min(frame.width, frame.height) * 0.003)
        let edge = CIImage(color: .white).cropped(to: area.insetBy(dx: -line, dy: -line))
        return picture.composited(over: edge.composited(over: below))
    }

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
            for pane in instruction.layout.panes where instruction.pictures.indices.contains(pane.source) {
                guard let buffer = request.sourceFrame(byTrackID: instruction.pictures[pane.source].track) else { continue }
                let stored = CIImage(cvPixelBuffer: buffer)
                let placement = instruction.placement(of: pane, from: stored.extent.size, in: frame)
                let picture = stored.transformed(by: placement, highQualityDownsample: request.renderContext.highQualityRendering)
                image = Self.put(picture, pane, area: instruction.area(of: pane, in: frame), in: frame, over: image)
            }
            if let painting = instruction.painting {
                // Under the times, which have to be readable.
                let sketches = painting.sketches(at: request.compositionTime.seconds)
                if let drawn = painting.renderer.image(of: sketches, on: instruction.layout, in: frame) {
                    image = drawn.composited(over: image)
                }
                let scene = painting.scene(at: request.compositionTime.seconds, aspect: instruction.layout.overlayAspect)
                if let overlay = painting.renderer.image(of: scene, in: frame) { image = overlay.composited(over: image) }
                if let mark = instruction.mark {
                    // It was drawn for the size of the layout, which the player can change.
                    let scale = CGAffineTransform(
                        scaleX: frame.width / Double(instruction.layout.width), y: frame.height / Double(instruction.layout.height)
                    )
                    image = mark.transformed(by: scale).composited(over: image)
                }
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

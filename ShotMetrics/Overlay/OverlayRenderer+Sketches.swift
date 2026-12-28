import CoreImage
import ShotMetricsCore
import UIKit

extension Sketch {
    /// To choose from. Lime, white, red and blue.
    static let colours: [OverlayColour] = [
        .lime, .white, OverlayColour(red: 1, green: 0.27, blue: 0.23), OverlayColour(red: 0.35, green: 0.72, blue: 1)
    ]

    /// Of the picture's shorter side.
    private static let thickness = 0.011

    static func lineWidth(in picture: CGSize) -> Double { max(1, min(picture.width, picture.height) * thickness) }

    /// - Parameter picture: where the recording is, with the origin at the top left.
    func path(in picture: CGRect) -> CGPath {
        let places = points.map { CGPoint(x: picture.minX + $0.x * picture.width, y: picture.minY + $0.y * picture.height) }
        let path = CGMutablePath()
        guard let first = places.first, let last = places.last else { return path }
        switch shape {
        case .line:
            path.addLines(between: places)
        case .circle:
            path.addEllipse(in: CGRect(x: first.x, y: first.y, width: last.x - first.x, height: last.y - first.y).standardized)
        case .arrow:
            path.addLines(between: [first, last])
            let length = hypot(last.x - first.x, last.y - first.y), angle = atan2(last.y - first.y, last.x - first.x)
            let head = min(length * 0.6, Self.lineWidth(in: picture.size) * 5)
            let turns: [CGFloat] = [angle + .pi * 0.8, angle - .pi * 0.8]
            let sides = turns.map { CGPoint(x: last.x + CoreGraphics.cos($0) * head, y: last.y + CoreGraphics.sin($0) * head) }
            path.addLines(between: [sides[0], last, sides[1]])
        }
        return path
    }
}

extension OverlayRenderer {
    /// What is drawn by hand, in its place on the recording.
    ///
    /// - Returns: a picture as large as the frame with the origin at the bottom left. `nil` when there is nothing to draw.
    func image(of sketches: [Sketch], on layout: FrameLayout, in frame: CGSize) -> CIImage? {
        let sketches = sketches.filter(\.isDrawable)
        guard !sketches.isEmpty, layout.width > 0 else { return nil }
        let scale = frame.width / Double(layout.width), place = layout.picture
        let picture = CGRect(x: place.x * scale, y: place.y * scale, width: place.width * scale, height: place.height * scale)
        return drawn(SketchKey(sketches: sketches, picture: picture, frame: frame)) {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
                data: nil, width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            // Counts from the top, as the sketches do.
            context.translateBy(x: 0, y: frame.height)
            context.scaleBy(x: 1, y: -1)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            let width = Sketch.lineWidth(in: picture.size)
            for sketch in sketches {
                let path = sketch.path(in: picture)
                // A dark edge, so that it can be seen on any picture.
                for (colour, width) in [(OverlayColour(red: 0, green: 0, blue: 0, opacity: 0.55), width * 1.6), (sketch.colour, width)] {
                    context.addPath(path)
                    context.setStrokeColor(colour.cgColor)
                    context.setLineWidth(width)
                    context.strokePath()
                }
            }
            return context.makeImage().map { CIImage(cgImage: $0) }
        }
    }
}

struct SketchKey: Hashable {
    let sketches: [Sketch]
    let picture: CGRect
    let frame: CGSize
}

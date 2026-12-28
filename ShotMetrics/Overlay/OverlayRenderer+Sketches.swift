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
        case .text:
            break
        }
        return path
    }
}

// MARK: - Texts

extension Sketch {
    /// Texts are always laid out on a picture with a shorter side of this many points, and then scaled. The letters of a font are wider
    /// in small sizes, so the lines could otherwise be broken elsewhere in the exported video than on the screen.
    private static let layoutSide = 1_000.0

    private static func textScale(in picture: CGSize) -> Double { max(min(picture.width, picture.height), 1) / layoutSide }

    private func letters(_ more: [NSAttributedString.Key: Any] = [:]) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let font = UIFont.systemFont(ofSize: Self.layoutSide * 0.06, weight: .bold)
        return NSAttributedString(string: text ?? "", attributes: [.font: font, .paragraphStyle: paragraph].merging(more) { $1 })
    }

    /// Around the letters. All of it is inside the picture, also when its middle is close to an edge.
    ///
    /// - Parameter picture: where the recording is, with the origin at the top left.
    func textBox(in picture: CGRect) -> CGRect {
        guard let middle = points.first, text != nil else { return .null }
        let scale = Self.textScale(in: picture.size)
        let room = CGSize(width: (picture.width / scale * 0.9).rounded(), height: (picture.height / scale).rounded())
        let size = letters().boundingRect(with: room, options: .usesLineFragmentOrigin, context: nil).size
        let width = min(size.width.rounded(.up) * scale, picture.width), height = min(size.height.rounded(.up) * scale, picture.height)
        let x = picture.minX + middle.x * picture.width - width / 2, y = picture.minY + middle.y * picture.height - height / 2
        return CGRect(
            x: min(max(x, picture.minX), picture.maxX - width), y: min(max(y, picture.minY), picture.maxY - height),
            width: width, height: height
        )
    }

    /// - Parameter context: counts from the top.
    fileprivate func drawText(in context: CGContext, picture: CGRect) {
        let box = textBox(in: picture)
        guard !box.isNull else { return }
        let scale = Self.textScale(in: picture.size)
        context.saveGState()
        UIGraphicsPushContext(context)
        defer {
            UIGraphicsPopContext()
            context.restoreGState()
        }
        context.translateBy(x: box.minX, y: box.minY)
        context.scaleBy(x: scale, y: scale)
        // Whole points, or a rounding error could break a line that just fits.
        let area = CGRect(x: 0, y: 0, width: (box.width / scale).rounded(.up), height: (box.height / scale).rounded(.up))
        // A dark edge under the letters, so that they can be read on any picture. Its width is a part of the letters' size, in percent.
        let edge: [NSAttributedString.Key: Any] = [.strokeColor: UIColor.black.withAlphaComponent(0.7), .strokeWidth: 16]
        letters(edge).draw(with: area, options: .usesLineFragmentOrigin, context: nil)
        letters([.foregroundColor: UIColor(cgColor: colour.cgColor)])
            .draw(with: area, options: .usesLineFragmentOrigin, context: nil)
    }
}

extension Sketch {
    /// A video that fills another shape loses its edges, and a text that reaches into them loses letters.
    func isTextCutOff(in layout: FrameLayout) -> Bool {
        guard shape == .text, isDrawable else { return false }
        let place = layout.picture
        let box = textBox(in: CGRect(x: place.x, y: place.y, width: place.width, height: place.height))
        // Half a pixel is only rounding.
        return !CGRect(x: 0, y: 0, width: layout.width, height: layout.height).insetBy(dx: -0.5, dy: -0.5).contains(box)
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
                guard sketch.shape != .text else {
                    sketch.drawText(in: context, picture: picture)
                    continue
                }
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

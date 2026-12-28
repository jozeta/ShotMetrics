import CoreImage
import os
import ShotMetricsCore
import UIKit

/// Where an element ended up in a frame, for the designer's handles.
struct OverlayBox: Equatable {
    /// From the top left corner, in the units of the frame.
    let centre: CGPoint
    let size: CGSize
    /// Degrees clockwise.
    let rotation: Double
}

/// Draws an `OverlayScene`. The only place that does, for preview, thumbnails and export alike.
///
/// Each element is drawn once and reused until it changes, so that a frame only has to put pictures together.
final class OverlayRenderer: Sendable {
    /// What decides how an element looks, apart from where it is.
    private struct Key: Hashable {
        let content: OverlayScene.Content
        let style: OverlayStyle
        let height: Double
        let frame: CGSize
        /// A part of the frame.
        let widest: Double
    }

    struct Drawing {
        let image: CIImage
        /// Without the room for outline and shadow around it.
        let box: CGSize
    }

    /// Elements never reach the very edge.
    private static let largestPart = 0.96

    private let logo: @Sendable (UUID) -> CGImage?
    private let cache = OSAllocatedUnfairLock(uncheckedState: [Key: Drawing]())

    /// As large as the frame, so only the last few are kept.
    private let sketchCache = OSAllocatedUnfairLock(uncheckedState: [SketchKey: CIImage]())

    init(logo: @escaping @Sendable (UUID) -> CGImage?) {
        self.logo = logo
    }

    /// - Returns: the elements on a transparent background, with the origin at the bottom left. `nil` if there are none.
    func image(of scene: OverlayScene, in frame: CGSize) -> CIImage? {
        scene.items.reduce(nil) { below, item in
            guard item.opacity > 0, let drawing = drawing(of: item, in: frame) else { return below }
            let below = item.shade > 0 ? Self.darkened(below, by: item.shade, in: frame) : below
            let box = box(of: item, drawing: drawing, in: frame)
            let extent = drawing.image.extent
            var image = drawing.image
            if item.scale == 1, box.rotation == 0 {
                // On whole pixels the text stays sharp.
                image = image.transformed(by: CGAffineTransform(
                    translationX: (box.centre.x - extent.width / 2).rounded(),
                    y: (frame.height - box.centre.y - extent.height / 2).rounded()
                ))
            } else {
                image = image.transformed(by: CGAffineTransform(translationX: -extent.width / 2, y: -extent.height / 2)
                    .concatenating(CGAffineTransform(scaleX: item.scale, y: item.scale))
                    // Upwards is positive here, which turns the other way.
                    .concatenating(CGAffineTransform(rotationAngle: -box.rotation * .pi / 180))
                    .concatenating(CGAffineTransform(translationX: box.centre.x, y: frame.height - box.centre.y)))
            }
            if let slide = item.slide { image = image.transformed(by: Self.move(image.extent, slide, in: frame)) }
            if item.opacity < 1 {
                image = image.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: item.opacity)
                ])
            }
            return below.map { image.composited(over: $0) } ?? image
        }
    }

    /// All the way out is just outside the picture, whatever the size of the element is.
    private static func move(_ extent: CGRect, _ slide: OverlaySlide, in frame: CGSize) -> CGAffineTransform {
        switch slide.edge {
        case .left: CGAffineTransform(translationX: -extent.maxX * slide.amount, y: 0)
        case .right: CGAffineTransform(translationX: (frame.width - extent.minX) * slide.amount, y: 0)
        // Upwards is positive here.
        case .top: CGAffineTransform(translationX: 0, y: (frame.height - extent.minY) * slide.amount)
        case .bottom: CGAffineTransform(translationX: 0, y: -extent.maxY * slide.amount)
        }
    }

    /// Where the elements belong, also while they are on their way.
    func boxes(of scene: OverlayScene, in frame: CGSize) -> [UUID: OverlayBox] {
        var boxes: [UUID: OverlayBox] = [:]
        for item in scene.items {
            if let drawing = drawing(of: item, in: frame) { boxes[item.elementID] = box(of: item, drawing: drawing, in: frame) }
        }
        return boxes
    }

    func drawn(_ key: SketchKey, by draw: () -> CIImage?) -> CIImage? {
        if let known = sketchCache.withLockUnchecked({ $0[key] }) { return known }
        guard let made = draw() else { return nil }
        sketchCache.withLockUnchecked { cache in
            if cache.count >= 3 { cache.removeAll() }
            cache[key] = made
        }
        return made
    }

    // MARK: Placing

    private func box(of item: OverlayScene.Item, drawing: Drawing, in frame: CGSize) -> OverlayBox {
        let angle = item.placement.rotation * .pi / 180
        let size = drawing.box
        // Half of the upright rectangle around the turned box.
        let reach = CGSize(
            width: (abs(cos(angle)) * size.width + abs(sin(angle)) * size.height) / 2,
            height: (abs(sin(angle)) * size.width + abs(cos(angle)) * size.height) / 2
        )
        func inside(_ value: Double, _ reach: Double, _ length: Double) -> Double {
            reach * 2 > length ? length / 2 : min(max(value, reach), length - reach)
        }
        return OverlayBox(
            centre: CGPoint(
                x: inside(item.placement.x * frame.width - item.anchor.side * size.width, reach.width, frame.width),
                y: inside(item.placement.y * frame.height, reach.height, frame.height)
            ),
            size: size, rotation: item.placement.rotation
        )
    }

    // MARK: Drawing

    private func drawing(of item: OverlayScene.Item, in frame: CGSize) -> Drawing? {
        var style = item.style
        // Added when the pictures are put together.
        style.opacity = 1
        let height = item.placement.size * min(frame.width, frame.height)
        // Beside another run, a text must not reach into its half.
        let widest = min(item.maximumWidth ?? 1, Self.largestPart)
        let key = Key(content: item.content, style: style, height: height, frame: frame, widest: widest)
        if let known = cache.withLockUnchecked({ $0[key] }) { return known }
        guard let made = draw(key) else { return nil }
        cache.withLockUnchecked { cache in
            // The clock makes a new picture for every hundredth, so old ones have to go.
            if cache.count > 240 { cache.removeAll() }
            cache[key] = made
        }
        return made
    }

    private func draw(_ key: Key) -> Drawing? {
        guard key.height.isFinite, key.height >= 1 else { return nil }
        switch key.content {
        case .text(let lines):
            let full = TextLayout(lines: lines, style: key.style, height: key.height)
            // A long name gets smaller instead of ending outside the picture.
            let fit = min(1, key.frame.width * key.widest / full.box.width, key.frame.height * Self.largestPart / full.box.height)
            let layout = fit < 1 ? TextLayout(lines: lines, style: key.style, height: key.height * fit) : full
            return draw(box: layout.box, filledHeight: layout.filledHeight, style: key.style, height: key.height * fit) { context, origin in
                layout.draw(in: context, from: origin)
            }
        case .disqualified(let reason):
            let plate = DisqualifiedPlate(reason: reason, style: key.style)
            let height = plate.height(
                asLargeAs: key.height, widest: key.frame.width * key.widest, tallest: key.frame.height * Self.largestPart
            )
            var style = key.style
            // The plate has its own.
            style.background = .clear
            style.outlineWidth = 0
            return draw(box: plate.size(height: height), style: style, height: height) { context, origin in
                plate.draw(in: context, from: origin, height: height)
            }
        case .icon(let icon):
            let padding = key.style.background.opacity > 0 ? key.style.padding * key.height : 0
            let side = key.height + padding * 2
            return draw(box: CGSize(width: side, height: side), style: key.style, height: key.height) { context, origin in
                let area = CGRect(x: origin.x + padding, y: origin.y + padding, width: key.height, height: key.height)
                context.addPath(icon.path(in: area, isFlipped: true))
                if key.style.outlineWidth > 0 {
                    context.setLineWidth(key.style.outlineWidth * key.height * 2)
                    context.setLineJoin(.round)
                    context.setStrokeColor(key.style.outlineColour.cgColor)
                    context.strokePath()
                    context.addPath(icon.path(in: area, isFlipped: true))
                }
                context.setFillColor(key.style.textColour.cgColor)
                context.fillPath()
            }
        case .image(let id):
            guard let picture = logo(id), picture.width > 0, picture.height > 0 else { return nil }
            let ratio = Double(picture.width) / Double(picture.height)
            let height = min(key.height, key.frame.height * Self.largestPart, key.frame.width * key.widest / ratio)
            let size = CGSize(width: height * ratio, height: height)
            return draw(box: size, style: key.style, height: height) { context, origin in
                context.interpolationQuality = .high
                context.draw(picture, in: CGRect(origin: origin, size: size))
            }
        }
    }

    func draw(
        box: CGSize, filledHeight: Double? = nil, style: OverlayStyle, height: Double, content: (CGContext, CGPoint) -> Void
    ) -> Drawing? {
        let blur = style.hasShadow ? height * 0.12 : 0
        let margin = (blur * 2 + style.outlineWidth * height + 1).rounded(.up)
        // Larger than any video: the numbers in the template are damaged.
        guard [box.width, box.height, margin].allSatisfy({ $0.isFinite && (0...20_000).contains($0) }) else { return nil }
        let width = Int((box.width + margin * 2).rounded(.up)), tall = Int((box.height + margin * 2).rounded(.up))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: tall, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        // In the middle of the picture, so that both have the same centre.
        let origin = CGPoint(x: (Double(width) - box.width) / 2, y: (Double(tall) - box.height) / 2)

        if style.hasShadow {
            context.setShadow(offset: CGSize(width: 0, height: -blur / 3), blur: blur, color: UIColor.black.withAlphaComponent(0.8).cgColor)
        }
        // The shadow belongs to everything together, not to each letter on its own box.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let filled = filledHeight ?? box.height
        if style.background.opacity > 0, filled > 0 {
            let radius = min(style.cornerRadius * height, min(box.width, filled) / 2)
            // From the top, as the text is.
            let area = CGRect(x: origin.x, y: origin.y + box.height - filled, width: box.width, height: filled)
            context.addPath(CGPath(roundedRect: area, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.setFillColor(style.background.cgColor)
            context.fillPath()
        }
        content(context, origin)
        context.endTransparencyLayer()
        return context.makeImage().map { Drawing(image: CIImage(cgImage: $0), box: box) }
    }
}

extension OverlayStyle.Alignment {
    /// Where the edge is from the middle, in widths.
    var side: Double {
        switch self {
        case .leading: -0.5
        case .center: 0
        case .trailing: 0.5
        }
    }
}

extension OverlayColour {
    var cgColor: CGColor {
        UIColor(red: red, green: green, blue: blue, alpha: opacity).cgColor
    }
}

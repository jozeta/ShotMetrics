import CoreImage
import ShotMetricsCore
import UIKit

extension OverlayBox {
    /// The upright rectangle around it.
    var reach: CGRect {
        let angle = rotation * .pi / 180
        let width = abs(cos(angle)) * size.width + abs(sin(angle)) * size.height
        let height = abs(sin(angle)) * size.width + abs(cos(angle)) * size.height
        return CGRect(x: centre.x - width / 2, y: centre.y - height / 2, width: width, height: height)
    }
}

/// The name of the app on free videos, small and where nothing else is.
extension OverlayPainting {
    private static let text = "ShotMetrics"

    /// A part of the shorter side of the picture.
    private static func letters(in frame: CGSize) -> NSAttributedString {
        let size = min(frame.width, frame.height) * 0.028
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.8)
        shadow.shadowBlurRadius = size * 0.2
        shadow.shadowOffset = CGSize(width: 0, height: size * 0.05)
        return NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: UIColor.white.withAlphaComponent(0.8), .shadow: shadow
        ])
    }

    /// From the top left corner. It stays there for all of the video, so every moment has to have room for it.
    /// - Returns: `nil` for a video without a mark.
    func markPlace(seconds: Double, aspect: OverlayAspect, in frame: CGSize) -> CGRect? {
        guard hasMark else { return nil }
        let text = Self.letters(in: frame).size(), side = min(frame.width, frame.height), margin = side * 0.025
        let size = CGSize(width: text.width.rounded(.up), height: text.height.rounded(.up))
        let left = margin, right = frame.width - size.width - margin, middle = (frame.width - size.width) / 2
        let top = margin, bottom = frame.height - size.height - margin
        // The corners first, and then along the sides.
        let steps = stride(from: 0.1, to: 0.95, by: 0.05).map { top + (bottom - top) * $0 }
        let places = [(right, bottom), (left, bottom), (right, top), (left, top), (middle, bottom), (middle, top)]
            + steps.reversed().flatMap { [(right, $0), (left, $0)] }
        let times = Array(stride(from: 0, through: max(seconds, 0), by: max(seconds / 24, 0.25))) + changes
        let taken = times.flatMap { time in
            renderer.boxes(of: scene(at: time, aspect: aspect), in: frame).values.map(\.reach)
        }
        func covered(_ place: CGRect) -> Double {
            taken.reduce(0) { sum, box in
                let shared = box.intersection(place)
                return shared.isNull ? sum : sum + shared.width * shared.height
            }
        }
        let rectangles = places.map { CGRect(origin: CGPoint(x: $0.0, y: $0.1), size: size) }
        // An overlay that fills the picture leaves no free place. Then it is where it covers the least.
        return rectangles.first { covered($0) == 0 } ?? rectangles.min { covered($0) < covered($1) }
    }

    func mark(seconds: Double, layout: FrameLayout) -> CIImage? {
        let frame = CGSize(width: layout.width, height: layout.height)
        guard let place = markPlace(seconds: seconds, aspect: layout.overlayAspect, in: frame) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Room for the shadow.
        let room = place.height / 2, whole = CGSize(width: place.width + room * 2, height: place.height + room * 2)
        let drawn = UIGraphicsImageRenderer(size: whole, format: format).image { _ in
            Self.letters(in: frame).draw(at: CGPoint(x: room, y: room))
        }
        // Core Image counts from the bottom.
        return CIImage(image: drawn)?.transformed(by: CGAffineTransform(
            translationX: place.minX - room, y: frame.height - place.maxY - room
        ))
    }
}

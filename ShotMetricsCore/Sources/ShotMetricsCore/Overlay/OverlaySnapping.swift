import Foundation

/// Helps the user line up elements while dragging them.
public struct OverlaySnapping: Hashable, Sendable {
    public struct Point: Hashable, Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public let x: Double
    public let y: Double
    /// Where to draw a line from top to bottom, if the element snapped sideways.
    public let verticalGuide: Double?
    /// Where to draw a line from left to right.
    public let horizontalGuide: Double?

    /// Snaps to the middle of the frame and to the middle of the other elements. Stays inside the frame.
    public static func snap(x: Double, y: Double, to others: [Point], within distance: Double) -> OverlaySnapping {
        func nearest(_ value: Double, _ lines: [Double]) -> Double? {
            lines.filter { abs($0 - value) <= distance }.min { abs($0 - value) < abs($1 - value) }
        }
        let column = nearest(x, [0.5] + others.map(\.x))
        let row = nearest(y, [0.5] + others.map(\.y))
        return OverlaySnapping(
            x: min(max(column ?? x, 0), 1), y: min(max(row ?? y, 0), 1), verticalGuide: column, horizontalGuide: row
        )
    }

    /// Degrees from -180 to 180, straight when it is nearly straight.
    public static func angle(_ degrees: Double) -> Double {
        let turned = degrees.remainder(dividingBy: 360)
        let straight = (turned / 90).rounded() * 90
        return abs(turned - straight) <= 4 ? straight : turned
    }
}

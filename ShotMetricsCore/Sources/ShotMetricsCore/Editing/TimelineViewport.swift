/// Which part of the recording the timeline shows. The playhead is always in the middle.
public struct TimelineViewport: Hashable, Sendable {
    /// The closest zoom: 20 ms across the screen.
    public static let shortest = 0.02
    /// Room for a time label on the ruler, in points.
    private static let labelWidth = 70.0
    private static let rulerSteps = [0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 30, 60, 120, 300, 600]

    public let duration: Double
    public private(set) var visibleSeconds: Double
    private var middle: Double

    public init(duration: Double, center: Double, visibleSeconds: Double) {
        self.duration = duration.isFinite ? max(duration, 0) : 0
        self.visibleSeconds = Self.shortest
        middle = 0
        self.visibleSeconds = clamped(visibleSeconds)
        self.center = center
    }

    /// Where the playhead is, in seconds.
    public var center: Double {
        get { middle }
        set {
            // Players report an undefined time before they are ready.
            guard newValue.isFinite else { return }
            middle = min(max(newValue, 0), duration)
        }
    }

    /// - Parameter factor: above 1 shows more detail.
    public mutating func zoom(by factor: Double) {
        guard factor.isFinite, factor > 0 else { return }
        visibleSeconds = clamped(visibleSeconds / factor)
    }

    private func clamped(_ seconds: Double) -> Double {
        min(max(seconds, Self.shortest), max(duration, Self.shortest))
    }

    public func secondsPerPoint(width: Double) -> Double {
        visibleSeconds / max(width, 1)
    }

    public func offset(of seconds: Double, width: Double) -> Double {
        width / 2 + (seconds - middle) / secondsPerPoint(width: width)
    }

    public func seconds(atOffset offset: Double, width: Double) -> Double {
        middle + (offset - width / 2) * secondsPerPoint(width: width)
    }

    /// Seconds between two labels on the ruler.
    public func rulerStep(width: Double) -> Double {
        let needed = Self.labelWidth * secondsPerPoint(width: width)
        return Self.rulerSteps.first { $0 >= needed } ?? 600
    }
}

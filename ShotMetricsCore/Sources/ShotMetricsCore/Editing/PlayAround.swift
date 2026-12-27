/// The part of a video to play when a shot is chosen, as set by the user.
public struct PlayAround: Hashable, Sendable {
    public static let standard = PlayAround(before: standardSeconds, after: standardSeconds, repeats: true)
    private static let standardSeconds = 1.0
    /// What can be chosen, before and after the shot.
    public static let seconds = 0.0...15.0

    public let before: Double
    public let after: Double
    /// Starts again at the end instead of stopping.
    public let repeats: Bool

    public init(before: Double, after: Double, repeats: Bool) {
        func usable(_ seconds: Double) -> Double {
            seconds.isFinite ? min(max(seconds, Self.seconds.lowerBound), Self.seconds.upperBound) : Self.standardSeconds
        }
        self.before = usable(before)
        self.after = usable(after)
        self.repeats = repeats
    }

    /// `nil` when there is nothing to play.
    public func range(around shot: Double, in video: ClosedRange<Double>) -> ClosedRange<Double>? {
        guard video.contains(shot) else { return nil }
        let start = max(shot - before, video.lowerBound), end = min(shot + after, video.upperBound)
        return start < end ? start...end : nil
    }
}

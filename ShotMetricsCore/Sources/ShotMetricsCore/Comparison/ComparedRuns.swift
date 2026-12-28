/// What an overlay can tell about two runs. Worked out once per edit, like `OverlayRun`.
public struct ComparedRuns: Hashable, Sendable {
    public private(set) var first: OverlayRun
    public private(set) var second: OverlayRun
    public let timeline: ComparisonTimeline
    /// In the order they are fired.
    private let pairs: [Pair]
    /// The parts of the recordings that the overlay may tell about.
    private let limits: BySide<Limits>
    /// Of the comparison, those that are in the video.
    private(set) var parts: [ClosedRange<Double>]

    private struct Pair: Hashable, Sendable {
        /// In each recording.
        let first: Double
        let second: Double
        let lead: Lead
    }

    private struct Limits: Hashable, Sendable {
        let lowest: Double
        let highest: Double
    }

    public init(first: OverlayRun, second: OverlayRun, timeline: ComparisonTimeline, gaps: ShotGaps) {
        self.first = first
        self.second = second
        self.timeline = timeline
        parts = [0...max(0, timeline.duration)]
        pairs = ShotPairing(first: first, second: second, gaps: gaps).rows.compactMap { row in
            guard let one = row.first, let other = row.second, let lead = row.lead else { return nil }
            return Pair(first: one.seconds, second: other.seconds, lead: lead)
        }
        limits = BySide(first: Self.limits(of: first, timeline.clips.first), second: Self.limits(of: second, timeline.clips.second))
        followParts()
    }

    /// - Parameter parts: of the comparison, those that are in the video, in order.
    public func showing(_ parts: [ClosedRange<Double>]) -> ComparedRuns {
        guard !parts.isEmpty else { return self }
        var copy = self
        copy.parts = parts
        copy.followParts()
        return copy
    }

    /// The runs come with the parts of their own recordings.
    private mutating func followParts() {
        let ofFirst = parts.map { seconds(of: .first, atOutput: $0.lowerBound)...seconds(of: .first, atOutput: $0.upperBound) }
        let ofSecond = parts.map { seconds(of: .second, atOutput: $0.lowerBound)...seconds(of: .second, atOutput: $0.upperBound) }
        first.follow(ofFirst)
        second.follow(ofSecond)
    }

    public subscript(side: RunSide) -> OverlayRun { side == .first ? first : second }

    /// Where in a recording the overlay is. Goes on when the picture stands still, so that what fades away has time to do so, unless
    /// something of the run was trimmed away there: that never happens.
    public func seconds(of side: RunSide, atOutput seconds: Double) -> Double {
        min(max(timeline.sourceTime(of: side, atOutput: seconds), limits[side].lowest), limits[side].highest)
    }

    /// One of the runs as if its recording never stood still, for what has a place in the comparison and not in a recording.
    func goingOn(_ side: RunSide) -> OverlayRun {
        var run = self[side]
        run.follow(parts.map {
            timeline.sourceTime(of: side, atOutput: $0.lowerBound)...timeline.sourceTime(of: side, atOutput: $0.upperBound)
        })
        return run
    }

    /// - Returns: `nil` when the run has no beep.
    public func secondsFromBeep(of side: RunSide, atOutput seconds: Double) -> Double? {
        self[side].secondsFromBeep(timeline.sourceTime(of: side, atOutput: seconds))
    }

    /// Known when both have fired the shot.
    func lead(atOutput seconds: Double) -> Lead? {
        let first = self.seconds(of: .first, atOutput: seconds) + 0.0005, second = self.seconds(of: .second, atOutput: seconds) + 0.0005
        return pairs.last { $0.first <= first && $0.second <= second }?.lead
    }

    private static func limits(of run: OverlayRun, _ clip: ClosedRange<Double>) -> Limits {
        let events = run.shots.map(\.seconds) + (run.beepSeconds.map { [$0] } ?? [])
        return Limits(
            lowest: events.contains { $0 < clip.lowerBound - 0.0005 } ? clip.lowerBound : -.infinity,
            highest: events.contains { $0 > clip.upperBound + 0.0005 } ? clip.upperBound : .infinity
        )
    }
}

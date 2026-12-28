/// What an overlay can tell about two runs. Worked out once per edit, like `OverlayRun`.
public struct ComparedRuns: Hashable, Sendable {
    public private(set) var first: OverlayRun
    public private(set) var second: OverlayRun
    public let timeline: ComparisonTimeline
    /// In the order they are fired.
    private let pairs: [Pair]
    /// The parts of the recordings that the overlay may tell about.
    private let limits: BySide<Limits>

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
        pairs = ShotPairing(first: first, second: second, gaps: gaps).rows.compactMap { row in
            guard let one = row.first, let other = row.second, let lead = row.lead else { return nil }
            return Pair(first: one.seconds, second: other.seconds, lead: lead)
        }
        limits = BySide(first: Self.limits(of: first, timeline.clips.first), second: Self.limits(of: second, timeline.clips.second))
        let end = timeline.duration
        self.first.endSeconds = self.seconds(of: .first, atOutput: end)
        self.second.endSeconds = self.seconds(of: .second, atOutput: end)
    }

    /// - Parameter seconds: where in the comparison the video ends.
    public func ending(atOutput seconds: Double) -> ComparedRuns {
        var copy = self
        copy.first.endSeconds = self.seconds(of: .first, atOutput: seconds)
        copy.second.endSeconds = self.seconds(of: .second, atOutput: seconds)
        return copy
    }

    public subscript(side: RunSide) -> OverlayRun { side == .first ? first : second }

    /// Where in a recording the overlay is. Goes on when the picture stands still, so that what fades away has time to do so, unless
    /// something of the run was trimmed away there: that never happens.
    public func seconds(of side: RunSide, atOutput seconds: Double) -> Double {
        min(max(timeline.sourceTime(of: side, atOutput: seconds), limits[side].lowest), limits[side].highest)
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

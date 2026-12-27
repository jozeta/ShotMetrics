/// The results of two runs next to each other.
public struct ComparisonSummary: Hashable, Sendable {
    public enum Metric: Hashable, Sendable, CaseIterable {
        case total, firstShot, averageSplit, fastestSplit, slowestSplit, points, hitFactor
    }

    public enum Value: Hashable, Sendable {
        case time(DisplayTime)
        case points(Int)
        case hitFactor(Double)
    }

    public struct Line: Hashable, Sendable {
        public let metric: Metric
        public let first: Value?
        public let second: Value?
        /// `nil` when they are equal, or when one of them is missing.
        public let better: RunSide?
    }

    /// Leaves out what neither of the runs has.
    public let lines: [Line]

    public init(first: OverlayRun, second: OverlayRun) {
        lines = Metric.allCases.compactMap { metric in
            let (one, other) = (Self.value(metric, of: first), Self.value(metric, of: second))
            guard one != nil || other != nil else { return nil }
            return Line(metric: metric, first: one, second: other, better: Self.better(one, other))
        }
    }

    private static func value(_ metric: Metric, of run: OverlayRun) -> Value? {
        // The time to the first shot is no split.
        let splits = run.shots.filter { $0.number > 1 }.map(\.split)
        return switch metric {
        case .total: run.total.map(Value.time)
        case .firstShot: run.shots.first.map { .time($0.time) }
        case .averageSplit: DisplayTime.average(of: splits).map(Value.time)
        case .fastestSplit: splits.min().map(Value.time)
        case .slowestSplit: splits.max().map(Value.time)
        // An unfinished score isn't a result.
        case .points: run.summary.isComplete ? .points(run.summary.totalPoints) : nil
        case .hitFactor: run.summary.isComplete ? run.summary.hitFactor.map(Value.hitFactor) : nil
        }
    }

    /// Short times are good, and so are many points.
    private static func better(_ first: Value?, _ second: Value?) -> RunSide? {
        switch (first, second) {
        case (.time(let one), .time(let other)): one == other ? nil : one < other ? .first : .second
        case (.points(let one), .points(let other)): one == other ? nil : one > other ? .first : .second
        case (.hitFactor(let one), .hitFactor(let other)): one == other ? nil : one > other ? .first : .second
        default: nil
        }
    }
}

extension DisplayTime {
    /// Whole hundredths, rounded to the nearest.
    static func average(of times: [DisplayTime]) -> DisplayTime? {
        guard !times.isEmpty else { return nil }
        return DisplayTime(hundredths: (times.map(\.hundredths).reduce(0, +) * 2 + times.count) / (times.count * 2))
    }
}

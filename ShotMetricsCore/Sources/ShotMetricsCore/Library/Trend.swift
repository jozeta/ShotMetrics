import Foundation

public enum TrendMetric: String, Sendable, CaseIterable {
    case firstShot, averageSplit, total, points, hitFactor

    /// Another stage has other targets and distances, so these say nothing across stages.
    public var needsDrill: Bool { [.total, .points, .hitFactor].contains(self) }
    var needsScore: Bool { [.points, .hitFactor].contains(self) }

    func value(of result: RunResult) -> Double? {
        guard result.shots > 0 else { return nil }
        return switch self {
        case .firstShot: result.firstShot?.seconds
        case .averageSplit: result.averageSplit?.seconds
        case .total: result.total?.seconds
        case .points: Double(result.points)
        case .hitFactor: result.hitFactor
        }
    }
}

/// How one number has changed from run to run.
public struct Trend: Hashable, Sendable {
    public struct Point: Hashable, Sendable, Identifiable {
        /// Of the session.
        public let id: UUID
        public let date: Date
        public let value: Double
    }

    /// The oldest first.
    public let points: [Point]
    /// Left out because some shots have no score yet.
    public let incompleteScores: Int
    /// Left out because there is nothing to show, such as a run without shots.
    public let withoutValue: Int

    /// `nil` when a stage or drill has to be chosen first.
    public init?(_ metric: TrendMetric, of records: [RunRecord], filter: RunFilter) {
        guard !metric.needsDrill || filter.drill != nil else { return nil }
        var points: [Point] = [], incomplete = 0, empty = 0
        for record in records where filter.includes(record) {
            guard let value = metric.value(of: record.result) else {
                empty += 1
                continue
            }
            if metric.needsScore, !record.result.isScoreComplete {
                incomplete += 1
            } else {
                points.append(Point(id: record.id, date: record.date, value: value))
            }
        }
        self.points = points.sorted { $0.date < $1.date }
        incompleteScores = incomplete
        withoutValue = empty
    }
}

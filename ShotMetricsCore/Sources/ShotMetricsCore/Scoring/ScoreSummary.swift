/// Penalties that don't belong to a single shot in the recording.
public struct Penalties: Hashable, Sendable, Codable {
    public var procedurals: Int
    /// Misses without a shot of their own, such as a target that was never fired at.
    public var additionalMisses: Int
    /// No-shoot hits by a bullet that also scored.
    public var additionalNoShoots: Int

    public init(procedurals: Int = 0, additionalMisses: Int = 0, additionalNoShoots: Int = 0) {
        self.procedurals = procedurals
        self.additionalMisses = additionalMisses
        self.additionalNoShoots = additionalNoShoots
    }

    var points: Int {
        [procedurals, additionalMisses, additionalNoShoots].map(Self.usable).reduce(0, +) * Self.pointsEach
    }

    /// Keeps a count from a damaged file from overflowing or from turning into bonus points.
    static func usable(_ count: Int) -> Int {
        min(max(count, 0), 999)
    }
}

/// The result of a run, worked out from the score of each shot.
public struct ScoreSummary: Hashable, Sendable {
    public let pointsBeforePenalties: Int
    /// A positive number: how much is taken off.
    public let penaltyPoints: Int
    /// Never below zero (rule 9.5.5).
    public let totalPoints: Int
    public let unscoredShots: Int
    /// Points per second. `nil` without a time. Provisional while `isComplete` is false.
    public let hitFactor: Double?
    /// Every shot has a score, and there is at least one.
    public let isComplete: Bool
    private let counts: [ShotScore: Int]

    /// - Parameters:
    ///   - scores: one entry per shot in the run, `nil` where it isn't scored yet.
    ///   - time: the last shot, or the official time when the user entered one.
    public init(scores: [ShotScore?], powerLevel: PowerLevel, penalties: Penalties = Penalties(), time: DisplayTime?) {
        let scored = scores.compactMap(\.self)
        let values = scored.map { $0.points(at: powerLevel) }

        pointsBeforePenalties = values.filter { $0 > 0 }.reduce(0, +)
        penaltyPoints = penalties.points - values.filter { $0 < 0 }.reduce(0, +)
        totalPoints = max(0, pointsBeforePenalties - penaltyPoints)
        unscoredShots = scores.count - scored.count
        isComplete = !scores.isEmpty && unscoredShots == 0

        if let time, time.hundredths > 0 {
            hitFactor = Double(totalPoints) / time.seconds
        } else {
            hitFactor = nil
        }

        var counts = Dictionary(grouping: scored, by: \.self).mapValues(\.count)
        counts[.miss, default: 0] += Penalties.usable(penalties.additionalMisses)
        counts[.noShoot, default: 0] += Penalties.usable(penalties.additionalNoShoots)
        self.counts = counts
    }

    /// How many hits of one kind, including misses and no-shoots entered without a shot.
    public func count(of score: ShotScore) -> Int {
        counts[score, default: 0]
    }
}

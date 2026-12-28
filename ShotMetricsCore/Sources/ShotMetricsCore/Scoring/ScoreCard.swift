/// The hits on the targets, counted after the run. In a match that is known, but not which shot made which hole.
public struct ScoreCard: Hashable, Sendable, Codable {
    public var alpha: Int
    public var charlie: Int
    public var delta: Int
    public var steel: Int
    public var misses: Int
    public var noShoots: Int
    public var procedurals: Int
    /// How many of the misses are steel. Not in cards that were saved before it was counted.
    public var steelLeft: Int?

    public init(
        alpha: Int = 0, charlie: Int = 0, delta: Int = 0, steel: Int = 0, misses: Int = 0, noShoots: Int = 0, procedurals: Int = 0,
        steelLeft: Int? = nil
    ) {
        self.alpha = alpha
        self.charlie = charlie
        self.delta = delta
        self.steel = steel
        self.misses = misses
        self.noShoots = noShoots
        self.procedurals = procedurals
        self.steelLeft = steelLeft
    }

    /// A damaged file can say anything.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func count(_ key: CodingKeys) throws -> Int { Penalties.usable(try values.decode(Int.self, forKey: key)) }
        self.init(
            alpha: try count(.alpha), charlie: try count(.charlie), delta: try count(.delta), steel: try count(.steel),
            misses: try count(.misses), noShoots: try count(.noShoots), procedurals: try count(.procedurals),
            steelLeft: try values.decodeIfPresent(Int.self, forKey: .steelLeft).map(Penalties.usable)
        )
    }

    /// One for each hit, as if they had been shots.
    var scores: [ShotScore] {
        [(ShotScore.alpha, alpha), (.charlie, charlie), (.delta, delta), (.steel, steel), (.miss, misses), (.noShoot, noShoots)]
            .flatMap { Array(repeating: $0.0, count: Penalties.usable($0.1)) }
    }
}

/// A score card being filled in. It starts with the best possible result, so that only what differs needs a tap.
public struct StageHits: Hashable, Sendable {
    public enum Kind: Hashable, Sendable, CaseIterable {
        case charlie, delta, miss, steelLeft, noShoot, procedural
    }

    public let stage: MatchStage
    private var counts: [Kind: Int] = [:]
    private static let paper: [Kind] = [.charlie, .delta, .miss]
    /// More than anybody gets on a stage.
    private static let mostPenalties = 50

    public init(stage: MatchStage) {
        self.stage = stage
    }

    /// Goes on with a card that was saved.
    public init(stage: MatchStage, card: ScoreCard) {
        self.stage = stage
        // The number of targets may have been corrected since, so what is missing now needn't have been left standing.
        let steelLeft = card.steelLeft ?? min(stage.steel - card.steel, card.misses)
        set(steelLeft, of: .steelLeft)
        set(card.charlie, of: .charlie)
        set(card.delta, of: .delta)
        set(card.misses - steelLeft, of: .miss)
        set(card.noShoots, of: .noShoot)
        set(card.procedurals, of: .procedural)
    }

    public subscript(kind: Kind) -> Int { counts[kind, default: 0] }

    /// How many there can be, with what is counted already.
    public func limit(of kind: Kind) -> Int {
        switch kind {
        case .charlie, .delta, .miss: stage.paperHits - Self.paper.filter { $0 != kind }.map { self[$0] }.reduce(0, +)
        case .steelLeft: stage.steel
        // Rules 9.4.2 and 9.4.3.
        case .noShoot: stage.noShoots * 2
        case .procedural: Self.mostPenalties
        }
    }

    public mutating func set(_ count: Int, of kind: Kind) {
        counts[kind] = min(max(count, 0), limit(of: kind))
    }

    /// What isn't anything else.
    public var alpha: Int { stage.paperHits - Self.paper.map { self[$0] }.reduce(0, +) }

    public var card: ScoreCard {
        ScoreCard(
            alpha: alpha, charlie: self[.charlie], delta: self[.delta], steel: stage.steel - self[.steelLeft],
            misses: self[.miss] + self[.steelLeft], noShoots: self[.noShoot], procedurals: self[.procedural],
            steelLeft: self[.steelLeft]
        )
    }
}

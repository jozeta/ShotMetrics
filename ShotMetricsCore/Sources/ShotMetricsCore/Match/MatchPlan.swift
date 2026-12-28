import Foundation

public struct MatchShooter: Hashable, Sendable, Codable, Identifiable {
    public let id: UUID
    public var name: String
    public var division: Division?
    public var isMajor: Bool

    public init(id: UUID = UUID(), name: String, division: Division? = nil, isMajor: Bool = false) {
        self.id = id
        self.name = name
        self.division = division
        self.isMajor = isMajor
    }
}

/// What there is to hit on a stage.
public struct MatchStage: Hashable, Sendable, Codable, Identifiable {
    public static let mostTargets = 40
    /// Scored hits on each paper target.
    public static let hits = 1...6

    public let number: Int
    public var paper: Int { didSet { paper = Self.usable(paper) } }
    public var hitsPerPaper: Int { didSet { hitsPerPaper = Self.usableHits(hitsPerPaper) } }
    public var steel: Int { didSet { steel = Self.usable(steel) } }
    public var noShoots: Int { didSet { noShoots = Self.usable(noShoots) } }

    public var id: Int { number }

    public init(number: Int, paper: Int, hitsPerPaper: Int = 2, steel: Int, noShoots: Int) {
        self.number = number
        self.paper = Self.usable(paper)
        self.hitsPerPaper = Self.usableHits(hitsPerPaper)
        self.steel = Self.usable(steel)
        self.noShoots = Self.usable(noShoots)
    }

    /// A damaged file can say anything.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            number: try values.decode(Int.self, forKey: .number), paper: try values.decode(Int.self, forKey: .paper),
            hitsPerPaper: try values.decode(Int.self, forKey: .hitsPerPaper), steel: try values.decode(Int.self, forKey: .steel),
            noShoots: try values.decode(Int.self, forKey: .noShoots)
        )
    }

    public var paperHits: Int { paper * hitsPerPaper }
    /// The fewest shots that can give a full score.
    public var rounds: Int { paperHits + steel }
    public var maximumPoints: Int { rounds * 5 }

    private static func usable(_ count: Int) -> Int { min(max(count, 0), mostTargets) }
    private static func usableHits(_ count: Int) -> Int { min(max(count, hits.lowerBound), hits.upperBound) }
}

/// A run that was filmed in a match.
public struct MatchRun: Hashable, Sendable {
    public let session: UUID
    public let shooter: UUID
    public let stage: Int
    public let date: Date
    public let result: RunResult

    public init(session: UUID, shooter: UUID, stage: Int, date: Date, result: RunResult) {
        self.session = session
        self.shooter = shooter
        self.stage = stage
        self.date = date
        self.result = result
    }

    /// Has both a time and a score.
    public var isScored: Bool { result.isScoreComplete && result.hitFactor != nil }
}

/// Who shoots, and what: decided before the match.
public struct MatchPlan: Hashable, Sendable, Codable {
    /// Raise this when the format changes, and convert older versions in `init(data:)`.
    public static let currentVersion = 1
    public static let mostShooters = 60

    /// In the order they shoot.
    public var shooters: [MatchShooter]
    public var stages: [MatchStage]

    public init(shooters: [MatchShooter] = [], stages: [MatchStage] = [MatchStage(number: 1, paper: 4, steel: 0, noShoots: 0)]) {
        self.shooters = shooters
        self.stages = stages
    }

    public func encoded() throws -> Data { try VersionedFile(version: Self.currentVersion, document: self).encoded() }

    public init(data: Data) throws(SessionDocument.LoadingError) {
        self = try VersionedFile.document(in: data, upTo: Self.currentVersion)
        // There is always one, and the screen of the match counts on it.
        guard !stages.isEmpty else { throw .damaged }
    }

    /// Those that somebody shoots in, in the order of the shooters.
    public var divisions: [Division] {
        var seen: Set<Division> = []
        return shooters.compactMap(\.division).filter { seen.insert($0).inserted }
    }

    /// The same match for one division.
    public func only(_ division: Division) -> MatchPlan {
        MatchPlan(shooters: shooters.filter { $0.division == division }, stages: stages)
    }

    /// The latest one, as somebody can shoot again.
    public func run(of shooter: UUID, on stage: Int, in runs: [MatchRun]) -> MatchRun? {
        runs.filter { $0.shooter == shooter && $0.stage == stage }.max { $0.date < $1.date }
    }

    /// The first in the order who hasn't shot the stage. `nil` when all have.
    public func next(on stage: Int, after runs: [MatchRun]) -> MatchShooter? {
        shooters.first { run(of: $0.id, on: stage, in: runs) == nil }
    }

    /// All have shot the stage and been scored.
    public func isFinished(_ stage: Int, runs: [MatchRun]) -> Bool {
        !shooters.isEmpty && shooters.allSatisfy { run(of: $0.id, on: stage, in: runs)?.isScored == true }
    }
}

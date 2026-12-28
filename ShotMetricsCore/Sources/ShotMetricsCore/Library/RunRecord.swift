import Foundation

/// What a run came to. Worked out when it is saved, so that a long library doesn't have to read every document.
public struct RunResult: Hashable, Sendable {
    public var shots: Int
    public var unscoredShots: Int
    public var firstShot: DisplayTime?
    /// Between the shots. The time to the first one isn't a split.
    public var averageSplit: DisplayTime?
    public var fastestSplit: DisplayTime?
    public var slowestSplit: DisplayTime?
    /// The official time when there is one.
    public var total: DisplayTime?
    public var points: Int
    public var hitFactor: Double?
    /// Also misses and no-shoots without a shot of their own.
    public var hits: [ShotScore: Int] = [:]

    public var procedurals = 0

    /// Only then are the points and the hit factor a result. The hits can be counted on the targets when no shot was heard.
    public var isScoreComplete: Bool { unscoredShots == 0 && (shots > 0 || !hits.isEmpty) }

    public init(
        shots: Int = 0, unscoredShots: Int = 0, firstShot: DisplayTime? = nil, averageSplit: DisplayTime? = nil,
        total: DisplayTime? = nil, points: Int = 0, hitFactor: Double? = nil
    ) {
        self.shots = shots
        self.unscoredShots = unscoredShots
        self.firstShot = firstShot
        self.averageSplit = averageSplit
        self.total = total
        self.points = points
        self.hitFactor = hitFactor
    }

    public init(_ document: SessionDocument, division: Division?) {
        let timing = document.timing, score = document.score(in: division)
        // Without a beep there are no times, but the shots can be scored, and the official time be written by hand.
        let shots = timing?.shots.count ?? document.markers.shots.count
        guard shots > 0 || document.scoreCard != nil else {
            self.init()
            return
        }
        let splits = timing?.shots.dropFirst().map(\.split.hundredths) ?? []
        self.init(
            shots: shots, unscoredShots: score.unscoredShots, firstShot: timing?.firstShot,
            // Whole hundredths, rounded to the nearest.
            averageSplit: splits.isEmpty ? nil : DisplayTime(hundredths: (splits.reduce(0, +) * 2 + splits.count) / (splits.count * 2)),
            total: document.officialTime ?? timing?.total, points: score.totalPoints, hitFactor: score.hitFactor
        )
        fastestSplit = splits.min().map { DisplayTime(hundredths: $0) }
        slowestSplit = splits.max().map { DisplayTime(hundredths: $0) }
        procedurals = Penalties.usable(document.scoreCard?.procedurals ?? document.penalties.procedurals)
        // A shot that was taken again says nothing about the hits.
        for kind in ShotScore.allCases where kind != .retry && score.count(of: kind) > 0 { hits[kind] = score.count(of: kind) }
    }
}

/// A saved run as the library and the trends see it.
public struct RunRecord: Hashable, Sendable, Identifiable {
    public let id: UUID
    public let date: Date
    /// The user's own name for it. Empty for most.
    public let title: String
    public let shooter: String
    public let drill: String
    public let division: Division?
    public let tags: [String]
    public let notes: String
    /// The town it was filmed in. Empty when that isn't known.
    public let place: String
    private let showsPlace: Bool
    /// The competition it belongs to.
    public let match: RunMatch?
    /// Its number in the match. `nil` when it has none, or isn't in a match.
    public let stage: Int?
    public let result: RunResult

    /// - Parameter showsPlace: whether the place is a part of the name. It can always be searched for.
    public init(
        id: UUID, date: Date, title: String, shooter: String, drill: String, division: Division?, tags: [String],
        notes: String, place: String = "", showsPlace: Bool = true, match: RunMatch? = nil, stage: Int? = nil,
        result: RunResult
    ) {
        self.id = id
        self.date = date
        self.title = title
        self.shooter = shooter
        self.drill = drill
        self.division = division
        self.tags = tags
        self.notes = notes
        self.place = place
        self.showsPlace = showsPlace
        self.match = match
        self.stage = match == nil ? nil : stage.flatMap { RunMatch.stages.contains($0) ? $0 : nil }
        self.result = result
    }

    /// What it is called in a list. `nil` when only the date can tell it apart.
    public var name: String? {
        let own = [title, drill].first { !$0.allSatisfy(\.isWhitespace) }
        guard showsPlace, !place.allSatisfy(\.isWhitespace) else { return own }
        guard let own else { return place }
        // "Match in Uppsala" already says it.
        return own.localizedStandardContains(place) ? own : "\(own), \(place)"
    }
}

/// Names and tags are typed by hand, so "Bill drill" and "bill drill " are the same.
func isSame(_ left: String, _ right: String) -> Bool {
    left.trimmingCharacters(in: .whitespaces).compare(right.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) == .orderedSame
}

public enum RunTags {
    public static let longest = 40
    public static let most = 20

    /// Without the "#" that some write.
    private static func trimmed(_ tag: String) -> String {
        let words = tag.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
    }

    /// Each tag once, and no more or longer than there is room for.
    public static func clean(_ tags: [String]) -> [String] {
        Array(unique(tags.map { String(trimmed($0).prefix(longest)) }).prefix(most))
    }

    private static func unique(_ tags: [String]) -> [String] {
        var kept: [String] = []
        for tag in tags where !tag.isEmpty && !kept.contains(where: { isSame($0, tag) }) { kept.append(tag) }
        return kept
    }

    private static func pieces(of text: String) -> [String] {
        text.split { ",;\n".contains($0) }.map(String.init)
    }

    /// `nil` when they don't all fit, so that nothing the user wrote disappears.
    public static func adding(_ text: String, to tags: [String]) -> [String]? {
        let all = unique((tags + pieces(of: text)).map(trimmed))
        return all.count <= most && all.allSatisfy { $0.count <= longest } ? all : nil
    }

    /// From one line of text, with commas between.
    public static func read(_ text: String) -> [String] {
        clean(pieces(of: text))
    }
}

import Foundation

/// What a run came to. Worked out when it is saved, so that a long library doesn't have to read every document.
public struct RunResult: Hashable, Sendable {
    public var shots: Int
    public var unscoredShots: Int
    public var firstShot: DisplayTime?
    /// Between the shots. The time to the first one isn't a split.
    public var averageSplit: DisplayTime?
    /// The official time when there is one.
    public var total: DisplayTime?
    public var points: Int
    public var hitFactor: Double?

    /// Only then are the points and the hit factor a result.
    public var isScoreComplete: Bool { shots > 0 && unscoredShots == 0 }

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
        guard let timing = document.timing, !timing.shots.isEmpty else {
            self.init()
            return
        }
        let score = document.score(in: division), splits = timing.shots.dropFirst().map(\.split.hundredths)
        self.init(
            shots: timing.shots.count, unscoredShots: score.unscoredShots, firstShot: timing.firstShot,
            // Whole hundredths, rounded to the nearest.
            averageSplit: splits.isEmpty ? nil : DisplayTime(hundredths: (splits.reduce(0, +) * 2 + splits.count) / (splits.count * 2)),
            total: document.officialTime ?? timing.total, points: score.totalPoints, hitFactor: score.hitFactor
        )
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
    public let result: RunResult

    public init(
        id: UUID, date: Date, title: String, shooter: String, drill: String, division: Division?, tags: [String],
        notes: String, result: RunResult
    ) {
        self.id = id
        self.date = date
        self.title = title
        self.shooter = shooter
        self.drill = drill
        self.division = division
        self.tags = tags
        self.notes = notes
        self.result = result
    }

    /// What it is called in a list. `nil` when only the date can tell it apart.
    public var name: String? {
        [title, drill].first { !$0.allSatisfy(\.isWhitespace) }
    }
}

/// Names and tags are typed by hand, so "Bill drill" and "bill drill " are the same.
func isSame(_ left: String, _ right: String) -> Bool {
    left.trimmingCharacters(in: .whitespaces).compare(right.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) == .orderedSame
}

public enum RunTags {
    public static let longest = 40
    public static let most = 20

    /// Each tag once, without the "#" that some write.
    public static func clean(_ tags: [String]) -> [String] {
        var kept: [String] = []
        for tag in tags {
            let words = tag.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let text = String(words.drop { $0 == "#" }.prefix(longest)).trimmingCharacters(in: .whitespaces)
            if !text.isEmpty, !kept.contains(where: { isSame($0, text) }) { kept.append(text) }
        }
        return Array(kept.prefix(most))
    }

    /// From one line of text, with commas between.
    public static func read(_ text: String) -> [String] {
        clean(text.split { ",;\n".contains($0) }.map(String.init))
    }
}

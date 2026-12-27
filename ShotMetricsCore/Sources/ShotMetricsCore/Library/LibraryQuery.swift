import Foundation

/// Leaves out runs that don't match. Shared by the library and the trends.
public struct RunFilter: Hashable, Sendable {
    public var shooter: String?
    public var drill: String?
    public var division: Division?
    public var tag: String?
    public var since: Date?

    public init(shooter: String? = nil, drill: String? = nil, division: Division? = nil, tag: String? = nil, since: Date? = nil) {
        self.shooter = shooter
        self.drill = drill
        self.division = division
        self.tag = tag
        self.since = since
    }

    public var isEmpty: Bool { self == RunFilter() }

    public func includes(_ record: RunRecord) -> Bool {
        shooter.map { isSame($0, record.shooter) } ?? true
            && drill.map { isSame($0, record.drill) } ?? true
            && division.map { $0 == record.division } ?? true
            && tag.map { tag in record.tags.contains { isSame($0, tag) } } ?? true
            && since.map { record.date >= $0 } ?? true
    }
}

/// What the library shows, and in what order.
public struct LibraryQuery: Hashable, Sendable {
    public enum Sort: String, Sendable, CaseIterable {
        case newest, oldest, name, shortestTime, highestHitFactor
    }

    public var text: String
    public var filter: RunFilter
    public var sort: Sort

    public init(text: String = "", filter: RunFilter = RunFilter(), sort: Sort = .newest) {
        self.text = text
        self.filter = filter
        self.sort = sort
    }

    public func apply(to records: [RunRecord]) -> [RunRecord] {
        // Every word has to be found, but they can be in different places.
        let words = Self.folded(text).split(whereSeparator: \.isWhitespace)
        let found = records.filter { record in
            guard filter.includes(record) else { return false }
            guard !words.isEmpty else { return true }
            let written = Self.folded(
                ([record.title, record.shooter, record.drill, record.division?.rawValue ?? "", record.notes, record.place,
                  record.match?.name ?? "", record.stage.map { "Stage \($0)" } ?? ""] + record.tags)
                    .joined(separator: "\n")
            )
            return words.allSatisfy { written.contains($0) }
        }
        return sorted(found)
    }

    /// The same whatever case and accents are used.
    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The newest first among equals, and those without a value last.
    private func sorted(_ records: [RunRecord]) -> [RunRecord] {
        let newest = records.sorted { $0.date > $1.date }
        func by<Value>(_ value: (RunRecord) -> Value?, _ isBefore: (Value, Value) -> Bool) -> [RunRecord] {
            // Sorting keeps the order of equals only when it is told to.
            newest.enumerated().map { (place: $0.offset, record: $0.element, value: value($0.element)) }.sorted { left, right in
                switch (left.value, right.value) {
                case (let one?, let other?):
                    if isBefore(one, other) { return true }
                    return isBefore(other, one) ? false : left.place < right.place
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return left.place < right.place
                }
            }.map(\.record)
        }
        return switch sort {
        case .newest: newest
        case .oldest: newest.reversed()
        case .name: by(\.name) { $0.localizedStandardCompare($1) == .orderedAscending }
        case .shortestTime: by(\.result.total, <)
        case .highestHitFactor: by({ $0.result.isScoreComplete ? $0.result.hitFactor : nil }, >)
        }
    }
}

/// What there is to filter by.
public struct RunChoices: Hashable, Sendable {
    public let shooters: [String]
    public let drills: [String]
    public let divisions: [Division]
    public let tags: [String]

    public init(_ records: [RunRecord]) {
        // The latest way of writing a name is the one that is shown.
        let newest = records.sorted { $0.date > $1.date }
        func each(_ texts: [String]) -> [String] {
            var seen: Set<String> = [], kept: [String] = []
            for text in texts.map({ $0.trimmingCharacters(in: .whitespaces) }) where !text.isEmpty {
                if seen.insert(text.folding(options: .caseInsensitive, locale: nil)).inserted { kept.append(text) }
            }
            return kept.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        shooters = each(newest.map(\.shooter))
        drills = each(newest.map(\.drill))
        tags = each(newest.flatMap(\.tags))
        let used = Set(newest.compactMap(\.division))
        divisions = Division.allCases.filter(used.contains)
    }
}

import Foundation

/// A competition that several runs belong to, one or more for each stage.
public struct RunMatch: Hashable, Sendable, Identifiable {
    public static let stages = 1...40

    /// Two matches can have the same name.
    public let id: UUID
    public let name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    /// The number after the highest one. `nil` when there are no more.
    public static func nextStage(after used: [Int?]) -> Int? {
        let next = (used.compactMap(\.self).filter(stages.contains).max() ?? 0) + 1
        return stages.contains(next) ? next : nil
    }

    /// In the order of the stages, and as they were filmed within one. Those without a number come last.
    public static func inOrder(_ runs: [RunRecord]) -> [RunRecord] {
        runs.sorted { ($0.stage ?? .max, $0.date, $0.id.uuidString) < ($1.stage ?? .max, $1.date, $1.id.uuidString) }
    }
}

/// What the library lists: a run, or a match with its runs.
public enum LibraryEntry: Hashable, Sendable, Identifiable {
    case run(RunRecord)
    case match(RunMatch, [RunRecord])

    public var id: UUID {
        switch self {
        case .run(let record): record.id
        case .match(let match, _): match.id
        }
    }

    /// Keeps the order. A match is where the first of its runs would have been.
    public static func entries(of records: [RunRecord]) -> [LibraryEntry] {
        let runs = Dictionary(grouping: records.filter { $0.match != nil }) { $0.match?.id }
        var seen: Set<UUID> = []
        return records.compactMap { record in
            guard let match = record.match else { return .run(record) }
            guard seen.insert(match.id).inserted else { return nil }
            return .match(match, RunMatch.inOrder(runs[match.id] ?? []))
        }
    }
}

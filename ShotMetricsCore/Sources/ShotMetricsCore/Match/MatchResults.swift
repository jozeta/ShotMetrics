import Foundation

/// Who won, stage by stage and in all.
///
/// The best hit factor on a stage gets all of its points, and the others in proportion to theirs (rule 9.2.1.1). The rules rank each
/// division on its own (rules 9.2.2 and 9.2.3): give it `MatchPlan.only(_:)` for that. A whole plan ranks everybody together.
public struct MatchResults: Hashable, Sendable {
    public struct StageRow: Hashable, Sendable, Identifiable {
        /// `nil` without a finished result. Equal results share a rank.
        public let rank: Int?
        public let shooter: MatchShooter
        public let run: MatchRun?
        public let stagePoints: Double
        /// Of the best one.
        public let percent: Double
        public var id: UUID { shooter.id }
    }

    public struct TotalRow: Hashable, Sendable, Identifiable {
        public let rank: Int?
        public let shooter: MatchShooter
        /// The stage points of every stage.
        public let points: Double
        public let percent: Double
        /// Of all the stages that are finished.
        public let time: DisplayTime?
        public let finishedStages: Int
        public var id: UUID { shooter.id }
    }

    public let stages: [(stage: MatchStage, rows: [StageRow])]
    public let total: [TotalRow]

    public init(plan: MatchPlan, runs: [MatchRun]) {
        let stages = plan.stages.map { stage in (stage: stage, rows: Self.rows(of: stage, plan, runs)) }
        self.stages = stages
        let sums = plan.shooters.map { shooter in
            let rows = stages.compactMap { $0.rows.first { $0.shooter.id == shooter.id && $0.rank != nil } }
            let times = rows.compactMap { $0.run?.result.total?.hundredths }
            return (shooter: shooter, points: rows.map(\.stagePoints).reduce(0, +), times: times, finished: rows.count)
        }
        let best = sums.map(\.points).max() ?? 0
        let ranked = Self.ranked(sums, by: \.points) { $0.finished > 0 }
        total = ranked.map { rank, sum in
            TotalRow(
                rank: rank, shooter: sum.shooter, points: sum.points, percent: best > 0 ? sum.points / best * 100 : 0,
                time: sum.times.isEmpty ? nil : DisplayTime(hundredths: sum.times.reduce(0, +)), finishedStages: sum.finished
            )
        }
    }

    public func stage(_ number: Int) -> [StageRow] { stages.first { $0.stage.number == number }?.rows ?? [] }

    private static func rows(of stage: MatchStage, _ plan: MatchPlan, _ runs: [MatchRun]) -> [StageRow] {
        let entries = plan.shooters.map { shooter in
            let run = plan.run(of: shooter.id, on: stage.number, in: runs)
            return (shooter: shooter, run: run, hitFactor: run?.isScored == true ? run?.result.hitFactor ?? 0 : 0)
        }
        let best = entries.map(\.hitFactor).max() ?? 0
        return ranked(entries, by: \.hitFactor) { $0.run?.isScored == true }.map { rank, entry in
            let part = best > 0 ? entry.hitFactor / best : 0
            // The rules count with four decimals.
            let points = (part * Double(stage.maximumPoints) * 10_000).rounded() / 10_000
            return StageRow(rank: rank, shooter: entry.shooter, run: entry.run, stagePoints: points, percent: part * 100)
        }
    }

    /// The highest first, and those without a result last, in the order they shoot.
    private static func ranked<Entry>(
        _ entries: [Entry], by value: (Entry) -> Double, isFinished: (Entry) -> Bool
    ) -> [(Int?, Entry)] {
        let finished = entries.enumerated().filter { isFinished($0.element) }
            .sorted { (-value($0.element), $0.offset) < (-value($1.element), $1.offset) }.map(\.element)
        return finished.map { entry in (finished.filter { value($0) > value(entry) }.count + 1, entry) }
            + entries.filter { !isFinished($0) }.map { (nil, $0) }
    }

    public static func == (left: MatchResults, right: MatchResults) -> Bool {
        left.total == right.total && left.stages.map(\.stage) == right.stages.map(\.stage)
            && left.stages.map(\.rows) == right.stages.map(\.rows)
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(total) }

    // MARK: As a table

    /// Every result of every stage, for a spreadsheet.
    public func csv(decimalSeparator: String) -> String {
        let delimiter = decimalSeparator == "," ? ";" : ","
        func number(_ value: Double, _ decimals: Int) -> String {
            String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value).replacing(".", with: decimalSeparator)
        }
        let header = [
            "Stage", "Rank", "Shooter", "Division", "Time", "Points", "A", "C", "D", "Steel", "Misses", "No-shoots", "Procedurals",
            "Hit factor", "Stage points", "Percent"
        ].map(ShotTable.cell)
        let rows = stages.flatMap { stage, rows in
            rows.map { row -> [String] in
                let result = row.rank == nil ? nil : row.run?.result
                let hits: [String] = [ShotScore.alpha, .charlie, .delta, .steel, .miss, .noShoot].map { kind in
                    result.map { "\($0.hits[kind] ?? 0)" } ?? ""
                }
                // In steps, as older compilers give up on all of it at once.
                let rank: String = row.rank.map { "\($0)" } ?? ""
                let total: String = result?.total?.text(decimalSeparator: decimalSeparator) ?? ""
                let points: String = result.map { "\($0.points)" } ?? ""
                let procedurals: String = result.map { "\($0.procedurals)" } ?? ""
                let hitFactor: String = result?.hitFactor.map { number($0, 4) } ?? ""
                var cells = ["\(stage.number)", rank, ShotTable.cell(row.shooter.name)]
                cells += [ShotTable.cell(row.shooter.division?.rawValue ?? ""), total, points]
                cells += hits
                cells += [procedurals, hitFactor, number(row.stagePoints, 4), number(row.percent, 2)]
                return cells
            }
        }
        // The mark at the start tells Excel that the text is UTF-8.
        return "\u{FEFF}" + ([header] + rows).map { $0.joined(separator: delimiter) + "\r\n" }.joined()
    }
}

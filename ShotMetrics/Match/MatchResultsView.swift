import CoreTransferable
import ShotMetricsCore
import SwiftUI
import UniformTypeIdentifiers

/// Who won, for each stage and in all.
struct MatchResultsView: View {
    let name: String
    let plan: MatchPlan
    let runs: [MatchRun]
    /// `nil` adds up all the stages.
    @State private var needed: ProReason?
    @State var stage: Int?
    @State private var division: Division?

    var body: some View {
        let results = MatchResults(plan: division.map(plan.only) ?? plan, runs: runs)
        List {
            Group {
                if plan.stages.count > 1 || plan.divisions.count > 1 { choices }
                Section {
                    if let stage {
                        ForEach(results.stage(stage)) { StageResultRow(row: $0) }
                    } else {
                        ForEach(results.total) { TotalResultRow(row: $0, stages: plan.stages.count) }
                    }
                } footer: {
                    if plan.divisions.count > 1, division == nil {
                        Text("Everybody is ranked together. Choose a division to rank it on its own, as in the rules.")
                    }
                }
            }
            .card()
        }
        .compactList()
        .background(Theme.background)
        .navigationTitle("Results")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $needed) { ProView(reason: $0) }
        .toolbar {
            Menu {
                ShareLink(item: summary(results)) { Label("Share as text", systemImage: "text.alignleft") }
                ShareTable(
                    table: MatchTableFile(results: results, name: name, decimalSeparator: Locale.current.decimalSeparator ?? "."),
                    name: name, title: "Share as a table (CSV)", needed: $needed
                )
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("share-results")
        }
    }

    private var choices: some View {
        Section {
            if plan.stages.count > 1 {
                Picker("Show", selection: $stage) {
                    Text("The whole match").tag(Int?.none)
                    ForEach(plan.stages) { Text("Stage \($0.number)").tag(Int?.some($0.number)) }
                }
            }
            if plan.divisions.count > 1 {
                Picker("Division", selection: $division) {
                    Text("All divisions").tag(Division?.none)
                    ForEach(plan.divisions, id: \.self) { Text(verbatim: $0.rawValue).tag(Division?.some($0)) }
                }
            }
        }
        .frame(minHeight: 44)
    }

    /// What fits in a message.
    private func summary(_ results: MatchResults) -> String {
        let title = [name, stage.map { String(localized: "Stage \($0)") }, division?.rawValue]
            .compactMap(\.self).joined(separator: ", ")
        return ([title] + (stage.map { stageLines(results.stage($0)) } ?? totalLines(results.total))).joined(separator: "\n")
    }

    private func stageLines(_ rows: [MatchResults.StageRow]) -> [String] {
        rows.compactMap { row in
            guard let rank = row.rank, let result = row.run?.result, let time = result.total else { return nil }
            let points = String(localized: "\(result.points) points")
            return "\(rank). \(row.shooter.name): HF \(result.hitFactor?.fourDecimals ?? "–"), \(time.localizedText) s, \(points)"
        }
    }

    private func totalLines(_ rows: [MatchResults.TotalRow]) -> [String] {
        rows.compactMap { row in
            guard let rank = row.rank else { return nil }
            let points = String(localized: "\(row.points.fourDecimals) stage points")
            return "\(rank). \(row.shooter.name): \(row.percent.percentText), \(points)"
        }
    }
}

private struct StageResultRow: View {
    let row: MatchResults.StageRow

    var body: some View {
        ResultRow(rank: row.rank, shooter: row.shooter, value: row.rank == nil ? nil : row.percent.percentText) {
            if row.rank != nil, let result = row.run?.result {
                HStack(spacing: 14) {
                    Text(verbatim: "HF \(result.hitFactor?.fourDecimals ?? "–")").foregroundStyle(Theme.accent)
                    if let time = result.total { Text(verbatim: "\(time.localizedText) s") }
                    Text("\(result.points) points")
                }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Text(verbatim: hits(result)).font(.footnote).foregroundStyle(.secondary)
                Text("\(row.stagePoints.fourDecimals) stage points").font(.footnote).foregroundStyle(.secondary)
            } else {
                (row.run == nil ? Text("Hasn't shot yet") : Text("Score missing")).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// Letters as on a score sheet. Only penalties that somebody got are listed.
    private func hits(_ result: RunResult) -> String {
        func count(_ kind: ShotScore) -> Int { result.hits[kind] ?? 0 }
        let steel = String(localized: "Steel"), miss = String(localized: "Miss"), noShoot = String(localized: "No-shoot")
        let always = ["A \(count(.alpha))", "C \(count(.charlie))", "D \(count(.delta))"]
        let others = [(steel, count(.steel)), (miss, count(.miss)), (noShoot, count(.noShoot)),
                      (String(localized: "Procedurals"), result.procedurals)]
        return (always + others.filter { $0.1 > 0 }.map { "\($0.0) \($0.1)" }).joined(separator: "  ")
    }
}

private struct TotalResultRow: View {
    let row: MatchResults.TotalRow
    let stages: Int

    var body: some View {
        ResultRow(rank: row.rank, shooter: row.shooter, value: row.rank == nil ? nil : row.percent.percentText) {
            if row.rank == nil {
                Text("No results yet").font(.footnote).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 14) {
                    Text("\(row.points.fourDecimals) stage points").foregroundStyle(Theme.accent)
                    if let time = row.time { Text(verbatim: "\(time.localizedText) s") }
                }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                if row.finishedStages < stages {
                    Text("Finished stages: \(row.finishedStages) of \(stages)").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ResultRow<Details: View>: View {
    let rank: Int?
    let shooter: MatchShooter
    let value: String?
    @ViewBuilder let details: Details

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(verbatim: rank.map { "\($0)" } ?? "–")
                .font(.title.weight(.heavy))
                .foregroundStyle(rank == 1 ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                .frame(minWidth: 34)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: shooter.name).font(.headline).lineLimit(2)
                    Spacer()
                    if let value { Text(verbatim: value).font(.headline) }
                }
                if let division = shooter.division { Text(verbatim: division.rawValue).font(.footnote).foregroundStyle(.secondary) }
                details
            }
        }
        .monospacedDigit()
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("match-result")
    }
}

/// Written when it is shared.
private struct MatchTableFile: Transferable {
    let results: MatchResults
    let name: String
    let decimalSeparator: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.results.csv(decimalSeparator: $0.decimalSeparator).utf8) }
            .suggestedFileName { "\(ExportName.make(from: [$0.name])).csv" }
    }
}

extension Double {
    /// Of a value that is a percentage already.
    var percentText: String { (self / 100).formatted(.percent.precision(.fractionLength(1))) }
}

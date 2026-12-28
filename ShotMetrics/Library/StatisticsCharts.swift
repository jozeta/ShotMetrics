import Charts
import ShotMetricsCore
import SwiftUI

/// Bars in one colour: each chart shows one thing, and the axis names the bars.
struct StatisticsCharts: View {
    let statistics: RunStatistics

    var body: some View {
        Section(statistics.unit == .week ? "Shots per week" : "Shots per month") { shots }
        if statistics.hits.contains(where: { $0.count > 0 }) {
            Section {
                hits
            } header: {
                Text("Hits")
            } footer: {
                if let share = statistics.alphaShare { Text("\(share) % of the scored shots at paper targets were in the A zone.") }
            }
        }
        if statistics.firstShots.count > 1 { Section("First shot, number of runs") { firstShots } }
        if statistics.drills.count > 1 { Section("Most trained, number of runs") { drills } }
    }

    private var shots: some View {
        // Names of their own, so that the bars are as wide as each other in months of 28 and 31 days.
        let names = statistics.periods.map { period in
            statistics.unit == .week
                ? period.start.formatted(.dateTime.day().month(.defaultDigits))
                : period.start.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        }
        return Chart(Array(zip(names, statistics.periods)), id: \.0) { name, period in
            bar(x: .value("Date", name), y: .value("Shots", period.shots), text: period.shots)
                .accessibilityLabel(Text(verbatim: name))
                .accessibilityValue(Text("Shots: \(period.shots)"))
        }
        .chartXAxis { labels(every: names.count > 6 ? 3 : 1, of: names) }
        .modifier(BarChart(identifier: "shots-chart"))
    }

    private var hits: some View {
        Chart(statistics.hits, id: \.score) { hit in
            bar(x: .value("Score", hit.score.chartName), y: .value("Shots", hit.count), text: hit.count, showsZero: true)
                .accessibilityLabel(Text(hit.score.fullName))
                .accessibilityValue(Text("Shots: \(hit.count)"))
        }
        .modifier(BarChart(identifier: "hits-chart"))
    }

    private var firstShots: some View {
        let names = statistics.firstShots.map { DisplayTime(hundredths: $0.from).localizedText }
        return Chart(Array(zip(names, statistics.firstShots)), id: \.0) { name, group in
            bar(x: .value("First shot", name), y: .value("Runs", group.runs), text: group.runs)
                .accessibilityLabel(Text("From \(name) to \(DisplayTime(hundredths: group.end).localizedText) s"))
                .accessibilityValue(Text("Runs: \(group.runs)"))
        }
        .chartXAxis { labels(every: names.count > 6 ? 3 : 1, of: names) }
        .modifier(BarChart(identifier: "first-shot-chart"))
    }

    private var drills: some View {
        let most = Array(statistics.drills.prefix(5)), longest = most.first?.runs ?? 1
        // As rows, so that long names have room.
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(most, id: \.name) { drill in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: drill.name).lineLimit(1)
                        Spacer()
                        Text(verbatim: drill.runs.formatted()).monospacedDigit().fontWeight(.semibold)
                    }
                    .font(.footnote)
                    GeometryReader { space in
                        UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                            .fill(Theme.accent)
                            .frame(width: max(3, space.size.width * Double(drill.runs) / Double(longest)))
                    }
                    .frame(height: 10)
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drills-chart")
    }

    private func bar(
        x: PlottableValue<String>, y: PlottableValue<Int>, text: Int, showsZero: Bool = false
    ) -> some ChartContent {
        BarMark(x: x, y: y, width: .ratio(0.7))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
            .foregroundStyle(Theme.accent)
            .annotation(position: .top, spacing: 2) {
                if text > 0 || showsZero { Text(verbatim: text.formatted()).font(.caption2).monospacedDigit().foregroundStyle(.secondary) }
            }
    }

    private func labels(every step: Int, of names: [String]) -> some AxisContent {
        // Counted from the end, so that the latest is always named.
        AxisMarks(values: names.enumerated().filter { (names.count - 1 - $0.offset) % step == 0 }.map(\.element)) { _ in
            AxisValueLabel()
        }
    }
}

extension ShotScore {
    /// `shortName` as text, which the axis of a chart needs.
    fileprivate var chartName: String {
        switch self {
        case .alpha: "A"
        case .charlie: "C"
        case .delta: "D"
        case .steel: String(localized: "Steel")
        case .miss: String(localized: "Miss")
        case .noShoot: String(localized: "No-shoot")
        case .extra: String(localized: "Extra")
        case .retry: String(localized: "Retry")
        }
    }
}

/// The numbers are written on the bars, so the lines behind them can be few and faint.
private struct BarChart: ViewModifier {
    let identifier: String

    func body(content: Content) -> some View {
        content
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisGridLine().foregroundStyle(.white.opacity(0.1)) }
            }
            .frame(height: 170)
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
    }
}

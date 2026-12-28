import ShotMetricsCore
import SwiftUI

/// What all runs, or those that match the filters, come to together.
struct StatisticsView: View {
    let records: [RunRecord]
    let open: (UUID) -> Void
    @State private var filter = RunFilter()
    @State private var period = Period.always
    @State private var isShowingPro = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let statistics = RunStatistics(records, filter: filter), choices = RunChoices(records)
        NavigationStack {
            List {
                Group {
                    Section { FilterPickers(filter: $filter, period: $period, choices: choices) }
                    if statistics.runs == 0 {
                        ContentUnavailableView(
                            "Nothing to show", systemImage: "chart.bar.xaxis", description: Text("No runs with shots match the filters.")
                        )
                    } else {
                        Glance(statistics: statistics)
                        Extremes(statistics: statistics, hasDrill: filter.drill != nil, open: open)
                        StatisticsCharts(statistics: statistics)
                        FunFacts(statistics: statistics)
                        if ProStore.shared.entitlements.allows(.trends) {
                            TrendSections(records: records, filter: $filter, drills: choices.drills, open: open)
                        } else {
                            Section("Trend") {
                                Button("See how your numbers change over time", systemImage: "chart.xyaxis.line") { isShowingPro = true }
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("trends-pro")
                            }
                        }
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Statistics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(isPresented: $isShowingPro) { ProView(reason: .feature(.trends)) }
        }
    }
}

/// How much there is of it.
private struct Glance: View {
    let statistics: RunStatistics

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 16) {
                number("Shots", statistics.shots.formatted())
                number("Runs", statistics.runs.formatted())
                number("Training days", statistics.days.formatted())
                number("Time on the clock", duration)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("glance")
        }
    }

    private var duration: String {
        let seconds = statistics.time.hundredths / 100
        return Duration.seconds(seconds).formatted(.time(pattern: seconds < 3_600 ? .minuteSecond : .hourMinuteSecond))
    }

    private func number(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.title.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The best, the average and the worst. The best and the worst open the run they are from.
private struct Extremes: View {
    let statistics: RunStatistics
    let hasDrill: Bool
    let open: (UUID) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Section {
            if let first = statistics.firstShot { times("First shot", first) }
            if let split = statistics.split { times("Split", split) }
            if let total = statistics.total { times("Total time", total) }
            if let factor = statistics.hitFactor {
                row("Hit factor", TrendMetric.hitFactor.text(factor.average),
                    best: (TrendMetric.hitFactor.text(factor.best.value), factor.best.run),
                    worst: (TrendMetric.hitFactor.text(factor.worst.value), factor.worst.run))
            }
        } header: {
            Text("Best, average and worst")
        } footer: {
            if !hasDrill { Text("Choose a stage or drill above to also see total time and hit factor.") }
        }
    }

    private func times(_ title: LocalizedStringKey, _ spread: Spread<Int>) -> some View {
        func text(_ hundredths: Int) -> String { DisplayTime(hundredths: hundredths).localizedText }
        return row(
            title, text(spread.average), best: (text(spread.best.value), spread.best.run),
            worst: (text(spread.worst.value), spread.worst.run)
        )
    }

    private func row(
        _ title: LocalizedStringKey, _ average: String, best: (text: String, run: UUID), worst: (text: String, run: UUID)
    ) -> some View {
        // Side by side, very large text wouldn't fit.
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            layout {
                link("Best", best, Theme.accent)
                value("Average", average, .primary)
                link("Worst", worst, .primary)
            }
        }
        .padding(.vertical, 4)
    }

    private func link(_ title: LocalizedStringKey, _ extreme: (text: String, run: UUID), _ colour: Color) -> some View {
        Button { open(extreme.run) } label: { value(title, extreme.text, colour, opens: true) }
            .buttonStyle(.borderless)
            .foregroundStyle(.primary)
            .accessibilityHint("Opens the run")
    }

    private func value(_ title: LocalizedStringKey, _ text: String, _ colour: Color, opens: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                if opens { Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(verbatim: text).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(colour)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct FunFacts: View {
    let statistics: RunStatistics

    var body: some View {
        Section("Good to know") {
            if let change = statistics.firstShotChange { progress("First shot, latest ten runs", change) }
            if let change = statistics.splitChange { progress("Split, latest ten runs", change) }
            if let fastest = statistics.split?.best.value, fastest > 0 {
                fact("Highest pace", "bolt.fill") {
                    Text("\((100 / Double(fastest)).formatted(.number.precision(.fractionLength(1)))) shots per second")
                }
            }
            if let day = statistics.mostShotsInADay {
                fact("Most shots in a day", "flame.fill") {
                    Text(verbatim: "\(day.shots.formatted()) (\(day.date.formatted(.dateTime.day().month(.abbreviated).year())))")
                }
            }
            fact("Shots per run", "number") {
                Text(verbatim: (Double(statistics.shots) / Double(statistics.runs)).formatted(.number.precision(.fractionLength(0...1))))
            }
            fact("Weeks in a row", "calendar") { Text("\(statistics.currentStreak) now, \(statistics.longestStreak) at most") }
                .accessibilityIdentifier("fun-facts")
            if let day = statistics.favouriteWeekday {
                fact("Favourite day", "star.fill") {
                    Text(verbatim: Calendar.current.standaloneWeekdaySymbols[day - 1].localizedCapitalized)
                }
            }
        }
    }

    private func fact(_ title: LocalizedStringKey, _ icon: String, @ViewBuilder _ value: () -> Text) -> some View {
        LabeledContent {
            value().foregroundStyle(.primary).monospacedDigit().multilineTextAlignment(.trailing)
        } label: {
            Label(title, systemImage: icon).foregroundStyle(.secondary)
        }
        .frame(minHeight: 32)
    }

    private func progress(_ title: LocalizedStringKey, _ change: Int) -> some View {
        let time = DisplayTime(hundredths: abs(change)).localizedText
        return fact(title, change < 0 ? "arrow.down.right" : change > 0 ? "arrow.up.right" : "equal") {
            change < 0 ? Text("\(time) s faster") : change > 0 ? Text("\(time) s slower") : Text("The same as before")
        }
    }
}

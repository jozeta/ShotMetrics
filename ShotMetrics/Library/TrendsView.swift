import Charts
import ShotMetricsCore
import SwiftUI

/// How the runs have changed over time, one number at a time.
struct TrendsView: View {
    let records: [RunRecord]
    let open: (UUID) -> Void
    @State private var metric = TrendMetric.firstShot
    @State private var filter = RunFilter()
    @State private var period = Period.always
    @State private var selected: UUID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let trend = Trend(metric, of: records, filter: filter), choices = RunChoices(records)
        NavigationStack {
            List {
                Group {
                    Section {
                        Picker("Show", selection: $metric) {
                            ForEach(TrendMetric.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
                        }
                        .accessibilityIdentifier("trend-metric")
                        FilterPickers(filter: $filter, period: $period, choices: choices)
                    }
                    if let trend {
                        if trend.points.isEmpty { nothing } else { shown(trend) }
                        leftOut(trend)
                    } else {
                        chooseDrill(choices.drills)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Trends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .onChange(of: metric) { selected = nil }
        .onChange(of: filter) { selected = nil }
    }

    @ViewBuilder private func shown(_ trend: Trend) -> some View {
        Section {
            TrendChart(trend: trend, metric: metric, selected: $selected).frame(height: 240).padding(.vertical, 8)
            if let point = trend.points.first(where: { $0.id == selected }) {
                run(point).accessibilityIdentifier("selected-run")
            } else {
                Text("Tap a point to see which run it is.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        // The same numbers as text, for exact values and for those who can't see the chart.
        Section("Runs") {
            ForEach(trend.points.reversed()) { run($0) }
        }
    }

    private func run(_ point: Trend.Point) -> some View {
        Button { open(point.id) } label: {
            HStack {
                VStack(alignment: .leading) {
                    if let name = records.first(where: { $0.id == point.id })?.name { Text(verbatim: name).lineLimit(1) }
                    Text(verbatim: point.date.dayAndTime).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Text(verbatim: metric.text(point.value)).monospacedDigit().fontWeight(.semibold)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityHint("Opens the run")
    }

    private var nothing: some View {
        ContentUnavailableView(
            "Nothing to show", systemImage: "chart.xyaxis.line", description: Text("No runs with this number match the filters.")
        )
    }

    private func chooseDrill(_ drills: [String]) -> some View {
        Section {
            if drills.isEmpty {
                Text("Write the stage or drill under Name and details in the library first.")
            } else {
                ForEach(drills, id: \.self) { drill in
                    Button { filter.drill = drill } label: { Text(verbatim: drill).frame(minHeight: 44) }
                }
            }
        } header: {
            Text("Choose a stage or drill")
        } footer: {
            Text("This number depends on the targets and distances, so only runs of the same stage or drill can be compared.")
        }
    }

    @ViewBuilder private func leftOut(_ trend: Trend) -> some View {
        if trend.incompleteScores + trend.withoutValue > 0 {
            Section {
                if trend.incompleteScores > 0 {
                    Label("Left out, not fully scored: \(trend.incompleteScores)", systemImage: "circle.dotted")
                        .accessibilityIdentifier("incomplete-scores")
                }
                if trend.withoutValue > 0 {
                    Label("Left out, without this number: \(trend.withoutValue)", systemImage: "minus.circle")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

/// One series, so it needs no legend and no other colours.
private struct TrendChart: View {
    let trend: Trend
    let metric: TrendMetric
    @Binding var selected: UUID?

    var body: some View {
        Chart(trend.points) { point in
            LineMark(x: .value("Date", point.date), y: .value(metric.name, point.value))
                .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                .foregroundStyle(Theme.accent.opacity(0.55))
                .accessibilityHidden(true)
            PointMark(x: .value("Date", point.date), y: .value(metric.name, point.value))
                .symbolSize(point.id == selected ? 180 : 64)
                .foregroundStyle(point.id == selected ? Color.white : Theme.accent)
                .accessibilityLabel(Text(verbatim: point.date.dayAndTime))
                .accessibilityValue(Text(verbatim: metric.text(point.value)))
        }
        // From zero, small changes in a time could hardly be seen. A line, unlike bars, doesn't need to start there.
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(.white.opacity(0.08))
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.12))
                AxisValueLabel { if let number = value.as(Double.self) { Text(verbatim: metric.text(number)).monospacedDigit() } }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { space in
                Rectangle().fill(.clear).contentShape(.rect)
                    .onTapGesture { location in selected = nearest(to: location, proxy, space) }
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("trend-chart")
    }

    /// A finger is wider than a point, so the closest one counts.
    private func nearest(to location: CGPoint, _ proxy: ChartProxy, _ space: GeometryProxy) -> UUID? {
        guard let frame = proxy.plotFrame.map({ space[$0] }) else { return nil }
        func distance(_ point: Trend.Point) -> Double {
            guard let place = proxy.position(for: (point.date, point.value)) else { return .infinity }
            return hypot(place.x + frame.minX - location.x, place.y + frame.minY - location.y)
        }
        return trend.points.min { distance($0) < distance($1) }?.id
    }
}

extension TrendMetric {
    /// Also names the axis for VoiceOver.
    var name: String {
        switch self {
        case .firstShot: String(localized: "First shot")
        case .averageSplit: String(localized: "Average split")
        case .total: String(localized: "Total time")
        case .points: String(localized: "Points")
        case .hitFactor: String(localized: "Hit factor")
        }
    }

    func text(_ value: Double) -> String {
        switch self {
        case .points: value.formatted(.number.precision(.fractionLength(0)))
        case .hitFactor: value.formatted(.number.precision(.fractionLength(2)))
        // The values come from whole hundredths, so this shows them exactly.
        case .firstShot, .averageSplit, .total: "\(value.formatted(.number.precision(.fractionLength(2)))) s"
        }
    }
}

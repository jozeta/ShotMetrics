import ShotMetricsCore
import SwiftUI

/// How far back to look.
enum Period: CaseIterable {
    case always, month, quarter, year

    var title: LocalizedStringKey {
        switch self {
        case .always: "All dates"
        case .month: "Last 30 days"
        case .quarter: "Last 90 days"
        case .year: "Last 12 months"
        }
    }

    /// The start of a day, so that the filter stays the same while the screen is open.
    var start: Date? {
        let today = Calendar.current.startOfDay(for: .now)
        return switch self {
        case .always: nil
        case .month: Calendar.current.date(byAdding: .day, value: -30, to: today)
        case .quarter: Calendar.current.date(byAdding: .day, value: -90, to: today)
        case .year: Calendar.current.date(byAdding: .year, value: -1, to: today)
        }
    }
}

/// The filters that the library and the trends share. Only what there is something to choose between.
struct FilterPickers: View {
    @Binding var filter: RunFilter
    @Binding var period: Period
    let choices: RunChoices
    var hasDrill = true

    var body: some View {
        if !choices.shooters.isEmpty { names("Shooter", choices.shooters, $filter.shooter) }
        if hasDrill, !choices.drills.isEmpty { names("Stage or drill", choices.drills, $filter.drill) }
        if !choices.divisions.isEmpty {
            Picker("Division", selection: $filter.division) {
                Text("All").tag(Division?.none)
                ForEach(choices.divisions, id: \.self) { Text(verbatim: $0.rawValue).tag(Division?.some($0)) }
            }
            .pickerStyle(.menu)
        }
        if !choices.tags.isEmpty { names("Tag", choices.tags, $filter.tag) }
        Picker("Date", selection: Binding { period } set: { new in
            period = new
            filter.since = new.start
        }) {
            ForEach(Period.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
    }

    private func names(_ title: LocalizedStringKey, _ names: [String], _ choice: Binding<String?>) -> some View {
        Picker(title, selection: choice) {
            Text("All").tag(String?.none)
            ForEach(names, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
        }
        .pickerStyle(.menu)
    }
}

struct FilterMenu: View {
    @Binding var query: LibraryQuery
    @Binding var period: Period
    let choices: RunChoices

    var body: some View {
        Menu {
            Picker("Sort by", selection: $query.sort) {
                ForEach(LibraryQuery.Sort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Section("Filter") { FilterPickers(filter: $query.filter, period: $period, choices: choices) }
            if !query.filter.isEmpty {
                Button("Remove the filters", systemImage: "xmark") {
                    query.filter = RunFilter()
                    period = .always
                }
            }
        } label: {
            Label("Sort and filter", systemImage: query.filter.isEmpty
                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityIdentifier("sort-and-filter")
    }
}

extension LibraryQuery.Sort {
    var title: LocalizedStringKey {
        switch self {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .name: "Name"
        case .shortestTime: "Shortest time"
        case .highestHitFactor: "Highest hit factor"
        }
    }
}

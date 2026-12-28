import ShotMetricsCore
import SwiftUI

extension OverlayElement.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .countdown: "Countdown to the beep"
        case .clock: "Clock"
        case .facts: "Run facts"
        case .summary: "Summary at the end"
        case .shotNumber: "Number of shots"
        case .split: "Split"
        case .firstShot: "First shot"
        case .splitList: "Split list"
        case .lastScore: "Last hit"
        case .points: "Points"
        case .hitCounts: "Hits by zone"
        case .hitFactor: "Hit factor at the end"
        case .disqualified: "Disqualified (DQ)"
        default: detailTitle
        }
    }

    private var detailTitle: LocalizedStringKey {
        switch self {
        case .powerFactor: "Power factor"
        case .shooter: "Shooter"
        case .division: "Division"
        case .drill: "Stage or drill"
        case .date: "Date"
        case .icon: "Icon"
        case .tag: "Tag"
        case .logo: "Own picture or logo"
        case .lead: "Lead"
        case .runName: "Name of the run"
        default: "Text"
        }
    }
}

extension OverlayListColumn {
    var title: LocalizedStringKey {
        switch self {
        case .shot: "Shot number"
        case .time: "Time"
        case .split: "Split"
        }
    }
}

extension OverlayFact {
    var title: LocalizedStringKey {
        switch self {
        case .total: "Total"
        case .shots: "Number of shots"
        case .bestSplit: "Best split"
        case .averageSplit: "Average split"
        case .slowestSplit: "Slowest split"
        case .firstShot: "First shot"
        }
    }
}

extension OverlayResultLook.Label {
    var title: LocalizedStringKey {
        switch self {
        case .none: "None"
        case .short: "HF in front"
        case .above: "Above the number"
        }
    }
}

extension OverlayIcon {
    var title: LocalizedStringKey {
        switch self {
        case .stopwatch: "Stopwatch"
        case .target: "Target"
        case .trophy: "Trophy"
        case .star: "Star"
        case .flag: "Flag"
        case .tick: "Tick"
        case .bolt: "Lightning"
        case .pin: "Place"
        case .person: "Person"
        case .calendar: "Calendar"
        }
    }
}

extension BuiltInTemplate {
    var title: LocalizedStringKey {
        switch self {
        case .minimal: "Minimal"
        case .broadcast: "Broadcast"
        case .splitList: "Split list"
        case .scoreFocus: "Score focus"
        case .socialVertical: "Social vertical"
        case .shotTimer: "Shot timer"
        case .corner: "Corner"
        case .countdown: "Countdown"
        case .everything: "Everything"
        case .latestFour: "Default"
        case .bottomLine: "Bottom line"
        case .bigSplit: "Big split"
        case .light: "Light"
        case .clockOnly: "Clock only"
        case .result: "Result at the end"
        }
    }

    /// The name that a copy starts with.
    var name: String {
        switch self {
        case .minimal: String(localized: "Minimal")
        case .broadcast: String(localized: "Broadcast")
        case .splitList: String(localized: "Split list")
        case .scoreFocus: String(localized: "Score focus")
        case .socialVertical: String(localized: "Social vertical")
        case .shotTimer: String(localized: "Shot timer")
        case .corner: String(localized: "Corner")
        case .countdown: String(localized: "Countdown")
        case .everything: String(localized: "Everything")
        case .latestFour: String(localized: "Default")
        case .bottomLine: String(localized: "Bottom line")
        case .bigSplit: String(localized: "Big split")
        case .light: String(localized: "Light")
        case .clockOnly: String(localized: "Clock only")
        case .result: String(localized: "Result at the end")
        }
    }
}

extension OverlayStyle.Font {
    var title: LocalizedStringKey {
        switch self {
        case .system: "Standard"
        case .condensed: "Narrow"
        case .technical: "Extra wide"
        case .monospaced: "Fixed width"
        case .serif: "Serif"
        case .rounded: "Rounded"
        // Names, and the same in every language.
        case .avenir: "Avenir"
        case .avenirCondensed: "Avenir Condensed"
        case .din: "DIN"
        case .dinCondensed: "DIN Condensed"
        case .futura: "Futura"
        case .helvetica: "Helvetica"
        case .gillSans: "Gill Sans"
        case .menlo: "Menlo"
        case .typewriter: "American Typewriter"
        case .marker: "Marker Felt"
        }
    }
}

extension OverlayStyle.Weight {
    var title: LocalizedStringKey {
        switch self {
        case .regular: "Regular"
        case .semibold: "Medium"
        case .bold: "Bold"
        }
    }
}

extension OverlayElement.Animation {
    var title: LocalizedStringKey {
        switch self {
        case .none: "None"
        case .fade: "Fade"
        case .pop: "Pop"
        case .grow: "Grow"
        case .slam: "Slam"
        case .pushLeft: "Push from the left"
        case .pushRight: "Push from the right"
        case .pushTop: "Push from the top"
        case .pushBottom: "Push from the bottom"
        }
    }
}

extension ExportSettings.Aspect {
    /// Numbers are the same in every language.
    var title: Text {
        switch self {
        case .original: Text("Original")
        case .tall: Text(verbatim: "9:16")
        case .portrait: Text(verbatim: "4:5")
        case .square: Text(verbatim: "1:1")
        case .wide: Text(verbatim: "16:9")
        }
    }
}

extension OverlayColour {
    init(_ colour: Color) {
        let parts = colour.resolve(in: EnvironmentValues())
        // Colours outside the standard range can be chosen, but not exported.
        func part(_ value: Float) -> Double { Double(min(max(value, 0), 1)) }
        self.init(red: part(parts.red), green: part(parts.green), blue: part(parts.blue), opacity: part(parts.opacity))
    }

    var colour: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity) }
}

extension ComparisonTemplate {
    var name: String {
        switch self {
        case .clockAndLead: String(localized: "Time and lead")
        case .latestShots: String(localized: "Latest shots")
        case .clockOnly: String(localized: "Only the time")
        case .result: String(localized: "Result at the end")
        }
    }
}

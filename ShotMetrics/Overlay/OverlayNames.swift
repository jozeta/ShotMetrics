import ShotMetricsCore
import SwiftUI

extension OverlayElement.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .countdown: "Countdown to the beep"
        case .clock: "Clock"
        case .facts: "Run facts"
        case .shotNumber: "Number of shots"
        case .split: "Split"
        case .firstShot: "First shot"
        case .splitList: "Split list"
        case .lastScore: "Last hit"
        case .points: "Points"
        case .hitCounts: "Hits by zone"
        case .hitFactor: "Hit factor"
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
        case .logo: "Own picture or logo"
        default: "Text"
        }
    }

    var showsScores: Bool { [.split, .splitList, .lastScore, .hitCounts].contains(self) }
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
        }
    }
}

extension OverlayStyle.Font {
    var title: LocalizedStringKey {
        switch self {
        case .system: "Standard"
        case .condensed: "Narrow"
        case .technical: "Extra wide"
        case .monospaced: "Typewriter"
        case .serif: "Serif"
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

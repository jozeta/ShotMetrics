import Foundation
import ShotMetricsCore

/// What the user types in about a run as a whole. Kept as text until it is applied, so that half a number is no error.
struct RunDetails: Equatable {
    enum Power: Hashable { case major, minor, measured }
    enum VelocityUnit: Hashable { case feetPerSecond, metresPerSecond }

    var names: RunNames
    var division: Division?
    var power = Power.minor
    var bulletWeight = ""
    var velocity = ""
    var velocityUnit = VelocityUnit.feetPerSecond
    var cylinderCapacity: Int?
    var procedurals: Int
    var additionalMisses: Int
    var additionalNoShoots: Int
    /// Counted on the targets in a match. Replaces the scores of the shots and the penalties.
    var scoreCard: ScoreCard?
    /// Empty uses the last shot.
    var officialTime: String

    init(document: SessionDocument, division: Division?, names: RunNames = RunNames()) {
        self.names = names
        self.division = division
        cylinderCapacity = document.cylinderCapacity
        procedurals = document.penalties.procedurals
        additionalMisses = document.penalties.additionalMisses
        additionalNoShoots = document.penalties.additionalNoShoots
        scoreCard = document.scoreCard
        officialTime = document.officialTime?.localizedText ?? ""
        switch document.power {
        case .level(.major): power = .major
        case .level(.minor): power = .minor
        case .measured(let weight, let speed):
            power = .measured
            bulletWeight = Self.text(weight)
            switch speed {
            case .feetPerSecond(let value): velocity = Self.text(value)
            case .metresPerSecond(let value):
                velocity = Self.text(value)
                velocityUnit = .metresPerSecond
            }
        }
    }

    /// `nil` while the numbers can't be a real load.
    var selection: PowerSelection? {
        switch power {
        case .major: return .level(.major)
        case .minor: return .level(.minor)
        case .measured:
            guard let weight = Self.number(bulletWeight), let speed = Self.number(velocity) else { return nil }
            let measured = PowerSelection.measured(
                bulletWeightInGrains: weight,
                velocity: velocityUnit == .feetPerSecond ? .feetPerSecond(speed) : .metresPerSecond(speed)
            )
            return measured.powerFactor == nil ? nil : measured
        }
    }

    private var isTimeEmpty: Bool { officialTime.allSatisfy(\.isWhitespace) }

    var isTimeValid: Bool {
        isTimeEmpty || (DisplayTime(text: officialTime)?.hundredths ?? 0) > 0
    }

    var isValid: Bool { selection != nil && isTimeValid }

    func apply(to document: inout SessionDocument) {
        guard isValid, let selection else { return }
        document.power = selection
        document.cylinderCapacity = cylinderCapacity
        document.penalties = Penalties(
            procedurals: procedurals, additionalMisses: additionalMisses, additionalNoShoots: additionalNoShoots
        )
        document.scoreCard = scoreCard
        document.officialTime = isTimeEmpty ? nil : DisplayTime(text: officialTime)
    }

    /// Plain numbers only. The system's own conversion accepts "12x" as 12.
    private static func number(_ text: String) -> Decimal? {
        let text = text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")
        guard text.wholeMatch(of: /[0-9]{1,5}(\.[0-9]{1,3})?/) != nil else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func text(_ number: Decimal) -> String {
        number.formatted(.number.grouping(.never))
    }
}

import Foundation

/// How the user told the app whether a run is scored Major or Minor.
public enum PowerSelection: Hashable, Sendable, Codable {
    case level(PowerLevel)
    case measured(bulletWeightInGrains: Decimal, velocity: Velocity)

    /// `nil` when the level was chosen directly or the numbers can't be a real load.
    public var powerFactor: PowerFactor? {
        guard case .measured(let weight, let velocity) = self else { return nil }
        return PowerFactor(bulletWeightInGrains: weight, velocity: velocity)
    }

    /// The level to score with. A load below Minor is still scored as Minor, since this is training; the
    /// interface shows the rating so that the user knows.
    ///
    /// Major is only used where the division allows it. Without a division there is nothing to check a choice
    /// against, and nothing to rate a measured load by.
    public func level(in division: Division?, cylinderCapacity: Int? = nil) -> PowerLevel {
        switch self {
        case .level(let chosen):
            guard let rules = division?.rules else { return chosen }
            let isCylinderTooLarge = (cylinderCapacity ?? 0) > (rules.largestCylinderForMajor ?? .max)
            return rules.minimumPowerFactorForMajor == nil || isCylinderTooLarge ? .minor : chosen
        case .measured:
            guard let division else { return .minor }
            let rating = powerFactor?.rating(in: division, cylinderCapacity: cylinderCapacity)
            return rating == .major ? .major : .minor
        }
    }
}

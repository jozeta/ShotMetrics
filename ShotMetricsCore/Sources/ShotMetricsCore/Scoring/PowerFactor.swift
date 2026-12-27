import Foundation

/// How C and D hits are valued.
public enum PowerLevel: String, Sendable, Codable, CaseIterable {
    case major, minor
}

/// What a power factor is good for in a division.
public enum PowerRating: Sendable {
    case major, minor
    /// Too low to be scored in a match.
    case belowMinor
}

public enum Velocity: Hashable, Sendable, Codable {
    case feetPerSecond(Decimal)
    case metresPerSecond(Decimal)

    /// Feet per second as a fraction. Most conversions from metres have endless decimals, so the division is
    /// left to the very end of the calculation.
    var feetPerSecondFraction: (numerator: Decimal, denominator: Decimal) {
        switch self {
        case .feetPerSecond(let value): (value, 1)
        // A foot is defined as exactly 0.3048 m.
        case .metresPerSecond(let value): (value * 10_000, 3_048)
        }
    }
}

/// Bullet weight times velocity, as the rulebook calculates it (rule 5.6.3).
public struct PowerFactor: Hashable, Sendable {
    /// Decimals are dropped, never rounded: 124.9999 is not 125.
    public let value: Int
    public let bulletWeightInGrains: Decimal

    /// `nil` when the input can't be a real load.
    public init?(bulletWeightInGrains: Decimal, velocity: Velocity) {
        // Decimal numbers and a single division matter here. Otherwise a load at exactly 125 can come out as
        // 124.999… and be rated below Minor.
        let speed = velocity.feetPerSecondFraction
        var exact = bulletWeightInGrains * speed.numerator / (speed.denominator * 1_000)
        guard bulletWeightInGrains > 0, speed.numerator > 0, !exact.isNaN, exact < 10_000 else {
            return nil
        }
        var whole = Decimal()
        NSDecimalRound(&whole, &exact, 0, .down)
        value = NSDecimalNumber(decimal: whole).intValue
        self.bulletWeightInGrains = bulletWeightInGrains
    }

    /// - Parameter cylinderCapacity: only matters for divisions that limit it, which is Revolver. There, an
    ///   unknown capacity is rated Minor, because Major can't be confirmed.
    public func rating(in division: Division, cylinderCapacity: Int? = nil) -> PowerRating {
        let rules = division.rules
        if let major = rules.minimumPowerFactorForMajor, value >= major,
           bulletWeightInGrains >= Decimal(rules.minimumBulletWeightForMajor ?? 0),
           rules.largestCylinderForMajor.map({ (cylinderCapacity ?? .max) <= $0 }) ?? true {
            return .major
        }
        return value >= rules.minimumPowerFactorForMinor ? .minor : .belowMinor
    }
}

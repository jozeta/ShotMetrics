/// A time as it is shown: a whole number of hundredths of a second.
///
/// Times are rounded once, from the beep, and splits are subtractions of rounded times. That is why the
/// splits in a list always add up to the total.
public struct DisplayTime: Hashable, Sendable, Codable {
    public let hundredths: Int

    public init(hundredths: Int) {
        self.hundredths = hundredths
    }

    /// The time between two positions, rounded half up. Whole-number arithmetic keeps it exact.
    public init(from start: AudioPosition, to end: AudioPosition) {
        let startRate = Int128(start.sampleRate)
        let endRate = Int128(end.sampleRate)
        // Distance in seconds = numerator / denominator, with both positions on a common denominator.
        let numerator = Int128(end.sampleIndex) * startRate - Int128(start.sampleIndex) * endRate
        let denominator = startRate * endRate
        // Adding half a step before rounding down gives "half up".
        let rounded = Self.floorDivide(numerator * 200 + denominator, by: denominator * 2)
        hundredths = Int(clamping: rounded)
    }

    /// For arithmetic such as hit factor, never for display.
    public var seconds: Double {
        Double(hundredths) / 100
    }

    public func text(decimalSeparator: String = ".") -> String {
        let sign = hundredths < 0 ? "-" : ""
        let magnitude = hundredths.magnitude
        let decimals = magnitude % 100
        return "\(sign)\(magnitude / 100)\(decimalSeparator)\(decimals < 10 ? "0" : "")\(decimals)"
    }

    /// Swift's `/` rounds towards zero, which would round negative times the wrong way.
    private static func floorDivide(_ dividend: Int128, by divisor: Int128) -> Int128 {
        let (quotient, remainder) = dividend.quotientAndRemainder(dividingBy: divisor)
        return remainder < 0 ? quotient - 1 : quotient
    }
}

extension DisplayTime: Comparable {
    public static func < (left: DisplayTime, right: DisplayTime) -> Bool {
        left.hundredths < right.hundredths
    }

    public static func - (left: DisplayTime, right: DisplayTime) -> DisplayTime {
        DisplayTime(hundredths: left.hundredths - right.hundredths)
    }
}

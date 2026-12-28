import Foundation

/// A time as it is shown: a whole number of hundredths of a second.
///
/// Times are rounded once, from the beep, and splits are subtractions of rounded times. That is why the
/// splits in a list always add up to the total.
public struct DisplayTime: Hashable, Sendable, Codable {
    public let hundredths: Int

    public init(hundredths: Int) {
        self.hundredths = hundredths
    }

    /// A damaged file can say anything, and sums of huge numbers would end the app.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hundredths = try values.decode(Int.self, forKey: .hundredths)
        guard (-Self.longest...Self.longest).contains(hundredths) else {
            throw DecodingError.dataCorruptedError(forKey: .hundredths, in: values, debugDescription: "Longer than any run")
        }
    }

    /// Far more than can be entered.
    private static let longest = 100_000_000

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

    /// Reads a time the user typed, with a point or a comma. `nil` unless it is a plain time with at most two decimals.
    public init?(text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".")
            .split(separator: ".", omittingEmptySubsequences: false)
        let digits = parts.joined()
        guard (1...2).contains(parts.count), !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let whole = parts[0].isEmpty ? 0 : Int(parts[0]), whole < 100_000 else { return nil }
        let decimals = parts.count == 2 ? parts[1] : ""
        guard decimals.count <= 2 else { return nil }
        // "5.8" is 80 hundredths, not 8.
        hundredths = whole * 100 + (Int(decimals.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0)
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

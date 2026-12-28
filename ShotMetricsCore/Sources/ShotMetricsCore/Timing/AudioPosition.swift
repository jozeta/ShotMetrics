/// A point in a recording, counted in audio samples from the start of its audio track.
///
/// Sound is the app's time reference: a sample is about 0.02 ms, a video frame at 60 fps about 17 ms.
public struct AudioPosition: Hashable, Sendable, Codable {
    public let sampleIndex: Int64
    /// Samples per second.
    public let sampleRate: Int

    /// - Precondition: `sampleRate` is positive. Callers check the rate when a file is opened.
    public init(sampleIndex: Int64, sampleRate: Int) {
        precondition(sampleRate > 0, "A sample rate must be positive")
        self.sampleIndex = sampleIndex
        self.sampleRate = sampleRate
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sampleIndex = try container.decode(Int64.self, forKey: .sampleIndex)
        guard Self.usableIndexes.contains(sampleIndex) else {
            throw DecodingError.dataCorruptedError(forKey: .sampleIndex, in: container, debugDescription: "Not in any recording")
        }
        sampleRate = try container.decodeSampleRate(forKey: .sampleRate)
    }

    /// More than two weeks at the highest rate. Beyond it, calculations could overflow.
    private static let usableIndexes: ClosedRange<Int64> = -1_000_000_000_000...1_000_000_000_000

    private enum CodingKeys: String, CodingKey {
        case sampleIndex, sampleRate
    }
}

extension AudioPosition: Comparable {
    public static func < (left: AudioPosition, right: AudioPosition) -> Bool {
        // Cross-multiplying compares two different sample rates without rounding.
        Int128(left.sampleIndex) * Int128(right.sampleRate) < Int128(right.sampleIndex) * Int128(left.sampleRate)
    }
}

/// Four times what professional recorders use. Keeps time calculations far from overflowing.
private let highestSampleRate = 768_000

extension KeyedDecodingContainer {
    /// Reads a sample rate and rejects damaged values, which would crash the time calculations.
    func decodeSampleRate(forKey key: Key) throws -> Int {
        let rate = try decode(Int.self, forKey: key)
        guard (1...highestSampleRate).contains(rate) else {
            throw DecodingError.dataCorruptedError(
                forKey: key, in: self, debugDescription: "Not a usable sample rate: \(rate)"
            )
        }
        return rate
    }
}

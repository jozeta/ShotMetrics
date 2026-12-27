import Foundation

/// The app's own start signal while filming, for training without a shot timer.
public struct StartSignal: Hashable, Sendable, Codable {
    /// How long it takes from the start of the recording to the beep. Random, so that nobody can guess it.
    public enum Delay: String, Hashable, Sendable, Codable, CaseIterable {
        case none, short, standard, long

        /// In seconds. Also without a delay there is a moment for the sound of the place, which the beep is compared with.
        public var range: ClosedRange<Double> {
            switch self {
            case .none: 0.5...0.5
            case .short: 1...3
            case .standard: 2...5
            case .long: 4...8
            }
        }
    }

    /// From after the start signal has ended, to a minute.
    public static let parRange = 10...600

    public var isOn: Bool
    public var delay: Delay
    /// Tenths of a second after the start signal. `nil` gives no par signal.
    public var parTenths: Int? {
        didSet { parTenths = Self.allowed(parTenths) }
    }

    public var parSeconds: Double? { parTenths.map { Double($0) / 10 } }

    public init(isOn: Bool = false, delay: Delay = .standard, parTenths: Int? = nil) {
        self.isOn = isOn
        self.delay = delay
        self.parTenths = Self.allowed(parTenths)
    }

    /// Something unknown or missing gets its standard value, so that the rest of the settings is kept.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isOn: (try? values.decode(Bool.self, forKey: .isOn)) ?? false,
            delay: (try? values.decode(Delay.self, forKey: .delay)) ?? .standard,
            parTenths: try? values.decode(Int.self, forKey: .parTenths)
        )
    }

    private static func allowed(_ tenths: Int?) -> Int? {
        tenths.map { min(max($0, parRange.lowerBound), parRange.upperBound) }
    }
}

import Foundation

/// The app's own start signal while filming, for training without a shot timer.
public struct StartSignal: Hashable, Sendable, Codable {
    /// How long it takes from the start of the recording to the beep. Random, so that nobody can guess it.
    public enum Delay: String, Hashable, Sendable, Codable, CaseIterable {
        case none, short, standard, long
        /// Between two times that the user has chosen.
        case custom

        /// In seconds. Also without a delay there is a moment for the sound of the place, which the beep is compared with.
        /// `nil` when the user chooses.
        public var range: ClosedRange<Double>? {
            switch self {
            case .none: 0.5...0.5
            case .short: 1...3
            case .standard: 2...5
            case .long: 4...8
            case .custom: nil
            }
        }
    }

    /// From after the start signal has ended, to a minute.
    public static let parRange = 10...600

    /// What can be chosen for a delay of the user's own.
    public static let delays = 0.5...15.0
    /// How long after the last shot the filming can end by itself.
    public static let stopRange = 3...60

    /// Otherwise a timer of the shooter's own gives the signal.
    public var isOn: Bool
    public var delay: Delay
    /// Tenths of a second after the start signal. `nil` gives no par signal.
    public var parTenths: Int? {
        didSet { parTenths = Self.allowed(parTenths) }
    }

    private var shortest: Double
    private var longest: Double
    /// Only for a delay of the user's own. Pushes the longest one in front of it.
    public var shortestDelay: Double {
        get { shortest }
        set {
            shortest = Self.allowed(newValue, or: shortest)
            longest = max(longest, shortest)
        }
    }
    public var longestDelay: Double {
        get { longest }
        set {
            longest = Self.allowed(newValue, or: longest)
            shortest = min(shortest, longest)
        }
    }

    /// Between what the beep comes.
    public var delayRange: ClosedRange<Double> { delay.range ?? shortest...longest }

    /// Ends the filming this long after the last shot. `nil` leaves it to the user.
    public var stopSeconds: Int? {
        didSet { stopSeconds = Self.allowedStop(stopSeconds) }
    }

    public var parSeconds: Double? { parTenths.map { Double($0) / 10 } }

    public init(isOn: Bool = true, delay: Delay = .standard, parTenths: Int? = nil, stopSeconds: Int? = nil) {
        self.init(isOn: isOn, delay: delay, parTenths: parTenths, stopSeconds: stopSeconds, shortest: 2, longest: 5)
    }

    init(isOn: Bool, delay: Delay = .standard, parTenths: Int?, stopSeconds: Int?, shortest: Double, longest: Double) {
        self.isOn = isOn
        self.delay = delay
        self.parTenths = Self.allowed(parTenths)
        self.stopSeconds = Self.allowedStop(stopSeconds)
        self.shortest = Self.allowed(shortest, or: 2)
        self.longest = max(Self.allowed(longest, or: 5), self.shortest)
    }

    /// Something unknown or missing gets its standard value, so that the rest of the settings is kept.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isOn: (try? values.decode(Bool.self, forKey: .isOn)) ?? true,
            delay: (try? values.decode(Delay.self, forKey: .delay)) ?? .standard,
            parTenths: try? values.decode(Int.self, forKey: .parTenths),
            stopSeconds: try? values.decode(Int.self, forKey: .stopSeconds),
            shortest: (try? values.decode(Double.self, forKey: .shortest)) ?? 2,
            longest: (try? values.decode(Double.self, forKey: .longest)) ?? 5
        )
    }

    private static func allowed(_ delay: Double, or old: Double) -> Double {
        delay.isFinite ? min(max(delay, delays.lowerBound), delays.upperBound) : old
    }

    private static func allowedStop(_ seconds: Int?) -> Int? {
        seconds.map { min(max($0, stopRange.lowerBound), stopRange.upperBound) }
    }

    private static func allowed(_ tenths: Int?) -> Int? {
        tenths.map { min(max($0, parRange.lowerBound), parRange.upperBound) }
    }
}

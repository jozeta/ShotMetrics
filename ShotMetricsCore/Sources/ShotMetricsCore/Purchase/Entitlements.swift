/// What only ShotMetrics Pro has.
public enum ProFeature: String, Sendable, CaseIterable {
    case trends, highlights, ultraHD, tables, customTemplates, comments
}

/// What the free version has a few of. Everything that is neither here nor in `ProFeature` is free without limits.
public enum FreeAllowance: String, Sendable, CaseIterable {
    case overlayVideos, slowVideos, timerRuns
    case comparisons, matches, pictures

    /// Chosen by Johan on 2026-12-28.
    public var limit: Int {
        switch self {
        case .overlayVideos, .slowVideos, .timerRuns: 3
        case .comparisons, .matches, .pictures: 1
        }
    }

    /// Otherwise it is how many there are at the same time, and deleting one makes room for another.
    public var isCountedInTotal: Bool {
        switch self {
        case .overlayVideos, .slowVideos, .timerRuns: true
        case .comparisons, .matches, .pictures: false
        }
    }
}

/// Every rule about free and paid access. The rest of the app asks this type and holds no rules of its own.
///
/// What has been made already can always be opened. Exporting the user's own video without an overlay is always free, so there is
/// nothing to ask for it.
public struct Entitlements: Hashable, Sendable {
    public let hasPro: Bool
    /// Of those that are counted in total. Failed and cancelled exports don't count.
    private let used: [FreeAllowance: Int]

    public init(hasPro: Bool, used: [FreeAllowance: Int] = [:]) {
        self.hasPro = hasPro
        self.used = used
    }

    public func allows(_ feature: ProFeature) -> Bool { hasPro }

    /// - Parameter kept: how many there are now, of those that aren't counted in total.
    /// - Returns: `nil` when there is no limit.
    public func remaining(_ allowance: FreeAllowance, kept: Int = 0) -> Int? {
        guard !hasPro else { return nil }
        return max(0, allowance.limit - (allowance.isCountedInTotal ? used[allowance] ?? 0 : kept))
    }

    public func allowsOneMore(_ allowance: FreeAllowance, kept: Int = 0) -> Bool { remaining(allowance, kept: kept) != 0 }

    /// A small name on videos with an overlay.
    public var marksVideos: Bool { !hasPro }
}

/// What ShotMetrics Pro adds. Everything not listed here is free.
public enum ProFeature: String, Sendable, CaseIterable {
    case comparison, highlights, trends, customTemplates
}

/// Every rule about free and paid access. The rest of the app asks this type and holds no rules of its own.
///
/// Exporting the user's own video without an overlay is always free, so there is nothing to ask for it.
public struct Entitlements: Hashable, Sendable {
    public static let freeOverlayExports = 3

    public let hasPro: Bool
    /// Finished exports with an overlay. Failed and cancelled exports don't count.
    public let overlayExportsUsed: Int

    public init(hasPro: Bool, overlayExportsUsed: Int) {
        self.hasPro = hasPro
        self.overlayExportsUsed = overlayExportsUsed
    }

    public func allows(_ feature: ProFeature) -> Bool {
        hasPro
    }

    /// `nil` means unlimited.
    public var remainingFreeOverlayExports: Int? {
        hasPro ? nil : max(0, Self.freeOverlayExports - overlayExportsUsed)
    }

    public var canExportWithOverlay: Bool {
        remainingFreeOverlayExports != 0
    }
}

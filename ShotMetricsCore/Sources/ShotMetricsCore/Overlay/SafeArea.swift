/// The part of a video that apps leave free of their own buttons and texts. Each side is a part of the frame.
///
/// The social apps move their buttons around, so these are guides with some margin and not exact borders.
public struct SafeArea: Hashable, Sendable {
    public let top: Double
    public let bottom: Double
    public let leading: Double
    public let trailing: Double

    public init(for aspect: OverlayAspect) {
        switch aspect {
        // Shown over the whole screen, with the account and text at the bottom and buttons to the right.
        case .tall: (top, bottom, leading, trailing) = (0.14, 0.35, 0.06, 0.14)
        // Shown in a feed with nothing on top. Only the edges are at risk.
        case .portrait, .square, .wide: (top, bottom, leading, trailing) = (0.05, 0.05, 0.05, 0.05)
        }
    }
}

/// The size of the finished video, and where the recording goes in it.
public struct FrameLayout: Hashable, Sendable {
    public struct Frame: Hashable, Sendable {
        /// From the left, in pixels. Negative when the edge is cropped away.
        public let x: Double
        /// From the top.
        public let y: Double
        public let width: Double
        public let height: Double
    }

    public struct Size: Hashable, Sendable {
        public let width: Double
        public let height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    /// One recording in the frame.
    public struct Pane: Hashable, Sendable {
        /// 0 for the first recording and 1 for the second.
        public let source: Int
        /// What can be seen of it.
        public let area: Frame
        /// All of it, also what lies outside the area.
        public let picture: Frame
        public var opacity = 1.0
        /// Degrees clockwise, around the middle of the picture.
        public var rotation = 0.0
        /// Has a thin edge, to stand out from the picture behind it.
        public var hasOutline = false
    }

    public let width: Int
    public let height: Int
    /// Later ones are on top.
    public let panes: [Pane]
    /// The recording that is at the back.
    public var picture: Frame { panes[0].picture }
    /// The recording has too few pixels for the size that was asked for, so the video is smaller.
    public let isLimited: Bool

    /// - Parameters:
    ///   - sourceWidth: as shown, after any rotation.
    ///   - position: 0 to 1, see `ExportSettings.position`.
    public init(sourceWidth: Double, sourceHeight: Double, aspect: ExportSettings.Aspect, fills: Bool, position: Double, shortSide: Int) {
        let source = (width: max(sourceWidth, 2), height: max(sourceHeight, 2))
        let ratio = aspect.overlayAspect?.ratio ?? source.width / source.height
        // The frame at the recording's own scale. A larger one would only be enlarged.
        let isWider = source.width / source.height > ratio
        let followsHeight = isWider == fills
        let natural = followsHeight
            ? (width: source.height * ratio, height: source.height) : (width: source.width, height: source.width / ratio)
        let scale = min(1, Double(shortSide) / min(natural.width, natural.height), Self.longest / max(natural.width, natural.height))
        isLimited = Double(shortSide) > min(natural.width, natural.height) + 1
        // Encoders need even sizes.
        width = max(2, Int((natural.width * scale / 2).rounded()) * 2)
        height = max(2, Int((natural.height * scale / 2).rounded()) * 2)

        let frame = (width: Double(width), height: Double(height))
        let horizontal = frame.width / source.width, vertical = frame.height / source.height
        let pictureScale = fills ? max(horizontal, vertical) : min(horizontal, vertical)
        let size = (width: source.width * pictureScale, height: source.height * pictureScale)
        let place = fills ? min(max(position, 0), 1) : 0.5
        let picture = Frame(
            x: (frame.width - size.width) * place, y: (frame.height - size.height) * place, width: size.width, height: size.height
        )
        panes = [Pane(source: 0, area: Frame(x: 0, y: 0, width: frame.width, height: frame.height), picture: picture)]
    }

    /// The long side of 4K. A phone can't encode much more.
    static let longest = 3_840.0

    init(width: Int, height: Int, panes: [Pane], isLimited: Bool) {
        self.width = width
        self.height = height
        self.panes = panes
        self.isLimited = isLimited
    }

    public var overlayAspect: OverlayAspect {
        .nearest(width: Double(width), height: Double(height))
    }
}

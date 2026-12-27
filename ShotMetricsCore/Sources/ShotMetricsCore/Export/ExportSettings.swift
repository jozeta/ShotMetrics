import Foundation

/// How a video is exported.
public struct ExportSettings: Hashable, Sendable, Codable {
    public enum Aspect: String, Hashable, Sendable, Codable, CaseIterable {
        case original, tall, portrait, square, wide

        /// `nil` keeps the shape of the recording.
        public var overlayAspect: OverlayAspect? {
            switch self {
            case .original: nil
            case .tall: .tall
            case .portrait: .portrait
            case .square: .square
            case .wide: .wide
            }
        }
    }

    public enum Resolution: String, Hashable, Sendable, Codable, CaseIterable {
        case hd720, fullHD, ultraHD

        /// Pixels along the shorter side.
        public var shortSide: Int {
            switch self {
            case .hd720: 720
            case .fullHD: 1_080
            case .ultraHD: 2_160
            }
        }
    }

    public enum Codec: String, Hashable, Sendable, Codable, CaseIterable {
        /// Plays everywhere.
        case h264
        /// Smaller files.
        case hevc
    }

    public enum Preset: String, Hashable, Sendable, Codable, CaseIterable {
        case social, youTube, messaging
    }

    public var preset: Preset
    public var aspect: Aspect
    /// Fills the frame and crops, instead of showing everything with black bars.
    public var fills: Bool
    /// Which part to keep when cropping: 0 is the left or top, 1 the right or bottom.
    public var position = 0.5
    public var resolution: Resolution
    public var codec: Codec
    public var hasOverlay = true
    /// Off by default, because a date and a place say more about the user than most want to share.
    public var keepsDateAndPlace = false

    public init(preset: Preset) {
        self.preset = preset
        switch preset {
        case .social: (aspect, fills, resolution, codec) = (.tall, true, .fullHD, .h264)
        case .youTube: (aspect, fills, resolution, codec) = (.original, true, .ultraHD, .hevc)
        case .messaging: (aspect, fills, resolution, codec) = (.original, true, .fullHD, .h264)
        }
    }

    /// Keeps what isn't part of a preset.
    public mutating func use(_ preset: Preset) {
        var new = ExportSettings(preset: preset)
        new.position = position
        new.hasOverlay = hasOverlay
        new.keepsDateAndPlace = keepsDateAndPlace
        self = new
    }

    public func framesPerSecond(source: Double) -> Double {
        let highest: Double = preset == .messaging ? 30 : 60
        return source.isFinite && source > 0 ? min(source, highest) : 30
    }

    public static let soundBitsPerSecond = 160_000

    public func pictureBitsPerSecond(layout: FrameLayout, framesPerSecond: Double) -> Int {
        let bitsPerPixel = (preset == .messaging ? 0.1 : 0.13) * (codec == .hevc ? 0.6 : 1)
        return max(400_000, Int(Double(layout.width * layout.height) * framesPerSecond * bitsPerPixel))
    }

    public func estimatedBytes(seconds: Double, layout: FrameLayout, framesPerSecond source: Double) -> Int64 {
        let bits = pictureBitsPerSecond(layout: layout, framesPerSecond: framesPerSecond(source: source)) + Self.soundBitsPerSecond
        return Int64(max(0, seconds.isFinite ? seconds : 0) * Double(bits) / 8)
    }
}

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

    public let width: Int
    public let height: Int
    public let picture: Frame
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
        let scale = min(1, Double(shortSide) / min(natural.width, natural.height))
        isLimited = Double(shortSide) > min(natural.width, natural.height) + 1
        // Encoders need even sizes.
        width = max(2, Int((natural.width * scale / 2).rounded()) * 2)
        height = max(2, Int((natural.height * scale / 2).rounded()) * 2)

        let frame = (width: Double(width), height: Double(height))
        let horizontal = frame.width / source.width, vertical = frame.height / source.height
        let pictureScale = fills ? max(horizontal, vertical) : min(horizontal, vertical)
        let size = (width: source.width * pictureScale, height: source.height * pictureScale)
        let place = fills ? min(max(position, 0), 1) : 0.5
        picture = Frame(
            x: (frame.width - size.width) * place, y: (frame.height - size.height) * place, width: size.width, height: size.height
        )
    }

    public var overlayAspect: OverlayAspect {
        .nearest(width: Double(width), height: Double(height))
    }
}

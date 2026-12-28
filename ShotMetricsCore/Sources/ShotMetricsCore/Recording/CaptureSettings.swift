/// What the user wants to film with.
public struct CaptureSettings: Hashable, Sendable, Codable {
    public enum Lens: String, Hashable, Sendable, Codable, CaseIterable {
        case ultraWide, wide, telephoto
    }

    public enum Resolution: String, Hashable, Sendable, Codable, CaseIterable {
        /// 1920 x 1080
        case fullHD
        /// 3840 x 2160
        case ultraHD

        public var width: Int32 { self == .fullHD ? 1_920 : 3_840 }
        public var height: Int32 { self == .fullHD ? 1_080 : 2_160 }
    }

    /// The frame rates the app offers.
    public static let frameRates = [30, 60, 120]
    public static let standard = CaptureSettings(lens: .wide, resolution: .fullHD, framesPerSecond: 60)

    public var lens: Lens
    public var resolution: Resolution
    public var framesPerSecond: Int

    public init(lens: Lens, resolution: Resolution, framesPerSecond: Int) {
        self.lens = lens
        self.resolution = resolution
        self.framesPerSecond = framesPerSecond
    }
}

/// Every combination this phone can film with.
public struct CaptureCapabilities: Hashable, Sendable {
    public let modes: Set<CaptureSettings>

    public init(modes: Set<CaptureSettings>) {
        self.modes = modes
    }

    /// For choosing before the camera is known. What a phone can't do becomes the closest it can.
    public static let everything = CaptureCapabilities(modes: Set(CaptureSettings.Lens.allCases.flatMap { lens in
        CaptureSettings.Resolution.allCases.flatMap { resolution in
            CaptureSettings.frameRates.map { CaptureSettings(lens: lens, resolution: resolution, framesPerSecond: $0) }
        }
    }))

    public var lenses: [CaptureSettings.Lens] {
        CaptureSettings.Lens.allCases.filter { lens in modes.contains { $0.lens == lens } }
    }

    public func resolutions(for lens: CaptureSettings.Lens) -> [CaptureSettings.Resolution] {
        CaptureSettings.Resolution.allCases.filter { resolution in
            modes.contains { $0.lens == lens && $0.resolution == resolution }
        }
    }

    public func frameRates(for lens: CaptureSettings.Lens, _ resolution: CaptureSettings.Resolution) -> [Int] {
        modes.filter { $0.lens == lens && $0.resolution == resolution }.map(\.framesPerSecond).sorted()
    }

    /// What is wanted, or the most similar the phone can do. The lens matters most, then the resolution.
    /// `nil` when there is no camera.
    public func closest(to wanted: CaptureSettings) -> CaptureSettings? {
        let sameLens = modes.filter { $0.lens == wanted.lens }
        let withLens = sameLens.isEmpty ? modes.filter { $0.lens == .wide } : sameLens
        let candidates = withLens.isEmpty ? modes : withLens
        let sameResolution = candidates.filter { $0.resolution == wanted.resolution }
        return (sameResolution.isEmpty ? candidates : sameResolution).min { first, second in
            // Differences in frame rate decide, and of two equally far away the lower one is the safer choice.
            (abs(first.framesPerSecond - wanted.framesPerSecond), first.framesPerSecond)
                < (abs(second.framesPerSecond - wanted.framesPerSecond), second.framesPerSecond)
        }
    }
}

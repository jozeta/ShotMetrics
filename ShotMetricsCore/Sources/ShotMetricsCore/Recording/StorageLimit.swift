/// Keeps a recording from filling the phone, which would end it in the middle of a run.
public struct StorageLimit: Sendable {
    /// Always left free, so that the file can be finished and the phone keeps working.
    private static let reserve: Int64 = 250_000_000
    /// A recording must have room for at least this long.
    private static let shortestRecording = 120.0

    private let bytesPerSecond: Double

    public init(settings: CaptureSettings) {
        // Rough, on the high side: about 0.12 bits per pixel, plus the uncompressed sound.
        let pixels = Double(settings.resolution.width) * Double(settings.resolution.height)
        bytesPerSecond = pixels * Double(settings.framesPerSecond) * 0.12 / 8 + 48_000 * 3
    }

    public func secondsLeft(freeBytes: Int64) -> Double {
        max(0, Double(freeBytes - Self.reserve) / bytesPerSecond)
    }

    public func canStart(freeBytes: Int64) -> Bool {
        secondsLeft(freeBytes: freeBytes) >= Self.shortestRecording
    }

    public func mustStop(freeBytes: Int64) -> Bool {
        freeBytes < Self.reserve
    }
}

import Foundation

/// Places the audio track on the asset's timeline, which the video shares.
///
/// The two tracks of a file don't have to start at the same moment, so a sample index alone doesn't say
/// which picture belongs to it.
public struct AudioTimeline: Hashable, Sendable, Codable {
    public let sampleRate: Int
    /// Where the audio track's first sample sits on the asset timeline. Can be negative.
    public let trackStartSeconds: Double

    /// - Precondition: `sampleRate` is positive. Callers check the rate when a file is opened.
    public init(sampleRate: Int, trackStartSeconds: Double) {
        precondition(sampleRate > 0, "A sample rate must be positive")
        self.sampleRate = sampleRate
        self.trackStartSeconds = trackStartSeconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sampleRate = try container.decodeSampleRate(forKey: .sampleRate)
        trackStartSeconds = try container.decode(Double.self, forKey: .trackStartSeconds)
    }

    public func assetSeconds(of position: AudioPosition) -> Double {
        trackStartSeconds + Double(position.sampleIndex) / Double(position.sampleRate)
    }

    /// The sample nearest to a time on the asset timeline.
    public func position(atAssetSeconds seconds: Double) -> AudioPosition {
        let samples = ((seconds - trackStartSeconds) * Double(sampleRate)).rounded()
        // Players can report an undefined time, for example before an item is ready. Converting that to an
        // integer would crash, so it falls back to the start of the track.
        let index = Int64(exactly: samples) ?? 0
        return AudioPosition(sampleIndex: index, sampleRate: sampleRate)
    }

    private enum CodingKeys: String, CodingKey {
        case sampleRate, trackStartSeconds
    }
}

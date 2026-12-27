import AVFoundation
import ShotMetricsCore

/// A video with parts slowed down or left out, made from the original without changing it.
struct VideoCut: Sendable {
    let source: VideoSource
    /// From the time in this video to the time in the original.
    let map: TimeMap

    var range: ClosedRange<Double> { 0...map.outputDuration }

    /// Every track is cut and stretched in the same way, so that pictures and sound stay together.
    static func make(_ original: VideoSource, _ map: TimeMap, sound: VideoEffects.Sound) async throws -> VideoCut {
        let composition = try await editable(original)
        // From the end, so that the places before stay where they are.
        var end = CMTime(seconds: original.duration + 1, preferredTimescale: timescale)
        for segment in map.segments.reversed() {
            let (from, until) = (time(segment.source.lowerBound), time(segment.source.upperBound))
            for track in composition.tracks {
                try remove(until, end, from: track)
                guard segment.speed != 1 else { continue }
                if track.mediaType == .audio, sound == .silent {
                    try silence(from, until, speed: segment.speed, in: track)
                } else {
                    stretch(from, until, speed: segment.speed, in: track)
                }
            }
            end = from
        }
        for track in composition.tracks { try remove(.zero, end, from: track) }
        guard let asset = composition.copy() as? AVComposition else { throw CocoaError(.featureUnsupported) }
        var source = VideoSource(
            asset: asset, pictures: original.pictures, framesPerSecond: original.framesPerSecond, duration: map.outputDuration,
            audioMix: original.audioMix
        )
        // Deeper as it gets slower, as a slow recording sounds. The other ways smear short sounds such as shots.
        source.slowSound = .varispeed
        return VideoCut(source: source, map: map)
    }

    private static let timescale: CMTimeScale = 48_000

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: timescale) }

    /// With the same track numbers as the original, which the layout and the sound mix refer to.
    private static func editable(_ original: VideoSource) async throws -> AVMutableComposition {
        if let made = original.asset as? AVComposition {
            guard let copy = made.mutableCopy() as? AVMutableComposition else { throw CocoaError(.featureUnsupported) }
            return copy
        }
        let composition = AVMutableComposition()
        let picture = try await original.asset.loadTrack(withTrackID: original.pictures[0].track)
        // The same track as the times come from.
        let sound = try await original.asset.loadTracks(withMediaType: .audio).first
        for track in [picture, sound].compactMap(\.self) {
            guard let copy = composition.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: track.trackID) else {
                throw CocoaError(.featureUnsupported)
            }
            let range = try await track.load(.timeRange)
            try copy.insertTimeRange(range, of: track, at: range.start)
        }
        return composition
    }

    /// A track can be shorter than the others.
    private static func part(_ from: CMTime, _ until: CMTime, of track: AVMutableCompositionTrack) -> CMTimeRange? {
        let end = min(until, track.timeRange.end)
        return from < end ? CMTimeRange(start: from, end: end) : nil
    }

    private static func remove(_ from: CMTime, _ until: CMTime, from track: AVMutableCompositionTrack) throws {
        if let part = part(from, until, of: track) { track.removeTimeRange(part) }
    }

    private static func stretch(_ from: CMTime, _ until: CMTime, speed: Double, in track: AVMutableCompositionTrack) {
        guard let part = part(from, until, of: track) else { return }
        track.scaleTimeRange(part, toDuration: CMTimeMultiplyByFloat64(part.duration, multiplier: 1 / speed))
    }

    private static func silence(_ from: CMTime, _ until: CMTime, speed: Double, in track: AVMutableCompositionTrack) throws {
        guard let part = part(from, until, of: track) else { return }
        track.removeTimeRange(part)
        let duration = CMTimeMultiplyByFloat64(part.duration, multiplier: 1 / speed)
        // Nothing has to be put after the last sound.
        if from < track.timeRange.end { track.insertEmptyTimeRange(CMTimeRange(start: from, duration: duration)) }
    }
}

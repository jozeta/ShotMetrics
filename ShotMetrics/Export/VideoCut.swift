import AVFoundation
import ShotMetricsCore

/// A video with parts slowed down or left out, made from the original without changing it.
struct VideoCut: Sendable {
    let source: VideoSource
    /// From the time in this video to the time in the original.
    let map: TimeMap

    var range: ClosedRange<Double> { 0...map.outputDuration }

    /// Every track is cut and stretched in the same way, so that pictures and sound stay together.
    ///
    /// - Parameter spoken: comments, which are heard at their usual speed also in slow motion.
    static func make(
        _ original: VideoSource, _ map: TimeMap, sound: VideoEffects.Sound, spoken: [SpokenComment] = []
    ) async throws -> VideoCut {
        let composition = try await editable(original)
        guard let whole = composition.copy() as? AVComposition else { throw CocoaError(.featureUnsupported) }
        let files = try TemporaryFiles()
        // From the end, so that the places before stay where they are.
        var end = CMTime(seconds: original.duration + 1, preferredTimescale: timescale)
        for segment in map.segments.reversed() {
            let (from, until) = (time(segment.source.lowerBound), time(segment.source.upperBound))
            for track in composition.tracks {
                try remove(until, end, from: track)
                guard segment.speed != 1 else { continue }
                guard let part = part(from, until, of: track) else { continue }
                let duration = CMTimeMultiplyByFloat64(part.duration, multiplier: 1 / segment.speed)
                if track.mediaType == .video {
                    track.scaleTimeRange(part, toDuration: duration)
                } else if sound == .silent {
                    silence(part, duration, in: track)
                } else if let recorded = try await whole.loadTrack(withTrackID: track.trackID) {
                    let file = files.folder.appending(path: "\(UUID()).caf")
                    try SlowSound(track: recorded, asset: whole).write(part, speed: segment.speed, lasting: duration, to: file)
                    try await replace(part, with: file, lasting: duration, in: track)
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
        source.files = files
        source.recording = original.recording ?? original.asset
        return VideoCut(source: try await source.adding(spoken, in: map), map: map)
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

    private static func replace(
        _ part: CMTimeRange, with file: URL, lasting duration: CMTime, in track: AVMutableCompositionTrack
    ) async throws {
        let asset = AVURLAsset(url: file)
        guard let made = try await asset.loadTracks(withMediaType: .audio).first else { throw CocoaError(.fileReadCorruptFile) }
        track.removeTimeRange(part)
        // A track doesn't keep the file it belongs to, and is of no use without it.
        try withExtendedLifetime(asset) {
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: made, at: part.start)
        }
    }

    private static func silence(_ part: CMTimeRange, _ duration: CMTime, in track: AVMutableCompositionTrack) {
        track.removeTimeRange(part)
        // Nothing has to be put after the last sound.
        if part.start < track.timeRange.end { track.insertEmptyTimeRange(CMTimeRange(start: part.start, duration: duration)) }
    }
}

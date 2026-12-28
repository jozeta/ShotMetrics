import AVFoundation
import ShotMetricsCore

/// What a video is made from: one recording, or two that are compared.
///
/// Unchecked because `AVAsset` and `AVAudioMix` aren't marked as sendable. These are a file or finished copies, which never change.
struct VideoSource: @unchecked Sendable {
    /// One recording's picture.
    struct Picture: Sendable {
        let track: CMPersistentTrackID
        /// As stored in the file, before it is turned.
        let naturalSize: CGSize
        /// Turns the stored picture the way the phone was held.
        let transform: CGAffineTransform

        /// As it is shown.
        var size: CGSize { CGRect(origin: .zero, size: naturalSize).applying(transform).size }
        var layoutSize: FrameLayout.Size { FrameLayout.Size(width: size.width, height: size.height) }
    }

    let asset: AVAsset
    /// In the order that `FrameLayout.Pane.source` counts them.
    let pictures: [Picture]
    let framesPerSecond: Double
    let duration: Double
    /// Only when two sounds are heard at once.
    let audioMix: AVAudioMix?
    /// Files that were made for it and are kept for as long as it is used.
    var files: TemporaryFiles?
    /// The recording that a cut was made from, which has the date and the place.
    var recording: AVAsset?
    /// Every sound in it is to be heard. Otherwise only the first one, which the times come from.
    var hasVoice = false
    /// Spoken comments that couldn't be read, and are left out.
    var unreadableVoices: Set<UUID> = []

    /// Of the first picture, as it is shown.
    var size: CGSize { pictures[0].size }

    init(_ url: URL) async throws {
        asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let (size, transform, rate) = try await video.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let duration = try await asset.load(.duration).seconds
        // The turn also comes from the file, and could leave nothing of the picture.
        guard Self.isUsable(size, transform), duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        pictures = [Picture(track: video.trackID, naturalSize: size, transform: transform)]
        framesPerSecond = Self.usableRate(Double(rate))
        self.duration = duration
        audioMix = nil
    }

    static func isUsable(_ size: CGSize, _ transform: CGAffineTransform) -> Bool {
        let shown = CGRect(origin: .zero, size: size).applying(transform).size
        return [size.width, size.height, shown.width, shown.height].allSatisfy { $0.isFinite && (2...100_000).contains($0) }
    }

    /// The rate comes from the file, so it can be anything. No phone films at more than 240.
    static func usableRate(_ rate: Double) -> Double {
        rate.isFinite && rate > 0 ? min(max(rate, 1), 1_000) : 30
    }

    init(asset: AVAsset, pictures: [Picture], framesPerSecond: Double, duration: Double, audioMix: AVAudioMix?) {
        self.asset = asset
        self.pictures = pictures
        self.framesPerSecond = framesPerSecond
        self.duration = duration
        self.audioMix = audioMix
    }
}

// MARK: - Two recordings

extension VideoSource {
    /// Two at once are turned down, so that shots at the same time don't get distorted.
    private static let sharedVolume: Float = 0.7

    /// Both recordings on the timeline of the comparison. The files are only read.
    static func comparing(
        _ first: VideoSource, _ second: VideoSource, timeline: ComparisonTimeline, sound: ComparisonDocument.Sound
    ) async throws -> VideoSource {
        let composition = AVMutableComposition()
        var pictures: [Picture] = [], heard: [AVMutableCompositionTrack] = []
        for (side, source) in [(RunSide.first, first), (.second, second)] {
            pictures.append(try await addPicture(of: source, side, timeline, to: composition))
            guard sound.includes(side), let track = try await addSound(of: source, side, timeline, to: composition) else { continue }
            heard.append(track)
        }
        var mix: AVMutableAudioMix?
        if heard.count > 1 {
            mix = AVMutableAudioMix()
            mix?.inputParameters = heard.map { track in
                let parameters = AVMutableAudioMixInputParameters(track: track)
                parameters.setVolume(sharedVolume, at: .zero)
                return parameters
            }
        }
        guard let asset = composition.copy() as? AVComposition else { throw CocoaError(.featureUnsupported) }
        return VideoSource(
            asset: asset, pictures: pictures, framesPerSecond: max(first.framesPerSecond, second.framesPerSecond),
            duration: timeline.duration, audioMix: mix?.copy() as? AVAudioMix
        )
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48_000) }

    private static func addPicture(
        of source: VideoSource, _ side: RunSide, _ timeline: ComparisonTimeline, to composition: AVMutableComposition
    ) async throws -> Picture {
        let picture = source.pictures[0]
        guard let recorded = try await source.asset.loadTrack(withTrackID: picture.track),
              let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw CocoaError(.fileReadCorruptFile) }
        let available = try await recorded.load(.timeRange)
        // The picture can be a little shorter than the sound.
        let clip = timeline.clips[side]
        let from = max(time(clip.lowerBound), available.start), until = min(time(clip.upperBound), available.end)
        guard from < until else { throw CocoaError(.fileReadCorruptFile) }
        let start = time(timeline.start(of: side)) + (from - time(clip.lowerBound))
        let end = time(timeline.duration)
        // A single picture, stretched for as long as it stands still.
        let one = min(CMTime(seconds: 1 / source.framesPerSecond, preferredTimescale: 48_000), until - from)

        var reached = CMTime.zero
        func hold(_ moment: CMTime, until next: CMTime) throws {
            guard next - reached > CMTime(value: 1, timescale: 600) else { return }
            try track.insertTimeRange(CMTimeRange(start: moment, duration: one), of: recorded, at: reached)
            track.scaleTimeRange(CMTimeRange(start: reached, duration: one), toDuration: next - reached)
            reached = next
        }
        try hold(from, until: start)
        try track.insertTimeRange(CMTimeRange(start: from, end: until), of: recorded, at: reached)
        reached = CMTimeAdd(reached, until - from)
        try hold(until - one, until: end)
        return Picture(track: track.trackID, naturalSize: picture.naturalSize, transform: picture.transform)
    }

    private static func addSound(
        of source: VideoSource, _ side: RunSide, _ timeline: ComparisonTimeline, to composition: AVMutableComposition
    ) async throws -> AVMutableCompositionTrack? {
        // The same track as the times come from.
        guard let recorded = try await source.asset.loadTracks(withMediaType: .audio).first else { return nil }
        let available = try await recorded.load(.timeRange), clip = timeline.clips[side]
        let from = max(time(clip.lowerBound), available.start), until = min(time(clip.upperBound), available.end)
        guard from < until, let track = composition.addMutableTrack(
            withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { return nil }
        let start = time(timeline.start(of: side)) + (from - time(clip.lowerBound))
        try track.insertTimeRange(CMTimeRange(start: from, end: until), of: recorded, at: start)
        return track
    }
}

extension ComparisonDocument.Sound {
    fileprivate func includes(_ side: RunSide) -> Bool {
        switch self {
        case .first: side == .first
        case .second: side == .second
        case .both: true
        case .none: false
        }
    }
}

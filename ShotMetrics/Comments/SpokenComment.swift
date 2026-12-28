import AVFoundation
import ShotMetricsCore

/// A spoken comment and the file it is in.
struct SpokenComment: Hashable, Sendable {
    let clip: VoiceClip
    let file: URL
    var isReadable: Bool { (try? VoiceFile.seconds(of: file)).map { $0 > 0 } ?? false }
}

extension VideoSource {
    /// How loud the recording is while somebody speaks. The shots can still be heard.
    static let volumeBehindVoice: Float = 0.2
    private static let fade = 0.15

    /// With comments on top of its own sound. The video has to be made for it already, as `VideoCut` does.
    ///
    /// - Parameter map: how the video was cut from the recording.
    /// - Returns: `unreadableVoices` tells which had to be left out.
    func adding(_ all: [SpokenComment], in map: TimeMap) async throws -> VideoSource {
        let spoken = all.filter(\.isReadable), places = VoiceClip.placed(spoken.map(\.clip), in: map)
        let unreadable = Set(all.map(\.clip.id)).subtracting(spoken.map(\.clip.id))
        guard !places.isEmpty else {
            var source = self
            source.unreadableVoices = unreadable
            return source
        }
        guard let composition = (asset as? AVComposition)?.mutableCopy() as? AVMutableComposition,
              let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw CocoaError(.featureUnsupported) }
        for place in places {
            guard let file = spoken.first(where: { $0.clip == place.clip })?.file else { continue }
            let asset = AVURLAsset(url: file)
            guard let voice = try await asset.loadTracks(withMediaType: .audio).first else { throw CocoaError(.fileReadCorruptFile) }
            let available = try await voice.load(.timeRange)
            let range = CMTimeRange(start: available.start, duration: min(available.duration, Self.moment(place.length)))
            // A track doesn't keep the file it belongs to.
            try withExtendedLifetime(asset) { try track.insertTimeRange(range, of: voice, at: Self.moment(place.start)) }
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = composition.tracks(withMediaType: .audio).filter { $0.trackID != track.trackID }.map {
            Self.quieter($0, during: places.map { $0.start...$0.start + $0.length })
        }
        guard let made = composition.copy() as? AVComposition else { throw CocoaError(.featureUnsupported) }
        var source = VideoSource(
            asset: made, pictures: pictures, framesPerSecond: framesPerSecond, duration: duration, audioMix: mix.copy() as? AVAudioMix
        )
        (source.files, source.recording, source.hasVoice, source.unreadableVoices) = (files, recording, true, unreadable)
        return source
    }

    private static func moment(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48_000) }

    private static func quieter(_ track: AVMutableCompositionTrack, during parts: [ClosedRange<Double>]) -> AVAudioMixInputParameters {
        let parameters = AVMutableAudioMixInputParameters(track: track)
        // Up and down again between two that are close would only be heard as noise.
        let joined = parts.reduce(into: [ClosedRange<Double>]()) { joined, part in
            if let last = joined.last, part.lowerBound - last.upperBound < fade * 4 {
                joined[joined.count - 1] = last.lowerBound...max(last.upperBound, part.upperBound)
            } else {
                joined.append(part)
            }
        }
        func change(from old: Float, until new: Float, at seconds: Double) {
            let range = CMTimeRange(start: moment(seconds), duration: moment(fade))
            parameters.setVolumeRamp(fromStartVolume: old, toEndVolume: new, timeRange: range)
        }
        for part in joined {
            if part.lowerBound < fade {
                parameters.setVolume(volumeBehindVoice, at: .zero)
            } else {
                change(from: 1, until: volumeBehindVoice, at: part.lowerBound - fade)
            }
            change(from: volumeBehindVoice, until: 1, at: part.upperBound)
        }
        return parameters
    }
}

/// The whole recording with its spoken comments, for the player. Made again when they change.
@MainActor
@Observable
final class VoicedVideo {
    /// `nil` when there are none, and then the recording itself is played.
    private(set) var source: VideoSource?
    /// Why they can't be heard.
    private(set) var problem: (any Error)?
    /// Comments whose files are damaged or gone.
    var unreadable: Set<UUID> { source?.unreadableVoices ?? [] }
    private var spoken: [SpokenComment] = []
    private var work: Task<Void, Never>?

    func follow(_ recording: VideoSource?, _ new: [SpokenComment]) {
        guard new != spoken, let recording else { return }
        spoken = new
        problem = nil
        work?.cancel()
        guard !new.isEmpty, let whole = try? TimeMap(trimmedTo: 0...recording.duration) else {
            source = nil
            return
        }
        work = Task {
            do {
                let made = try await VideoCut.make(recording, whole, sound: .slowed, spoken: new).source
                if !Task.isCancelled { source = made }
            } catch {
                guard !Task.isCancelled else { return }
                (source, problem) = (nil, error)
            }
        }
    }

    func waitUntilMade() async { await work?.value }
}

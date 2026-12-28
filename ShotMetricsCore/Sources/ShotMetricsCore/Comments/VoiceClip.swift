import Foundation

/// A spoken comment that begins at a moment in the recording. The sound is a file next to the video.
public struct VoiceClip: Hashable, Sendable, Codable, Identifiable {
    public let id: UUID
    /// Seconds into the recording.
    public let start: Double
    public let length: Double

    public init(id: UUID, start: Double, length: Double) {
        self.id = id
        self.start = start
        self.length = length
    }

    /// Where a comment is heard in the finished video.
    public struct Placement: Hashable, Sendable {
        public let clip: VoiceClip
        public let start: Double
        /// Can be shorter than the comment.
        public let length: Double
    }

    /// Shorter than any word.
    public static let shortest = 0.3

    /// A comment begins when its moment is shown, and is always heard at its usual speed. One whose moment is cut away is left out,
    /// and one that would go on into the next stops there.
    public static func placed(_ clips: [VoiceClip], in map: TimeMap) -> [Placement] {
        let starts = clips.compactMap { clip -> (clip: VoiceClip, start: Double)? in
            guard clip.start.isFinite, clip.length.isFinite, clip.length > 0 else { return nil }
            return map.outputTime(atSource: clip.start).map { (clip, $0) }
        }.sorted { $0.start < $1.start }
        return starts.indices.compactMap { index in
            let (clip, start) = starts[index]
            let limit = index + 1 < starts.count ? starts[index + 1].start : map.outputDuration
            let length = min(clip.length, limit - start)
            return length > 0.01 ? Placement(clip: clip, start: start, length: length) : nil
        }
    }

    /// As on a tape, a new one takes the place of those that began while it was spoken.
    public static func adding(_ new: VoiceClip, to clips: [VoiceClip]) -> [VoiceClip] {
        let kept = clips.filter { !(new.start..<new.start + new.length).contains($0.start) }
        return (kept + [new]).sorted { $0.start < $1.start }
    }
}

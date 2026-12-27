/// Connects the time in the finished video with the time in the original recording.
///
/// Trims, cuts and slow motion are all lists of segments. Preview, export and the overlay clock ask this type,
/// so the clock shows real elapsed time whatever the playback speed is.
public struct TimeMap: Hashable, Sendable {
    /// A part of the recording that is played, and how fast.
    public struct Segment: Hashable, Sendable {
        /// Seconds in the recording.
        public let source: ClosedRange<Double>
        /// 1 is normal, 0.25 is quarter speed.
        public let speed: Double

        public init(source: ClosedRange<Double>, speed: Double) {
            self.source = source
            self.speed = speed
        }

        var outputDuration: Double {
            (source.upperBound - source.lowerBound) / speed
        }

        var isPlayable: Bool {
            source.lowerBound.isFinite && source.upperBound.isFinite && source.lowerBound < source.upperBound
                && speed.isFinite && speed > 0
        }
    }

    /// Segments must be playable, in order and without overlaps.
    public struct InvalidSegments: Error {}

    private struct PlacedSegment: Hashable {
        let segment: Segment
        let outputStart: Double
    }

    private let placed: [PlacedSegment]
    public let outputDuration: Double
    public var segments: [Segment] { placed.map(\.segment) }

    public init(segments: [Segment]) throws(InvalidSegments) {
        let isInOrder = zip(segments, segments.dropFirst()).allSatisfy {
            $0.source.upperBound <= $1.source.lowerBound
        }
        guard !segments.isEmpty, segments.allSatisfy(\.isPlayable), isInOrder else { throw InvalidSegments() }

        var outputStart = 0.0
        placed = segments.map { segment in
            defer { outputStart += segment.outputDuration }
            return PlacedSegment(segment: segment, outputStart: outputStart)
        }
        outputDuration = outputStart
    }

    /// One continuous part of the recording, slowed down in places. Everything between is at normal speed.
    public init(trimmedTo trim: ClosedRange<Double>, slowRanges: [Segment] = []) throws(InvalidSegments) {
        var segments: [Segment] = []
        var position = trim.lowerBound
        for slow in slowRanges.sorted(by: { $0.source.lowerBound < $1.source.lowerBound }) {
            let start = max(slow.source.lowerBound, trim.lowerBound)
            let end = min(slow.source.upperBound, trim.upperBound)
            // A range outside the trim isn't shown at all.
            guard start < end else { continue }
            guard start >= position else { throw InvalidSegments() }
            if position < start {
                segments.append(Segment(source: position...start, speed: 1))
            }
            segments.append(Segment(source: start...end, speed: slow.speed))
            position = end
        }
        if position < trim.upperBound {
            segments.append(Segment(source: position...trim.upperBound, speed: 1))
        }
        try self.init(segments: segments)
    }

    /// The moment in the recording that is shown at a time in the finished video, held at both ends.
    public func sourceTime(atOutput outputTime: Double) -> Double {
        let current = placed.last { $0.outputStart <= outputTime } ?? placed[0]
        let elapsed = outputTime > current.outputStart ? outputTime - current.outputStart : 0
        return min(current.segment.source.lowerBound + elapsed * current.segment.speed, current.segment.source.upperBound)
    }

    /// When a moment in the recording is shown, or `nil` if it was trimmed or cut away.
    public func outputTime(atSource sourceTime: Double) -> Double? {
        guard let current = placed.first(where: { $0.segment.source.contains(sourceTime) }) else { return nil }
        return current.outputStart + (sourceTime - current.segment.source.lowerBound) / current.segment.speed
    }
}

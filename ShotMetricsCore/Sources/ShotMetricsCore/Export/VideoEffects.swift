import Foundation

/// Slow motion and highlights in the exported video. The overlay goes on showing real time.
public struct VideoEffects: Hashable, Sendable, Codable {
    public enum Slowing: String, Hashable, Sendable, Codable, CaseIterable {
        case never, aroundShots, part
    }

    public enum Sound: String, Hashable, Sendable, Codable, CaseIterable {
        case slowed, silent
    }

    /// Something to slow down at or to keep.
    public struct Moment: Hashable, Sendable, Identifiable {
        public let id: Shot.ID
        /// In the recording, or in the comparison.
        public let seconds: Double

        public init(id: Shot.ID, seconds: Double) {
            self.id = id
            self.seconds = seconds
        }
    }

    public static let speeds = [0.5, 0.25, 0.125]
    /// How far around a shot, in seconds.
    public static let distances = 0.0...5.0

    /// Keeps only what is around the chosen shots.
    public var isHighlights = false
    public var secondsBefore = 1.0
    public var secondsAfter = 1.0

    public var slowing = Slowing.never
    public var speed = 0.25
    public var slowBefore = 0.1
    public var slowAfter = 0.4
    /// For `Slowing.part`. See `slowPart` for what it is until it is chosen.
    public var part: ClosedRange<Double>?
    /// Of the parts in slow motion.
    public var sound = Sound.slowed
    /// Remembers those that aren't wanted, so that a shot that is added later is included.
    public var leftOut: Set<Shot.ID> = []

    public init() {}

    public var usesShots: Bool { isHighlights || slowing == .aroundShots }

    /// What to play of the video and how fast. `nil` when all of it is played as it is.
    public func timeMap(for shown: ClosedRange<Double>, moments: [Moment]) -> TimeMap? {
        let times = moments.filter { !leftOut.contains($0.id) }.map(\.seconds).sorted()
        var kept = [shown]
        if isHighlights {
            kept = Self.around(times, secondsBefore, secondsAfter, inside: shown)
            // Without a shot there is nothing to choose from, and no video helps nobody.
            if kept.isEmpty { kept = [shown] }
        }
        let slow: [ClosedRange<Double>] = switch slowing {
        case .never: []
        case .aroundShots: Self.around(times, slowBefore, slowAfter, inside: shown)
        case .part: [Self.common(slowPart(in: shown, moments: moments), shown)].compactMap(\.self)
        }
        let speed = speed.isFinite ? min(max(speed, 0.05), 1) : 1
        let segments = kept.flatMap { part in Self.split(part, slow: slow, speed: speed) }
        guard segments != [TimeMap.Segment(source: shown, speed: 1)] else { return nil }
        return try? TimeMap(segments: segments)
    }

    /// The part in slow motion. Around the first shot until it is chosen, as all of a long video would become hours.
    public func slowPart(in shown: ClosedRange<Double>, moments: [Moment]) -> ClosedRange<Double> {
        if let part { return part }
        let first = moments.map(\.seconds).filter(shown.contains).min() ?? shown.lowerBound
        let start = max(first - 0.5, shown.lowerBound)
        return start...min(start + 1.5, shown.upperBound)
    }

    /// Shorter than any picture.
    private static let shortest = 0.001

    /// Around every time, with those that meet put together.
    private static func around(
        _ times: [Double], _ before: Double, _ after: Double, inside shown: ClosedRange<Double>
    ) -> [ClosedRange<Double>] {
        func usable(_ seconds: Double) -> Double {
            seconds.isFinite ? min(max(seconds, distances.lowerBound), distances.upperBound) : 1
        }
        return times.reduce(into: []) { ranges, time in
            guard let next = common(time - usable(before)...time + usable(after), shown) else { return }
            if let last = ranges.last, next.lowerBound <= last.upperBound + shortest {
                ranges[ranges.count - 1] = last.lowerBound...max(last.upperBound, next.upperBound)
            } else {
                ranges.append(next)
            }
        }
    }

    private static func common(_ one: ClosedRange<Double>, _ other: ClosedRange<Double>) -> ClosedRange<Double>? {
        let start = max(one.lowerBound, other.lowerBound), end = min(one.upperBound, other.upperBound)
        return end - start > shortest ? start...end : nil
    }

    private static func split(_ part: ClosedRange<Double>, slow: [ClosedRange<Double>], speed: Double) -> [TimeMap.Segment] {
        var segments: [TimeMap.Segment] = [], reached = part.lowerBound
        for slow in slow.compactMap({ common($0, part) }) {
            if slow.lowerBound - reached > shortest { segments.append(.init(source: reached...slow.lowerBound, speed: 1)) }
            segments.append(.init(source: slow, speed: speed))
            reached = slow.upperBound
        }
        if part.upperBound - reached > shortest { segments.append(.init(source: reached...part.upperBound, speed: 1)) }
        return segments
    }
}

extension SessionDocument {
    /// The shortest clip a trim can leave.
    private static let shortestTrim = 0.5
    /// Enough to see the shooter get ready, and what happens after the last shot.
    private static let secondsAroundRun = 2.0

    /// - Parameters:
    ///   - seconds: on the asset timeline.
    ///   - duration: length of the whole recording.
    public mutating func trimStart(at seconds: Double, duration: Double) {
        var end = trim?.upperBound ?? duration
        // The chosen place counts. An old end that is in the way gives in.
        if seconds > end - Self.shortestTrim { end = duration }
        setTrim(from: min(seconds, end - Self.shortestTrim), to: end, duration: duration)
    }

    public mutating func trimEnd(at seconds: Double, duration: Double) {
        var start = trim?.lowerBound ?? 0
        if seconds < start + Self.shortestTrim { start = 0 }
        setTrim(from: start, to: max(seconds, start + Self.shortestTrim), duration: duration)
    }

    public enum TrimHandle: Hashable, Sendable { case start, end }

    /// What is shown when a handle is dragged somewhere. It stops before the other handle.
    public func trimRange(moving handle: TrimHandle, to seconds: Double, duration: Double) -> ClosedRange<Double> {
        let current = trim ?? 0...max(duration, 0)
        guard seconds.isFinite, duration >= Self.shortestTrim else { return current }
        switch handle {
        case .start: return min(max(seconds, 0), max(current.upperBound - Self.shortestTrim, 0))...current.upperBound
        case .end: return current.lowerBound...max(min(seconds, duration), current.lowerBound + Self.shortestTrim)
        }
    }

    public mutating func setTrim(_ range: ClosedRange<Double>, duration: Double) {
        setTrim(from: range.lowerBound, to: range.upperBound, duration: duration)
    }

    /// From just before the beep to just after the last shot. `nil` when there is no run to go by.
    public func runRange(duration: Double) -> ClosedRange<Double>? {
        guard let audio, let beep = markers.beep, let last = markers.shots.last, last.marker.position > beep.position else {
            return nil
        }
        let start = max(0, audio.assetSeconds(of: beep.position) - Self.secondsAroundRun)
        let end = min(duration, audio.assetSeconds(of: last.marker.position) + Self.secondsAroundRun)
        return start < end ? start...end : nil
    }

    private mutating func setTrim(from start: Double, to end: Double, duration: Double) {
        guard start.isFinite, end.isFinite, duration >= Self.shortestTrim else { return }
        let start = max(0, start), end = min(end, duration)
        // Adding and taking away the shortest length can end up a hair below it.
        guard end - start >= Self.shortestTrim - 0.000_001 else { return }
        // All of it is the same as no trim.
        trim = start == 0 && end == duration ? nil : start...end
    }
}

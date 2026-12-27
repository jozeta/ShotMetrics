extension SessionDocument {
    /// The shortest clip a trim can leave.
    private static let shortestTrim = 0.5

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

    private mutating func setTrim(from start: Double, to end: Double, duration: Double) {
        guard start.isFinite, end.isFinite, duration >= Self.shortestTrim else { return }
        let start = max(0, start), end = min(end, duration)
        guard end - start >= Self.shortestTrim else { return }
        // All of it is the same as no trim.
        trim = start == 0 && end == duration ? nil : start...end
    }
}

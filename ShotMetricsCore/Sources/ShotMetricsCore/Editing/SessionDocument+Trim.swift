extension SessionDocument {
    /// The shortest clip a trim can leave.
    private static let shortestTrim = 0.5

    /// - Parameters:
    ///   - seconds: on the asset timeline.
    ///   - duration: length of the whole recording.
    public mutating func trimStart(at seconds: Double, duration: Double) {
        let end = trim?.upperBound ?? duration
        setTrim(from: min(seconds, end - Self.shortestTrim), to: end, duration: duration)
    }

    public mutating func trimEnd(at seconds: Double, duration: Double) {
        let start = trim?.lowerBound ?? 0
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

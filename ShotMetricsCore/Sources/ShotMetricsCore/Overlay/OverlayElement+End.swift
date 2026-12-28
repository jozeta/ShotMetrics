/// When what belongs to the end of a run is shown.
extension OverlayElement {
    /// At least this much of it is seen, wherever the user has put it.
    public static let leastSeconds = 0.5
    /// Enough to read it before the video ends.
    private static let readingSeconds = 2.0

    /// Has a time of its own after the last shot. A hit factor that was saved to be shown briefly still is.
    public var isAtTheEnd: Bool {
        if kind == .hitFactor, case .afterShot = showing { return false }
        return kind.comesAtTheEnd
    }

    /// Whether the user can choose another time for it, and how long it is shown.
    public var hasChosenTime: Bool { isAtTheEnd && kind != .summary }

    /// In the recording. Without an end it stays until the video ends. `nil` when there is nothing to come after.
    func timeAtTheEnd(in run: OverlayRun) -> (start: Double, end: Double?)? {
        guard hasChosenTime else { return startAfterRun(run).map { ($0, nil) } }
        let chosen = startSeconds.map { start in min(start, run.endSeconds.map { $0 - Self.leastSeconds } ?? start) }
        guard let wanted = chosen ?? startAfterRun(run) else { return nil }
        let start = run.nextShown(from: wanted)
        return (start, shownSeconds.map { run.place($0, after: start) })
    }

    private func startAfterRun(_ run: OverlayRun) -> Double? {
        // A shooter can be disqualified without a shot that has a time.
        let nothing = kind == .disqualified
            ? [run.lastMarkSeconds, run.beepSeconds].compactMap(\.self).max() ?? max(0, (run.endSeconds ?? 0) - 3) : nil
        guard let last = run.shots.last?.seconds ?? nothing else { return nil }
        guard let end = run.endSeconds else { return last + endDelay }
        // A video that ends soon would otherwise be over before it came.
        return max(last, min(last + endDelay, end - Self.readingSeconds))
    }
}

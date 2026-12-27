import Foundation

/// Writes the texts of an overlay. `nil` where there is nothing to say yet.
struct OverlayTextMaker {
    /// As wide as a digit, so that a number keeps its place when it gets longer.
    private static let blankDigit: Character = "\u{2007}"

    let run: OverlayRun
    let seconds: Double
    let colours: OverlayTemplate.ScoreColours

    private var fired: ArraySlice<OverlayRun.TimedShot> { run.fired(at: seconds) }
    private var isOver: Bool { !run.shots.isEmpty && fired.count == run.shots.count }

    func lines(for element: OverlayElement) -> [OverlayScene.Line]? {
        if element.kind == .splitList { return splitList(maximumLines: element.maximumLines) }
        return (runPieces(for: element.kind) ?? namePieces(for: element)).map { [OverlayScene.Line(pieces: $0)] }
    }

    /// What changes during the run.
    private func runPieces(for kind: OverlayElement.Kind) -> [OverlayScene.Piece]? {
        switch kind {
        case .clock: plain(clock)
        case .shotNumber: plain(fired.last.map { "\($0.number)" })
        case .split: plain(fired.last.map { text($0.split) })
        case .firstShot: plain(fired.first.map { text($0.time) })
        case .lastScore: fired.last?.score.map { [piece(for: $0)] }
        case .points: plain(points)
        case .hitCounts: hitCounts
        case .hitFactor: plain(hitFactor)
        default: nil
        }
    }

    /// What is the same all the way through.
    private func namePieces(for element: OverlayElement) -> [OverlayScene.Piece]? {
        switch element.kind {
        case .powerFactor: plain(power)
        case .shooter: plain(run.names.shooter)
        case .division: plain(run.division?.rawValue)
        case .drill: plain(run.names.drill)
        case .date: plain(run.names.date)
        case .text: plain(element.text)
        default: nil
        }
    }

    private func plain(_ text: String?) -> [OverlayScene.Piece]? {
        guard let text, !text.allSatisfy(\.isWhitespace) else { return nil }
        return [OverlayScene.Piece(text: text, colour: nil)]
    }

    private func text(_ time: DisplayTime) -> String {
        time.text(decimalSeparator: run.decimalSeparator)
    }

    private func padded(_ text: String, to length: Int) -> String {
        String(repeating: Self.blankDigit, count: max(0, length - text.count)) + text
    }

    // MARK: Times

    private var clock: String? {
        guard let beep = run.beepSeconds else { return nil }
        guard let last = run.shots.last else {
            // Nothing to stop at, so it runs on.
            return text(DisplayTime(hundredths: max(0, hundredths(seconds - beep))))
        }
        // Stops on exactly the time in the list, whatever the frame rate is.
        let shown = isOver ? last.time : min(last.time, DisplayTime(hundredths: max(0, hundredths(seconds - beep))))
        return padded(text(shown), to: text(last.time).count)
    }

    private func hundredths(_ seconds: Double) -> Int {
        Int(exactly: (seconds * 100).rounded()) ?? 0
    }

    private func splitList(maximumLines: Int) -> [OverlayScene.Line]? {
        guard !run.shots.isEmpty else { return nil }
        let rows = min(run.shots.count, max(1, maximumLines))
        let numberLength = "\(run.shots.count)".count
        let splitLength = run.shots.map { text($0.split).count }.max() ?? 0
        var lines = fired.suffix(rows).map { shot in
            var pieces = [OverlayScene.Piece(
                text: "\(padded("\(shot.number)", to: numberLength))  \(padded(text(shot.split), to: splitLength))", colour: nil
            )]
            if let score = shot.score {
                pieces += [OverlayScene.Piece(text: "  ", colour: nil), piece(for: score)]
            }
            return OverlayScene.Line(pieces: pieces)
        }
        // Empty rows keep the box the same height from the first shot to the last.
        lines += Array(repeating: OverlayScene.Line(pieces: []), count: rows - lines.count)
        return lines
    }

    // MARK: Scores

    private func piece(for score: ShotScore) -> OverlayScene.Piece {
        OverlayScene.Piece(text: score.letters, colour: colours.colour(of: score))
    }

    private var hasScores: Bool { run.shots.contains { $0.score != nil } }

    private var points: String? {
        guard hasScores else { return nil }
        // Penalties without a shot belong to no moment, so they are taken off at the end.
        if isOver { return "\(run.summary.totalPoints)" }
        return "\(max(0, fired.compactMap { $0.score?.points(at: run.powerLevel) }.reduce(0, +)))"
    }

    private var hitCounts: [OverlayScene.Piece]? {
        guard hasScores else { return nil }
        let kinds: [ShotScore] = [.alpha, .charlie, .delta, .miss]
        return kinds.enumerated().map { index, kind in
            let count = isOver ? run.summary.count(of: kind) : fired.filter { $0.score == kind }.count
            return OverlayScene.Piece(text: "\(index == 0 ? "" : "  ")\(kind.letters) \(count)", colour: colours.colour(of: kind))
        }
    }

    private var hitFactor: String? {
        guard isOver, run.summary.isComplete, let factor = run.summary.hitFactor else { return nil }
        let number = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), factor)
        return "HF " + number.replacing(".", with: run.decimalSeparator)
    }

    private var power: String {
        let level = run.powerLevel == .major ? "Major" : "Minor"
        return run.powerFactor.map { "PF \($0) \(level)" } ?? level
    }
}

extension ShotScore {
    /// As on the score sheet. The same in every language.
    public var letters: String {
        switch self {
        case .alpha: "A"
        case .charlie: "C"
        case .delta: "D"
        case .miss: "M"
        case .noShoot: "NS"
        case .steel: "ST"
        case .extra: "+"
        }
    }
}

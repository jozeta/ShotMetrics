import Foundation

/// Writes the texts of an overlay. `nil` where there is nothing to say yet.
struct OverlayTextMaker {
    let run: OverlayRun
    let seconds: Double
    let colours: OverlayTemplate.ScoreColours
    let showsScores: Bool
    /// What the text is written on.
    let background: OverlayColour

    private var fired: ArraySlice<OverlayRun.TimedShot> { run.fired(at: seconds) }
    private var isOver: Bool { !run.shots.isEmpty && fired.count == run.shots.count }

    func lines(for element: OverlayElement) -> [OverlayScene.Line]? {
        if element.kind == .splitList { return splitList(maximumLines: element.maximumLines) }
        if element.kind == .text { return textLines(element.text) }
        return (runPieces(for: element.kind) ?? namePieces(for: element)).map { [OverlayScene.Line(pieces: $0)] }
    }

    /// What changes during the run.
    private func runPieces(for kind: OverlayElement.Kind) -> [OverlayScene.Piece]? {
        switch kind {
        case .clock: clock
        case .shotNumber: plain(fired.last.map { "\($0.number)" })
        case .split: fired.last.map { [OverlayScene.Piece(text: text($0.split), colour: nil)] + scorePieces(for: $0) }
        case .firstShot: plain(fired.first.map { text($0.time) })
        case .lastScore: showsScores ? fired.last?.score.map { [piece(for: $0)] } : nil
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
        default: nil
        }
    }

    /// Written by the user, with line breaks where they want them.
    private func textLines(_ text: String) -> [OverlayScene.Line]? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            // An empty line keeps its height.
            OverlayScene.Line(pieces: [OverlayScene.Piece(text: line.isEmpty ? " " : String(line), colour: nil)])
        }
    }

    private func plain(_ text: String?) -> [OverlayScene.Piece]? {
        guard let text, !text.allSatisfy(\.isWhitespace) else { return nil }
        return [OverlayScene.Piece(text: text, colour: nil)]
    }

    private func text(_ time: DisplayTime) -> String {
        time.text(decimalSeparator: run.decimalSeparator)
    }

    /// Hidden digits in front, so that a number keeps its place when it gets longer.
    private func padded(_ text: String, to length: Int) -> [OverlayScene.Piece] {
        let missing = length - text.count
        let number = OverlayScene.Piece(text: text, colour: nil)
        guard missing > 0 else { return [number] }
        return [OverlayScene.Piece(text: String(repeating: "0", count: missing), colour: nil, isHidden: true), number]
    }

    // MARK: Times

    private var clock: [OverlayScene.Piece]? {
        guard let beep = run.beepSeconds else { return nil }
        guard let last = run.shots.last else {
            // Nothing to stop at, so it runs on.
            return plain(text(DisplayTime(hundredths: max(0, hundredths(seconds - beep)))))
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
        func pieces(for shot: OverlayRun.TimedShot) -> [OverlayScene.Piece] {
            let gap = OverlayScene.Piece(text: "  ", colour: nil)
            return padded("\(shot.number)", to: numberLength) + [gap] + padded(text(shot.split), to: splitLength) + scorePieces(for: shot)
        }
        let shown = fired.suffix(rows).map(pieces)
        // The coming shots keep their places from the start, so that the box doesn't grow.
        let coming = run.shots.dropFirst(fired.count).prefix(rows - shown.count).map { shot in
            pieces(for: shot).map { OverlayScene.Piece(text: $0.text, colour: nil, isHidden: true) }
        }
        return (shown + coming).map(OverlayScene.Line.init)
    }

    // MARK: Scores

    private func piece(for score: ShotScore) -> OverlayScene.Piece {
        OverlayScene.Piece(text: score.letters, colour: readableColour(of: score))
    }

    /// What follows the time of a shot. Nothing at all without a score.
    private func scorePieces(for shot: OverlayRun.TimedShot) -> [OverlayScene.Piece] {
        guard showsScores, let score = shot.score else { return [] }
        return [OverlayScene.Piece(text: "  ", colour: nil), piece(for: score)]
    }

    /// `nil`, which is the colour of the text, where the score's own would disappear into the box.
    private func readableColour(of score: ShotScore) -> OverlayColour? {
        colours.colour(of: score).flatMap { $0.isReadable(on: background) ? $0 : nil }
    }

    private var hasScores: Bool { run.shots.contains { $0.score != nil } }

    private var points: String? {
        guard hasScores else { return nil }
        // Penalties without a shot belong to no moment, so they are taken off at the end.
        if isOver { return "\(run.summary.totalPoints) p" }
        return "\(max(0, fired.compactMap { $0.score?.points(at: run.powerLevel) }.reduce(0, +))) p"
    }

    private var hitCounts: [OverlayScene.Piece]? {
        guard hasScores else { return nil }
        let kinds: [ShotScore] = [.alpha, .charlie, .delta, .miss]
        return kinds.enumerated().map { index, kind in
            let count = isOver ? run.summary.count(of: kind) : fired.filter { $0.score == kind }.count
            return OverlayScene.Piece(text: "\(index == 0 ? "" : "  ")\(kind.letters) \(count)", colour: readableColour(of: kind))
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

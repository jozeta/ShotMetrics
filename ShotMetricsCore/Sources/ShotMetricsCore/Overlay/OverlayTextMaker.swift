import Foundation

/// Writes the texts of an overlay. `nil` where there is nothing to say yet.
struct OverlayTextMaker {
    let run: OverlayRun
    let seconds: Double
    let colours: OverlayTemplate.ScoreColours
    let showsScores: Bool
    /// What the text is written on.
    let background: OverlayColour
    /// `nil` when there is only one run.
    let comparison: Comparison?

    struct Comparison {
        let side: RunSide
        /// `nil` until both have fired the same shot.
        let lead: Lead?
    }

    private var fired: ArraySlice<OverlayRun.TimedShot> { run.fired(at: seconds) }
    private var isOver: Bool { !run.shots.isEmpty && fired.count == run.shots.count }

    func lines(for element: OverlayElement) -> [OverlayScene.Line]? {
        if element.kind == .splitList { return shotList(element) }
        if [.facts, .summary].contains(element.kind) {
            return facts(element.facts, leavesOutMissing: element.kind == .summary)
        }
        if element.kind == .countdown {
            return run.beepSeconds.flatMap { Self.countdown(to: $0, from: seconds, length: element.countdownSeconds) }
                .map { [OverlayScene.Line(pieces: [OverlayScene.Piece(text: "\($0)", colour: nil)])] }
        }
        if [.text, .tag].contains(element.kind) { return textLines(element.text) }
        guard let pieces = runPieces(for: element.kind) ?? namePieces(for: element) else { return nil }
        let label = element.hasLabel ? element.kind.label.map { OverlayScene.Piece(text: $0 + ": ", colour: nil, role: .label) } : nil
        return [OverlayScene.Line(pieces: (label.map { [$0] } ?? []) + pieces)]
    }

    /// Whole seconds left, as a person would count. `nil` when it is too early, and from the beep on.
    static func countdown(to beep: Double, from seconds: Double, length: Int) -> Int? {
        let left = beep - seconds
        guard left > 0, left <= Double(length) else { return nil }
        return Int(left.rounded(.up))
    }

    /// What changes during the run.
    private func runPieces(for kind: OverlayElement.Kind) -> [OverlayScene.Piece]? {
        switch kind {
        case .clock: clock
        case .shotNumber: plain(fired.last.map { "\($0.number)" })
        case .split: fired.last.map { [OverlayScene.Piece(text: text($0.split), colour: nil)] + scorePieces(for: $0) }
        case .firstShot: plain(fired.first.map { text($0.time) })
        case .lastScore: fired.last?.score.map { [piece(for: $0)] }
        case .points: plain(points)
        case .hitCounts: hitCounts
        case .hitFactor: plain(hitFactor)
        case .lead: lead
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
        case .runName: comparison.map { plain(run.names.label.isEmpty ? $0.side.letter : "\($0.side.letter)  \(run.names.label)") } ?? nil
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

    /// The arrow tells who is ahead also without colours.
    private var lead: [OverlayScene.Piece]? {
        guard let comparison, let lead = comparison.lead else { return nil }
        guard let leader = lead.side else { return plain("= " + text(lead.time)) }
        let isAhead = leader == comparison.side
        let colour = isAhead && OverlayColour.lime.isReadable(on: background) ? OverlayColour.lime : nil
        return [OverlayScene.Piece(text: (isAhead ? "▲ " : "▼ ") + text(lead.time), colour: colour)]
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

    /// The rows keep their places from the start, so that nothing moves when they are filled.
    private func shotList(_ element: OverlayElement) -> [OverlayScene.Line]? {
        let hasScores = showsScores && run.shots.contains { $0.score != nil }
        guard !run.shots.isEmpty, !element.columns.isEmpty || hasScores else { return nil }
        let rows = min(run.shots.count, max(1, element.maximumLines)), latest = fired.suffix(rows)
        func hidden(_ shot: OverlayRun.TimedShot) -> OverlayScene.Line {
            OverlayScene.Line(pieces: row(shot, element).map { piece in
                OverlayScene.Piece(text: piece.text, colour: nil, isHidden: true, role: piece.role)
            })
        }
        guard element.isFeed else {
            return latest.map { OverlayScene.Line(pieces: row($0, element)) }
                + run.shots.dropFirst(fired.count).prefix(rows - latest.count).map(hidden)
        }
        // The newest on top, and older ones fading.
        return latest.reversed().enumerated().map { index, shot in
            OverlayScene.Line(pieces: row(shot, element), opacity: max(0.5, 1 - 0.14 * Double(index)))
        } + run.shots.suffix(rows - latest.count).map(hidden)
    }

    private func row(_ shot: OverlayRun.TimedShot, _ element: OverlayElement) -> [OverlayScene.Piece] {
        let gap = OverlayScene.Piece(text: "  ", colour: nil)
        let chosen = OverlayListColumn.allCases.filter(element.columns.contains)
        let cells = chosen.map { cell($0, of: shot, isFeed: element.isFeed) }.joined(separator: [gap])
        // The score brings a gap of its own.
        return Array(cells) + scoreColumn(for: shot).dropFirst(chosen.isEmpty ? 1 : 0)
    }

    private func cell(_ column: OverlayListColumn, of shot: OverlayRun.TimedShot, isFeed: Bool) -> [OverlayScene.Piece] {
        // In the feed the split is what stands out.
        let role = isFeed ? OverlayPieceRole.label : .plain
        func room(_ text: String, _ length: Int) -> [OverlayScene.Piece] {
            padded(text, to: length).map { OverlayScene.Piece(text: $0.text, colour: nil, isHidden: $0.isHidden, role: role) }
        }
        switch column {
        case .shot:
            let word = isFeed ? [OverlayScene.Piece(text: "Shot ", colour: nil, role: role)] : []
            return word + room("\(shot.number)", "\(run.shots.count)".count)
        case .time:
            return room(text(shot.time), run.shots.map { text($0.time).count }.max() ?? 0)
        case .split:
            let length = run.shots.map { text($0.split).count }.max() ?? 0
            guard isFeed else { return padded(text(shot.split), to: length) }
            // The first shot has a time but nothing to be compared with.
            let isFirst = shot.number == 1
            let isBest = !isFirst && shot.split == bestSplit(of: fired) && OverlayColour.lime.isReadable(on: background)
            return padded("+" + text(shot.split), to: length + 1).map { piece in
                OverlayScene.Piece(text: piece.text, colour: isBest ? .lime : nil, isHidden: piece.isHidden || isFirst)
            }
        }
    }

    /// The time to the first shot is no split.
    private func splits(of shots: ArraySlice<OverlayRun.TimedShot>) -> [DisplayTime] {
        shots.filter { $0.number > 1 }.map(\.split)
    }

    private func bestSplit(of shots: ArraySlice<OverlayRun.TimedShot>) -> DisplayTime? {
        splits(of: shots).min()
    }

    /// - Parameter leavesOutMissing: otherwise what isn't known yet is written as zero, so that the box doesn't grow.
    private func facts(_ facts: [OverlayFact], leavesOutMissing: Bool) -> [OverlayScene.Line]? {
        guard run.beepSeconds != nil, !run.shots.isEmpty, !facts.isEmpty else { return nil }
        return OverlayFact.allCases.filter(facts.contains).compactMap { fact in
            let value = fact == .shots ? "\(fired.count)" : time(of: fact).map(text)
            guard value != nil || !leavesOutMissing else { return nil }
            return OverlayScene.Line(pieces: [
                OverlayScene.Piece(text: fact.label + ": ", colour: nil, role: .label),
                OverlayScene.Piece(text: value ?? text(DisplayTime(hundredths: 0)), colour: nil)
            ])
        }
    }

    private func time(of fact: OverlayFact) -> DisplayTime? {
        let splits = splits(of: fired)
        return switch fact {
        case .shots: nil
        case .total: fired.last?.time
        case .firstShot: fired.first?.time
        case .bestSplit: splits.min()
        case .slowestSplit: splits.max()
        case .averageSplit: .average(of: splits)
        }
    }

    // MARK: Scores

    private func piece(for score: ShotScore) -> OverlayScene.Piece {
        OverlayScene.Piece(text: score.letters, colour: readableColour(of: score), role: .score)
    }

    /// What follows the time of a shot. Nothing at all without a score.
    private func scorePieces(for shot: OverlayRun.TimedShot) -> [OverlayScene.Piece] {
        guard showsScores, let score = shot.score else { return [] }
        return [OverlayScene.Piece(text: "  ", colour: nil), piece(for: score)]
    }

    /// Keeps the place of a score that isn't set, when others are.
    private func scoreColumn(for shot: OverlayRun.TimedShot) -> [OverlayScene.Piece] {
        guard showsScores, shot.score == nil, run.shots.contains(where: { $0.score != nil }) else { return scorePieces(for: shot) }
        return [
            OverlayScene.Piece(text: "  ", colour: nil),
            OverlayScene.Piece(text: ShotScore.alpha.letters, colour: nil, isHidden: true, role: .score)
        ]
    }

    /// `nil`, which is the colour of the text, where the score's own would disappear into the box.
    private func readableColour(of score: ShotScore) -> OverlayColour? {
        colours.colour(of: score).flatMap { $0.isReadable(on: background) ? $0 : nil }
    }

    /// Hits on the targets aren't known until the run is over.
    private var hasScores: Bool { run.isScoredOnTargets ? isOver : run.shots.contains { $0.score != nil } }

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

extension OverlayFact {
    /// As written in the video.
    public var label: String {
        switch self {
        case .total: "Total"
        case .shots: "Shots"
        case .bestSplit: "Best split"
        case .averageSplit: "Average split"
        case .slowestSplit: "Slowest split"
        case .firstShot: "First shot"
        }
    }
}

extension OverlayElement.Kind {
    /// What the number is, in the video. In English, like the rest of the app.
    public var label: String? {
        switch self {
        case .clock: "Time"
        case .shotNumber: "Shots"
        case .split: "Split"
        case .firstShot: "First shot"
        default: nil
        }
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

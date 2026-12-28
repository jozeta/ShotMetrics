import Foundation

extension OverlayTextMaker {
    /// The rows around the number are this much smaller.
    private static let smallSize = 0.42

    /// `nil` until every shot has a score, because a hit factor without some of them would be wrong.
    func hitFactor(_ element: OverlayElement) -> [OverlayScene.Line]? {
        guard isOver || element.isAtTheEnd, run.summary.isComplete, let factor = run.summary.hitFactor else { return nil }
        let look = element.resultLook, final = number(factor, look)
        let part = look.countsUp ? counted(of: element) : 1
        // The digits that are still to come keep their room, so that the number stands still.
        let digits = part < 1 ? padded(number(factor * part, look), to: final.count) : [OverlayScene.Piece(text: final, colour: nil)]
        let label = look.label == .short ? [OverlayScene.Piece(text: "HF ", colour: nil)] : []
        var rows = [OverlayScene.Line(pieces: label + digits)]
        if look.label == .above { rows.insert(small("Hit factor"), at: 0) }
        if look.hasPoints, let total = run.total { rows.append(small("\(run.summary.totalPoints) points in \(text(total)) s")) }
        if look.hasHits, let hits = hitCounts(ofAll: true) { rows.append(OverlayScene.Line(pieces: hits, size: Self.smallSize)) }
        return rows
    }

    private func small(_ text: String) -> OverlayScene.Line {
        OverlayScene.Line(pieces: [OverlayScene.Piece(text: text, colour: nil)], size: Self.smallSize)
    }

    private func number(_ factor: Double, _ look: OverlayResultLook) -> String {
        String(format: look.hasTwoDecimals ? "%.2f" : "%.4f", locale: Locale(identifier: "en_US_POSIX"), factor)
            .replacing(".", with: run.decimalSeparator)
    }

    /// From 0 to 1, fast at first and slower towards the result. It takes a second, or less when the video or the element ends soon, so
    /// that the result is always there to read.
    private func counted(of element: OverlayElement) -> Double {
        var time = element.isAtTheEnd ? element.timeAtTheEnd(in: run) : nil
        if case .afterShot(let shown) = element.showing, !element.isAtTheEnd, let last = run.shots.last {
            time = (last.seconds, last.seconds + shown)
        }
        guard let (start, goes) = time else { return 1 }
        let room = [run.endSeconds, goes].compactMap(\.self).min().map { min(1, run.shownLength(from: start, to: $0) - 0.5) } ?? 1
        guard room >= 0.3 else { return 1 }
        return 1 - pow(1 - min(max((seconds - start) / room, 0), 1), 3)
    }
}

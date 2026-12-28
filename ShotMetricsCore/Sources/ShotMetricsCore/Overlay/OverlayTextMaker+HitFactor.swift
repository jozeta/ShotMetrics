import Foundation

extension OverlayTextMaker {
    /// The rows around the number are this much smaller.
    private static let smallSize = 0.42

    /// `nil` until every shot has a score, because a hit factor without some of them would be wrong.
    func hitFactor(_ element: OverlayElement) -> [OverlayScene.Line]? {
        guard isOver, run.summary.isComplete, let factor = run.summary.hitFactor, let last = run.shots.last else { return nil }
        let look = element.resultLook, final = number(factor, look)
        let start = last.seconds + (element.isAtTheEnd ? element.endDelay : 0)
        let part = look.countsUp ? Self.counted(after: seconds - start, over: countingSeconds(of: element, from: start)) : 1
        // The digits that are still to come keep their room, so that the number stands still.
        let digits = part < 1 ? padded(number(factor * part, look), to: final.count) : [OverlayScene.Piece(text: final, colour: nil)]
        let label = look.label == .short ? [OverlayScene.Piece(text: "HF ", colour: nil)] : []
        var rows = [OverlayScene.Line(pieces: label + digits)]
        if look.label == .above { rows.insert(small("Hit factor"), at: 0) }
        if look.hasPoints, let total = run.total { rows.append(small("\(run.summary.totalPoints) points in \(text(total)) s")) }
        if look.hasHits, let hitCounts { rows.append(OverlayScene.Line(pieces: hitCounts, size: Self.smallSize)) }
        return rows
    }

    private func small(_ text: String) -> OverlayScene.Line {
        OverlayScene.Line(pieces: [OverlayScene.Piece(text: text, colour: nil)], size: Self.smallSize)
    }

    private func number(_ factor: Double, _ look: OverlayResultLook) -> String {
        String(format: look.hasTwoDecimals ? "%.2f" : "%.4f", locale: Locale(identifier: "en_US_POSIX"), factor)
            .replacing(".", with: run.decimalSeparator)
    }

    /// A second, or less in a video that ends soon. The result is always there to read before that. 0 is not to count at all.
    private func countingSeconds(of element: OverlayElement, from start: Double) -> Double {
        var goes: Double?
        if case .afterShot(let seconds) = element.showing, !element.isAtTheEnd { goes = start + seconds }
        guard let end = [run.endSeconds, goes].compactMap(\.self).min() else { return 1 }
        let room = min(1, end - start - 0.5)
        return room < 0.3 ? 0 : room
    }

    /// Fast at first and slower towards the result. From 0 to 1.
    private static func counted(after seconds: Double, over length: Double) -> Double {
        length > 0 ? 1 - pow(1 - min(max(seconds / length, 0), 1), 3) : 1
    }
}

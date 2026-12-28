import CoreGraphics
import Foundation
import ShotMetricsCore

/// Writing on the video. A tap writes, a tap on a text changes it, and a text can be dragged to another place.
extension CommentsModel {
    struct Draft: Equatable {
        /// A text that is there already.
        var changing: Sketch?
        let place: Sketch.Point
        let start: Double
        var text = "" {
            // A huge paste by mistake is never laid out, which would stop the app for a while.
            didSet { if text.utf8.count > Sketch.longestText { text = String(text.prefix(Sketch.longestText)) } }
        }
    }

    /// The one on top, of those that are shown now.
    ///
    /// - Parameter size: of the video on the screen.
    func text(at point: CGPoint, in size: CGSize) -> Sketch? {
        let picture = CGRect(origin: .zero, size: size)
        // A short text is smaller than a finger.
        return editor.document.sketches?.last {
            $0.shape == .text && $0.isShown(at: playback.seconds) && $0.textBox(in: picture).insetBy(dx: -12, dy: -12).contains(point)
        }
    }

    /// Those that VoiceOver can offer to change.
    var shownTexts: [Sketch] {
        (editor.document.sketches ?? []).filter { $0.shape == .text && $0.isShown(at: playback.seconds) }
    }

    func tapText(at point: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        startWriting(at: Sketch.Point(x: point.x / size.width, y: point.y / size.height), changing: text(at: point, in: size))
    }

    /// - Parameter old: `nil` to write a new one.
    func startWriting(at place: Sketch.Point, changing old: Sketch?) {
        draft = Draft(changing: old, place: place, start: moment, text: old?.text ?? "")
        // The text belongs to this picture. Somebody who speaks goes on, because pausing would end that.
        if speakingFrom == nil { playback.pause() }
    }

    func saveDraft() {
        guard let draft else { return }
        self.draft = nil
        if var text = draft.changing {
            if text.write(draft.text) { editor.replaceSketch(text) }
        } else if let text = Sketch(text: draft.text, colour: colour, start: draft.start, at: draft.place) {
            editor.addSketch(text)
        }
    }

    /// Does nothing when the finger came down beside the texts.
    func dragText(from start: CGPoint, to end: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0, var moved = drawing ?? text(at: start, in: size) else { return }
        // From where it was seen, which is not its middle when that is close to an edge.
        let old = editor.document.sketches?.first { $0.id == moved.id } ?? moved
        let box = old.textBox(in: CGRect(origin: .zero, size: size))
        let middle = CGPoint(x: box.midX + end.x - start.x, y: box.midY + end.y - start.y)
        moved.move(to: Sketch.Point(x: middle.x / size.width, y: middle.y / size.height))
        drawing = moved
    }
}

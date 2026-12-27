import Foundation

/// Everything to draw on one frame. A pure function of the time in the recording, the run and the template, which is
/// why the preview and the exported video can't differ.
public struct OverlayScene: Hashable, Sendable {
    public struct Piece: Hashable, Sendable {
        public let text: String
        /// `nil` uses the colour of the element.
        public let colour: OverlayColour?
        /// Takes up room without being drawn, so that boxes and numbers don't move when more is shown.
        public var isHidden = false
    }

    public struct Line: Hashable, Sendable {
        public let pieces: [Piece]
    }

    public enum Content: Hashable, Sendable {
        case text([Line])
        case image(UUID)
    }

    public struct Item: Hashable, Sendable {
        public let elementID: UUID
        public let content: Content
        public let placement: OverlayPlacement
        public let style: OverlayStyle
        public let opacity: Double
        /// Grows and shrinks around the middle during an animation.
        public let scale: Double
    }

    /// Later ones are on top.
    public let items: [Item]

    /// - Parameter seconds: where in the original recording, whatever the playback speed is.
    public init(at seconds: Double, run: OverlayRun, template: OverlayTemplate, aspect: OverlayAspect) {
        items = template.elements.compactMap { element in
            guard !element.isHidden,
                  let look = Self.look(of: element, at: seconds, run: run),
                  let content = Self.content(of: element, at: seconds, run: run, template: template)
            else { return nil }
            return Item(
                elementID: element.id, content: content, placement: element.placement(for: aspect), style: element.style,
                opacity: look.opacity * element.style.opacity, scale: look.scale
            )
        }
    }

    // MARK: When

    private static let animationSeconds = 0.18

    private static func look(of element: OverlayElement, at seconds: Double, run: OverlayRun) -> (opacity: Double, scale: Double)? {
        let fired = run.fired(at: seconds), lastShot = fired.last?.seconds
        var start: Double?, end: Double?
        switch element.showing {
        case .always:
            (start, end) = (nil, nil)
        case .fromBeep:
            guard let beep = run.beepSeconds, seconds >= beep else { return nil }
            (start, end) = (beep, nil)
        case .afterShot(let duration):
            guard let lastShot, seconds < lastShot + duration else { return nil }
            (start, end) = (lastShot, lastShot + duration)
            // Still there since the shot before, so it stays instead of coming in again.
            if element.animation == .fade, let before = fired.dropLast().last?.seconds, before + duration > lastShot { start = nil }
        }
        func progress(since start: Double) -> Double {
            min(max((seconds - start) / animationSeconds, 0), 1)
        }
        switch element.animation {
        case .none:
            return (1, 1)
        case .fade:
            let fadeIn = start.map(progress) ?? 1
            let fadeOut = end.map { min(max(($0 - seconds) / animationSeconds, 0), 1) } ?? 1
            return (min(fadeIn, fadeOut), 1)
        case .pop:
            // Something that changes with every shot pops with every shot, also when it is always visible.
            guard let event = element.kind.changesWithShots ? lastShot ?? start : start else { return (1, 1) }
            return (1, 1 + 0.3 * (1 - progress(since: event)))
        }
    }

    // MARK: What

    private static func content(
        of element: OverlayElement, at seconds: Double, run: OverlayRun, template: OverlayTemplate
    ) -> Content? {
        if element.kind == .logo { return element.imageID.map(Content.image) }
        let maker = OverlayTextMaker(
            run: run, seconds: seconds, colours: template.scoreColours, showsScores: template.showsScores,
            background: element.style.background
        )
        return maker.lines(for: element).map(Content.text)
    }
}

extension OverlayElement.Kind {
    var changesWithShots: Bool {
        switch self {
        case .shotNumber, .split, .splitList, .lastScore, .points, .hitCounts: true
        case .clock, .firstShot, .hitFactor, .powerFactor, .shooter, .division, .drill, .date, .text, .logo: false
        }
    }
}

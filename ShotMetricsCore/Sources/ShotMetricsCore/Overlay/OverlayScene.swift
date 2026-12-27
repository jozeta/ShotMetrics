import Foundation

public enum OverlayPieceRole: Hashable, Sendable {
    case plain
    /// Tells what the number after it is, in thinner letters.
    case label
    /// Drawn as a tag.
    case score
}

/// Everything to draw on one frame. A pure function of the time in the recording, the run and the template, which is
/// why the preview and the exported video can't differ.
public struct OverlayScene: Hashable, Sendable {
    public struct Piece: Hashable, Sendable {
        public let text: String
        /// `nil` uses the colour of the element.
        public let colour: OverlayColour?
        /// Takes up room without being drawn, so that boxes and numbers don't move when more is shown.
        public var isHidden = false
        public var role = OverlayPieceRole.plain
    }

    public struct Line: Hashable, Sendable {
        public let pieces: [Piece]
        /// Older shots fade.
        public var opacity = 1.0

        public var isHidden: Bool { pieces.allSatisfy(\.isHidden) }
    }

    public enum Content: Hashable, Sendable {
        case text([Line])
        case image(UUID)
        case icon(OverlayIcon)
    }

    public struct Item: Hashable, Sendable {
        public let elementID: UUID
        public let content: Content
        public let placement: OverlayPlacement
        public let anchor: OverlayStyle.Alignment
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
                elementID: element.id, content: content, placement: element.placement(for: aspect),
                anchor: element.anchor, style: element.style,
                opacity: look.opacity * element.style.opacity, scale: look.scale
            )
        }
    }

    // MARK: When

    private static let animationSeconds = 0.18

    private static func look(of element: OverlayElement, at seconds: Double, run: OverlayRun) -> (opacity: Double, scale: Double)? {
        let fired = run.fired(at: seconds), lastShot = fired.last?.seconds
        if element.kind == .countdown {
            guard let beep = run.beepSeconds,
                  let number = OverlayTextMaker.countdown(to: beep, from: seconds, length: element.countdownSeconds)
            else { return nil }
            // Each number is a new event.
            return animated(element, at: seconds, start: beep - Double(number), end: nil, event: beep - Double(number))
        }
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
        // Something that changes with every shot pops with every shot, also when it is always visible.
        let event = element.kind.changesWithShots ? lastShot ?? start : start
        return animated(element, at: seconds, start: start, end: end, event: event)
    }

    private static func animated(
        _ element: OverlayElement, at seconds: Double, start: Double?, end: Double?, event: Double?
    ) -> (opacity: Double, scale: Double) {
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
            return (1, event.map { 1 + 0.3 * (1 - progress(since: $0)) } ?? 1)
        }
    }

    // MARK: What

    private static func content(
        of element: OverlayElement, at seconds: Double, run: OverlayRun, template: OverlayTemplate
    ) -> Content? {
        if element.kind == .icon { return .icon(element.icon) }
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
        case .countdown, .clock, .facts, .firstShot, .hitFactor: false
        case .powerFactor, .shooter, .division, .drill, .date, .text, .icon, .logo: false
        }
    }
}

import Foundation

public enum OverlayPieceRole: Hashable, Sendable {
    case plain
    /// Tells what the number after it is, in thinner letters.
    case label
    /// Drawn as a tag.
    case score
}

/// How far an element is from its place, towards a side of the picture.
public struct OverlaySlide: Hashable, Sendable {
    public enum Edge: Hashable, Sendable {
        case left, right, top, bottom
    }

    public let edge: Edge
    /// 0 in its place, and 1 just outside the picture.
    public let amount: Double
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
        /// As a part of the width of the frame. `nil` has no limit.
        public let maximumWidth: Double?
        public let opacity: Double
        /// Grows and shrinks around the middle during an animation.
        public let scale: Double
        /// On its way in or out. `nil` when it is in its place.
        public var slide: OverlaySlide?
    }

    /// Later ones are on top.
    public let items: [Item]

    /// - Parameter seconds: where in the original recording, whatever the playback speed is.
    public init(at seconds: Double, run: OverlayRun, template: OverlayTemplate, aspect: OverlayAspect) {
        items = template.elements.compactMap { Self.item($0, at: seconds, run: run, template: template, aspect: aspect) }
    }

    /// Two runs in the same picture.
    ///
    /// - Parameter seconds: where in the comparison.
    public init(at seconds: Double, runs: ComparedRuns, template: OverlayTemplate, aspect: OverlayAspect) {
        let lead = runs.lead(atOutput: seconds)
        items = template.elements.compactMap { element in
            Self.item(
                element, at: runs.seconds(of: element.side, atOutput: seconds), run: runs[element.side], template: template,
                aspect: aspect, comparison: OverlayTextMaker.Comparison(side: element.side, lead: lead)
            )
        }
    }

    private static func item(
        _ element: OverlayElement, at seconds: Double, run: OverlayRun, template: OverlayTemplate, aspect: OverlayAspect,
        comparison: OverlayTextMaker.Comparison? = nil
    ) -> Item? {
        guard !element.isHidden,
              let look = look(of: element, at: seconds, run: run),
              let content = content(of: element, at: seconds, run: run, template: template, comparison: comparison)
        else { return nil }
        return Item(
            elementID: element.id, content: content, placement: element.placement(for: aspect),
            anchor: element.anchor, style: element.style, maximumWidth: element.maximumWidth,
            opacity: look.opacity * element.style.opacity, scale: look.scale, slide: look.slide
        )
    }

    // MARK: When

    private struct Look {
        var opacity = 1.0
        var scale = 1.0
        var slide: OverlaySlide?
    }

    /// `nil` when the element isn't there.
    private static func look(of element: OverlayElement, at seconds: Double, run: OverlayRun) -> Look? {
        guard let (start, end) = time(of: element, at: seconds, run: run) else { return nil }
        let event = element.runsWithEveryShot && element.kind != .countdown ? run.fired(at: seconds).last?.seconds ?? start : start
        return animated(element.animation, at: seconds, start: event, end: end)
    }

    /// When the element came and when it goes. `nil` for those when it was there from the start or stays to the end.
    private static func time(of element: OverlayElement, at seconds: Double, run: OverlayRun) -> (start: Double?, end: Double?)? {
        let fired = run.fired(at: seconds)
        if element.kind == .countdown { return countdownTime(of: element, at: seconds, run: run) }
        switch element.kind == .summary ? .afterLastShot : element.showing {
        case .always:
            return (nil, nil)
        case .untilBeep:
            guard let beep = run.beepSeconds else { return (nil, nil) }
            return seconds < beep ? (nil, beep) : nil
        case .fromBeep:
            guard let beep = run.beepSeconds, seconds >= beep else { return nil }
            return (beep, nil)
        case .afterLastShot:
            guard let last = run.shots.last?.seconds, fired.count == run.shots.count else { return nil }
            return (last, nil)
        case .afterShot(let duration):
            guard let last = fired.last?.seconds, seconds < last + duration else { return nil }
            // Still there since the shot before, so it stays instead of coming in again.
            let stays = fired.dropLast().last.map { $0.seconds + duration > last } ?? false
            return (stays ? nil : last, last + duration)
        }
    }

    /// Each number is a new event.
    private static func countdownTime(
        of element: OverlayElement, at seconds: Double, run: OverlayRun
    ) -> (start: Double?, end: Double?)? {
        guard let beep = run.beepSeconds else { return nil }
        let number = OverlayTextMaker.countdown(to: beep, from: seconds, length: element.countdownSeconds)
        return number.map { (beep - Double($0), nil) }
    }

    private static func animated(_ animation: OverlayElement.Animation, at seconds: Double, start: Double?, end: Double?) -> Look {
        /// From 0 when it is away to 1 when it is in its place.
        func progress(over length: Double) -> Double {
            let coming = start.map { min(max((seconds - $0) / length, 0), 1) } ?? 1
            let going = end.map { min(max(($0 - seconds) / length, 0), 1) } ?? 1
            return min(coming, going)
        }
        /// Fast at first and slower towards its place.
        func distance() -> Double { pow(1 - progress(over: 0.3), 3) }
        func pushed(from edge: OverlaySlide.Edge) -> Look {
            let amount = distance()
            return Look(slide: amount > 0 ? OverlaySlide(edge: edge, amount: amount) : nil)
        }
        switch animation {
        case .none: return Look()
        case .fade: return Look(opacity: progress(over: 0.18))
        case .pop:
            // Only when it comes: something that swells before it goes would draw the eye to nothing.
            return Look(scale: start.map { 1 + 0.3 * (1 - min(max((seconds - $0) / 0.18, 0), 1)) } ?? 1)
        case .grow: return Look(scale: max(0.02, 1 - distance()))
        case .pushLeft: return pushed(from: .left)
        case .pushRight: return pushed(from: .right)
        case .pushTop: return pushed(from: .top)
        case .pushBottom: return pushed(from: .bottom)
        }
    }

    // MARK: What

    private static func content(
        of element: OverlayElement, at seconds: Double, run: OverlayRun, template: OverlayTemplate,
        comparison: OverlayTextMaker.Comparison?
    ) -> Content? {
        if element.kind == .icon { return .icon(element.icon) }
        if element.kind == .logo { return element.imageID.map(Content.image) }
        let maker = OverlayTextMaker(
            run: run, seconds: seconds, colours: template.scoreColours, showsScores: element.hasScore,
            background: element.style.background, comparison: comparison
        )
        return maker.lines(for: element).map(Content.text)
    }
}

extension OverlayElement.Kind {
    var changesWithShots: Bool {
        switch self {
        case .facts, .summary, .shotNumber, .split, .splitList, .lastScore, .points, .hitCounts, .lead: true
        case .countdown, .clock, .firstShot, .hitFactor: false
        case .powerFactor, .shooter, .division, .drill, .date, .text, .tag, .icon, .logo, .runName: false
        }
    }
}

import Foundation

/// The designs that come with the app.
public enum BuiltInTemplate: Int, Sendable, CaseIterable {
    case minimal = 1, broadcast, splitList, scoreFocus, socialVertical

    /// Fixed, so that a session remembers which one it started from.
    public var id: UUID { Self.id(rawValue, 0) }

    private static func id(_ template: Int, _ element: Int) -> UUID {
        UUID(uuid: (0x5E, 0x70, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, UInt8(template), UInt8(element)))
    }

    public var template: OverlayTemplate {
        var elements: [OverlayElement] = []
        func add(_ kind: OverlayElement.Kind, _ spot: Spot, _ size: Double, _ change: (inout OverlayElement) -> Void = { _ in }) {
            var element = OverlayElement(
                id: Self.id(rawValue, elements.count + 1), kind: kind, placement: spot.placement(for: .tall, size: size)
            )
            for aspect in OverlayAspect.allCases { element.setPlacement(spot.placement(for: aspect, size: size), for: aspect) }
            change(&element)
            elements.append(element)
        }

        switch self {
        case .minimal:
            add(.clock, Spot(.middle, 0, .top, 0.13), 0.11)
            add(.split, Spot(.middle, 0, .top, 0.28), 0.075, Self.briefly)
        case .broadcast:
            add(.shooter, Spot(.leading, 0.22, .bottom, 0.17), 0.05)
            add(.division, Spot(.leading, 0.22, .bottom, 0.09), 0.035) { $0.style.weight = .regular }
            add(.shotNumber, Spot(.trailing, 0.42, .bottom, 0.13), 0.085) { $0.style.textColour = .lime }
            add(.clock, Spot(.trailing, 0.2, .bottom, 0.13), 0.085)
            add(.split, Spot(.trailing, 0.2, .bottom, 0.25), 0.06, Self.briefly)
        case .splitList:
            add(.clock, Spot(.middle, 0, .top, 0.12), 0.1)
            add(.splitList, Spot(.leading, 0.2, .top, 0.5), 0.05) {
                $0.style.alignment = .leading
                $0.showing = .fromBeep
                $0.animation = .fade
            }
        case .scoreFocus:
            add(.split, Spot(.middle, 0, .top, 0.12), 0.08) { $0.style.textColour = .lime }
            add(.lastScore, Spot(.middle, 0, .top, 0.34), 0.18) {
                $0.showing = .afterShot(seconds: 1)
                $0.animation = .pop
            }
            add(.hitCounts, Spot(.middle, 0, .bottom, 0.21), 0.055)
            add(.points, Spot(.middle, -0.2, .bottom, 0.1), 0.055)
            add(.hitFactor, Spot(.middle, 0.13, .bottom, 0.1), 0.055)
        case .socialVertical:
            // Inside what the social apps leave free of their own buttons and texts.
            add(.drill, Spot(.middle, -0.04, .top, 0.29), 0.045)
            add(.clock, Spot(.middle, -0.04, .top, 0.44), 0.14) { $0.style.font = .technical }
            add(.shotNumber, Spot(.middle, -0.31, .top, 0.64), 0.09)
            // Wide enough apart for a score after the split.
            add(.split, Spot(.middle, 0.04, .top, 0.64), 0.1) {
                $0.style.textColour = .black
                $0.style.background = .lime
                $0.animation = .pop
            }
        }
        return OverlayTemplate(id: id, name: "\(self)", elements: elements)
    }

    private static func briefly(_ element: inout OverlayElement) {
        element.style.textColour = .lime
        element.showing = .afterShot(seconds: 1.5)
        element.animation = .fade
    }
}

/// A place measured from an edge in shorter sides of the frame, like the sizes. That keeps the elements equally far
/// apart in every shape.
private struct Spot {
    let column: Column
    let across: Double
    let row: Row
    let down: Double

    init(_ column: Column, _ across: Double, _ row: Row, _ down: Double) {
        self.column = column
        self.across = across
        self.row = row
        self.down = down
    }

    func placement(for aspect: OverlayAspect, size: Double) -> OverlayPlacement {
        let across = across / max(1, aspect.ratio), down = down / max(1, 1 / aspect.ratio)
        let x = switch column {
        case .leading: across
        case .middle: 0.5 + across
        case .trailing: 1 - across
        }
        return OverlayPlacement(x: x, y: row == .top ? down : 1 - down, size: size)
    }
}

private enum Column { case leading, middle, trailing }
private enum Row { case top, bottom }

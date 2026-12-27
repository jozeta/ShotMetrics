import Foundation

/// The designs that come with the app.
public enum BuiltInTemplate: Int, Sendable, CaseIterable {
    case minimal = 1, broadcast, splitList, scoreFocus, socialVertical, shotTimer, corner, countdown, everything
    case latestFour, bottomLine, bigSplit, light, clockOnly, result

    /// What a new video starts with, unless the user has chosen something else: the time, and the latest shots with their splits,
    /// which is what the app is for.
    public static let standard = latestFour

    /// The standard one first.
    public static let inOrder = [standard] + allCases.filter { $0 != standard }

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

        /// Keeps the edge it is measured from, so that texts below each other line up.
        /// - Parameter staysClear: in tall videos, keeps to the part that the social apps leave free.
        func pin(_ kind: OverlayElement.Kind, _ side: Column, _ row: Row, _ down: Double, _ size: Double,
                 staysClear: Bool = false, _ change: (inout OverlayElement) -> Void = { _ in }) {
            add(kind, Spot(side, 0.05, row, down, staysClear: staysClear), size) {
                $0.anchor = side == .leading ? .leading : .trailing
                $0.style.alignment = $0.anchor
                change(&$0)
            }
        }

        switch self {
        case .minimal:
            add(.clock, Spot(.middle, 0, .top, 0.13), 0.13)
            add(.split, Spot(.middle, 0, .top, 0.27), 0.075) {
                Self.briefly(&$0)
                $0.style.textColour = .lime
            }
        case .broadcast:
            pin(.shooter, .leading, .bottom, 0.15, 0.055)
            pin(.division, .leading, .bottom, 0.08, 0.038) { $0.style.weight = .regular }
            pin(.shotNumber, .trailing, .bottom, 0.32, 0.05) { $0.hasLabel = true }
            pin(.split, .trailing, .bottom, 0.23, 0.065) {
                Self.briefly(&$0)
                $0.style.textColour = .lime
            }
            pin(.clock, .trailing, .bottom, 0.11, 0.12)
        case .splitList:
            pin(.facts, .leading, .bottom, 0.17, 0.042, staysClear: true) { $0.style.useBox() }
            pin(.clock, .trailing, .bottom, 0.4, 0.12, staysClear: true)
            pin(.splitList, .trailing, .bottom, 0.19, 0.042, staysClear: true) {
                $0.isFeed = true
                $0.style.useBox()
                $0.maximumLines = 5
            }
        case .scoreFocus:
            add(.split, Spot(.middle, 0, .top, 0.12), 0.08) {
                $0.style.textColour = .lime
                $0.hasScore = true
            }
            add(.lastScore, Spot(.middle, 0, .top, 0.34), 0.18) {
                $0.showing = .afterShot(seconds: 1)
                $0.animation = .pop
            }
            add(.hitCounts, Spot(.middle, 0, .bottom, 0.21), 0.055) { $0.style.useBox() }
            add(.points, Spot(.middle, -0.2, .bottom, 0.1), 0.055)
            add(.hitFactor, Spot(.middle, 0.13, .bottom, 0.1), 0.055)
        case .socialVertical:
            // Inside what the social apps leave free of their own buttons and texts.
            add(.drill, Spot(.middle, -0.04, .top, 0.29), 0.045)
            add(.clock, Spot(.middle, -0.04, .top, 0.44), 0.16)
            add(.shotNumber, Spot(.middle, -0.04, .top, 0.59), 0.05) { $0.hasLabel = true }
            add(.split, Spot(.middle, -0.04, .top, 0.71), 0.11) {
                $0.animation = .pop
                $0.style.useBox()
                $0.style.textColour = .lime
            }
        case .shotTimer:
            // As on the timer in the hand: the time in the middle and the rest around it.
            add(.clock, Spot(.middle, 0, .bottom, 0.38), 0.18)
            add(.firstShot, Spot(.middle, -0.17, .bottom, 0.09), 0.045) { $0.hasLabel = true }
            add(.split, Spot(.middle, 0, .bottom, 0.19), 0.08) {
                $0.style.textColour = .lime
                $0.style.useBox()
            }
            add(.shotNumber, Spot(.middle, 0.2, .bottom, 0.09), 0.045) { $0.hasLabel = true }
        case .corner:
            pin(.clock, .leading, .top, 0.09, 0.09)
            pin(.split, .leading, .top, 0.18, 0.06) { $0.style.textColour = .lime }
            pin(.shotNumber, .leading, .top, 0.25, 0.04) { $0.hasLabel = true }
        case .countdown:
            add(.countdown, Spot(.middle, 0, .top, 0.42), 0.4) { $0.animation = .pop }
            add(.clock, Spot(.middle, 0, .bottom, 0.27), 0.15) { $0.showing = .fromBeep }
            add(.split, Spot(.middle, 0, .bottom, 0.12), 0.08) {
                $0.animation = .pop
                $0.style.textColour = .lime
                $0.style.useBox()
            }
        case .everything:
            pin(.drill, .leading, .top, 0.09, 0.055)
            pin(.date, .leading, .top, 0.16, 0.038) { $0.style.weight = .regular }
            // Below the name of the stage, which can be as long as the picture is wide.
            pin(.points, .trailing, .top, 0.18, 0.055)
            pin(.hitFactor, .trailing, .top, 0.26, 0.045)
            pin(.facts, .leading, .bottom, 0.17, 0.04) { $0.style.useBox() }
            pin(.clock, .trailing, .bottom, 0.4, 0.11)
            pin(.splitList, .trailing, .bottom, 0.19, 0.04) {
                $0.hasScore = true
                $0.isFeed = true
                $0.style.useBox()
                $0.maximumLines = 5
            }
        case .latestFour:
            pin(.clock, .leading, .top, 0.12, 0.12, staysClear: true)
            pin(.splitList, .leading, .top, 0.31, 0.045, staysClear: true) {
                $0.isFeed = true
                $0.maximumLines = 4
            }
        case .bottomLine:
            pin(.shotNumber, .leading, .bottom, 0.08, 0.05) { $0.hasLabel = true }
            add(.split, Spot(.middle, 0, .bottom, 0.08), 0.06) { $0.style.textColour = .lime }
            pin(.clock, .trailing, .bottom, 0.08, 0.08)
        case .bigSplit:
            add(.split, Spot(.middle, 0, .bottom, 0.3), 0.2) {
                $0.animation = .pop
                $0.style.textColour = .lime
            }
            add(.clock, Spot(.middle, 0, .bottom, 0.09), 0.1) { $0.style.weight = .regular }
        case .light:
            add(.clock, Spot(.middle, 0, .bottom, 0.2), 0.13) { $0.style.weight = .regular }
            add(.shotNumber, Spot(.middle, 0, .bottom, 0.09), 0.042) {
                $0.hasLabel = true
                $0.style.weight = .regular
            }
        case .clockOnly:
            pin(.clock, .trailing, .bottom, 0.12, 0.13)
        case .result:
            add(.clock, Spot(.middle, 0, .bottom, 0.12), 0.11)
            add(.summary, Spot(.middle, 0, .bottom, 0.45), 0.055) {
                $0.style.useBox()
                $0.style.alignment = .leading
                $0.animation = .fade
            }
        }
        return OverlayTemplate(id: id, name: "\(self)", elements: elements)
    }

    private static func briefly(_ element: inout OverlayElement) {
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
    let staysClear: Bool

    init(_ column: Column, _ across: Double, _ row: Row, _ down: Double, staysClear: Bool = false) {
        self.staysClear = staysClear
        self.column = column
        self.across = across
        self.row = row
        self.down = down
    }

    func placement(for aspect: OverlayAspect, size: Double) -> OverlayPlacement {
        var across = across / max(1, aspect.ratio), down = down / max(1, 1 / aspect.ratio)
        if staysClear, aspect == .tall {
            let area = SafeArea(for: aspect)
            across = (column == .leading ? area.leading : area.trailing) + 0.005
            down += row == .top ? area.top : area.bottom
        }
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

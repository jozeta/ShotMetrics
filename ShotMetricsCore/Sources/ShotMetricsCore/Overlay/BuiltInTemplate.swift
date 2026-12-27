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
        func add(_ kind: OverlayElement.Kind, _ x: Double, _ y: Double, _ size: Double, wide: (Double, Double)? = nil,
                 _ change: (inout OverlayElement) -> Void = { _ in }) {
            var element = OverlayElement(
                id: Self.id(rawValue, elements.count + 1), kind: kind, placement: OverlayPlacement(x: x, y: y, size: size)
            )
            if let wide { element.setPlacement(OverlayPlacement(x: wide.0, y: wide.1, size: size), for: .wide) }
            change(&element)
            elements.append(element)
        }

        switch self {
        case .minimal:
            add(.clock, 0.5, 0.08, 0.1)
            add(.split, 0.5, 0.165, 0.065) {
                $0.style.textColour = .lime
                $0.showing = .afterShot(seconds: 1.5)
                $0.animation = .pop
            }
        case .broadcast:
            add(.shooter, 0.24, 0.9, 0.045, wide: (0.12, 0.92)) { $0.style.alignment = .leading }
            add(.division, 0.24, 0.94, 0.03, wide: (0.12, 0.985)) { $0.style.weight = .regular }
            add(.shotNumber, 0.58, 0.915, 0.075, wide: (0.72, 0.92)) { $0.style.textColour = .lime }
            add(.clock, 0.8, 0.915, 0.085, wide: (0.88, 0.92))
            add(.split, 0.8, 0.85, 0.055, wide: (0.88, 0.8)) {
                $0.style.textColour = .lime
                $0.showing = .afterShot(seconds: 1.5)
                $0.animation = .fade
            }
        case .splitList:
            add(.clock, 0.5, 0.07, 0.09)
            add(.splitList, 0.2, 0.3, 0.045, wide: (0.1, 0.5)) {
                $0.style.alignment = .leading
                $0.showing = .fromBeep
                $0.animation = .fade
            }
        case .scoreFocus:
            add(.lastScore, 0.5, 0.2, 0.18) {
                $0.showing = .afterShot(seconds: 1)
                $0.animation = .pop
            }
            add(.split, 0.5, 0.075, 0.07) { $0.style.textColour = .lime }
            add(.hitCounts, 0.5, 0.88, 0.05)
            add(.points, 0.25, 0.94, 0.05)
            add(.hitFactor, 0.7, 0.94, 0.05)
        case .socialVertical:
            // Inside what the social apps leave free of their own buttons and texts.
            add(.drill, 0.45, 0.15, 0.04)
            add(.clock, 0.45, 0.215, 0.14) { $0.style.font = .technical }
            add(.shotNumber, 0.2, 0.32, 0.07)
            add(.split, 0.5, 0.32, 0.1) {
                $0.style.textColour = .black
                $0.style.background = .lime
                $0.animation = .pop
            }
        }
        return OverlayTemplate(id: id, name: "\(self)", elements: elements)
    }
}

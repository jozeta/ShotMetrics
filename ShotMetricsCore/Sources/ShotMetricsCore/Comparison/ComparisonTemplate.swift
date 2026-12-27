import Foundation

/// The designs for two runs that come with the app.
public enum ComparisonTemplate: Int, Sendable, CaseIterable {
    case clockAndLead = 1, latestShots, clockOnly, result

    public static let standard = clockAndLead

    /// Each arrangement has other places where the texts don't cover the shooters.
    public func template(for arrangement: ComparisonArrangement) -> OverlayTemplate {
        let elements = RunSide.allCases.flatMap { side in elements(side, arrangement) }
        return OverlayTemplate(id: id(arrangement, 0), name: "\(self)", elements: elements)
    }

    /// Fixed, so that a comparison remembers which one it started from.
    private func id(_ arrangement: ComparisonArrangement, _ element: Int) -> UUID {
        let place = UInt8(ComparisonArrangement.allCases.firstIndex(of: arrangement) ?? 0)
        return UUID(uuid: (0x5E, 0x70, 1, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, place, UInt8(rawValue), UInt8(element)))
    }

    private struct Row {
        let kind: OverlayElement.Kind
        let size: Double
        /// In shorter sides of the frame, like the size.
        let height: Double
        var change: (inout OverlayElement) -> Void = { _ in }
    }

    private var rows: [Row] {
        let name = Row(kind: .runName, size: 0.042, height: 0.065)
        let clock = Row(kind: .clock, size: 0.1, height: 0.125)
        let lead = Row(kind: .lead, size: 0.055, height: 0.075)
        return switch self {
        case .clockAndLead: [name, clock, lead]
        case .latestShots:
            [name, clock, Row(kind: .splitList, size: 0.036, height: 0.16) {
                $0.isFeed = true
                $0.maximumLines = 3
            }]
        case .clockOnly: [clock]
        case .result:
            [name, clock, Row(kind: .lead, size: 0.055, height: 0.075) { $0.showing = .afterLastShot },
             Row(kind: .summary, size: 0.03, height: 0.19) {
                 $0.facts = [.bestSplit, .averageSplit, .firstShot]
                 $0.style.useBox()
                 $0.animation = .fade
             }]
        }
    }

    private func elements(_ side: RunSide, _ arrangement: ComparisonArrangement) -> [OverlayElement] {
        let rows = rows
        return rows.enumerated().map { index, row in
            let number = index + 1 + (side == .first ? 0 : rows.count)
            /// From the top of the group to the middle of the row.
            let down = rows[..<index].map(\.height).reduce(0, +) + row.height / 2
            func place(_ aspect: OverlayAspect) -> OverlayPlacement {
                let place = Self.corner(side, arrangement, aspect, height: rows.map(\.height).reduce(0, +))
                return OverlayPlacement(x: place.x, y: place.y + down / Self.height(of: aspect), size: row.size)
            }
            var element = OverlayElement(id: id(arrangement, number), kind: row.kind, placement: place(.tall))
            for aspect in OverlayAspect.allCases { element.setPlacement(place(aspect), for: aspect) }
            element.side = side
            // Where both are in the same picture, each has its own edge.
            element.anchor = arrangement.sharesPicture && side == .second ? .trailing : .leading
            element.style.alignment = element.anchor
            element.maximumWidth = arrangement == .stacked ? 0.92 : 0.44
            row.change(&element)
            return element
        }
    }

    /// In shorter sides of the frame.
    private static func height(of aspect: OverlayAspect) -> Double { max(1, 1 / aspect.ratio) }

    /// Where the texts of a run start, as parts of the frame.
    private static func corner(
        _ side: RunSide, _ arrangement: ComparisonArrangement, _ aspect: OverlayAspect, height: Double
    ) -> (x: Double, y: Double) {
        let margin = 0.03 / Self.height(of: aspect), isSecond = side == .second
        return switch arrangement {
        case .sideBySide: (isSecond ? 0.53 : 0.03, margin)
        case .stacked: (0.04, (isSecond ? 0.5 : 0) + margin)
        case .pictureInPicture, .ghost: (isSecond ? 0.97 : 0.03, 1 - margin - height / Self.height(of: aspect))
        }
    }
}

extension ComparisonArrangement {
    /// The recordings aren't next to each other.
    fileprivate var sharesPicture: Bool { [.pictureInPicture, .ghost].contains(self) }
}

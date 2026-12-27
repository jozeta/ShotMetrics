import CoreGraphics
import ShotMetricsCore

/// The icons are drawn here instead of taken from the system, whose symbols may only be used in an app's interface.
extension OverlayIcon {
    /// Every icon is drawn on a square of 24 units, from the top left.
    private static let grid = 24.0

    /// - Parameter isFlipped: for drawing where upwards is positive.
    func path(in area: CGRect, isFlipped: Bool = false) -> CGPath {
        let scale = area.width / Self.grid
        var place = CGAffineTransform(translationX: area.minX, y: isFlipped ? area.maxY : area.minY)
            .scaledBy(x: scale, y: isFlipped ? -scale : scale)
        return drawing.copy(using: &place) ?? drawing
    }

    private var drawing: CGPath {
        switch self {
        case .stopwatch:
            return joined(lines {
                $0.addEllipse(in: circle(12, 14, 8))
                $0.addLines(between: [CGPoint(x: 12, y: 14), CGPoint(x: 15, y: 10.5)])
                $0.addLines(between: [CGPoint(x: 9.5, y: 2), CGPoint(x: 14.5, y: 2)])
                $0.addLines(between: [CGPoint(x: 12, y: 2), CGPoint(x: 12, y: 5)])
                $0.addLines(between: [CGPoint(x: 18.5, y: 5.5), CGPoint(x: 20, y: 7)])
            })
        case .target:
            return joined(lines {
                $0.addEllipse(in: circle(12, 12, 10))
                $0.addEllipse(in: circle(12, 12, 5.8))
            }, CGPath(ellipseIn: circle(12, 12, 2.2), transform: nil))
        case .trophy:
            return joined(shape([(6, 2.5), (18, 2.5), (17.4, 10), (14.5, 13.5), (9.5, 13.5), (6.6, 10)]), shape([
                (11, 13), (13, 13), (13, 18), (16.5, 18), (16.5, 21.5), (7.5, 21.5), (7.5, 18), (11, 18)
            ]), lines {
                $0.addLines(between: [CGPoint(x: 6, y: 5), CGPoint(x: 2.8, y: 5), CGPoint(x: 3.6, y: 9.5), CGPoint(x: 7, y: 10.5)])
                $0.addLines(between: [CGPoint(x: 18, y: 5), CGPoint(x: 21.2, y: 5), CGPoint(x: 20.4, y: 9.5), CGPoint(x: 17, y: 10.5)])
            })
        case .star:
            return shape((0..<10).map { point in
                let angle = Double(point) * .pi / 5, reach = point.isMultiple(of: 2) ? 11.0 : 4.6
                return (12 + sin(angle) * reach, 12.6 - cos(angle) * reach)
            })
        case .flag:
            return joined(shape([(5, 3), (20, 3), (16.5, 8), (20, 13), (5, 13)]), lines {
                $0.addLines(between: [CGPoint(x: 5, y: 3), CGPoint(x: 5, y: 22)])
            })
        case .tick:
            return lines(3.4) { $0.addLines(between: [CGPoint(x: 3.5, y: 13), CGPoint(x: 9.5, y: 19), CGPoint(x: 20.5, y: 5.5)]) }
        case .bolt:
            return shape([(14, 1.5), (4.5, 13.5), (11, 13.5), (9.5, 22.5), (19.5, 9.8), (12.6, 9.8)])
        case .pin:
            return lines(2.6) {
                $0.move(to: CGPoint(x: 12, y: 22))
                $0.addCurve(to: CGPoint(x: 5, y: 9), control1: CGPoint(x: 8, y: 17), control2: CGPoint(x: 5, y: 13))
                $0.addArc(center: CGPoint(x: 12, y: 9), radius: 7, startAngle: .pi, endAngle: 0, clockwise: false)
                $0.addCurve(to: CGPoint(x: 12, y: 22), control1: CGPoint(x: 19, y: 13), control2: CGPoint(x: 16, y: 17))
                $0.closeSubpath()
                $0.addEllipse(in: circle(12, 9, 1.6))
            }
        case .person:
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 3, y: 22))
            body.addArc(center: CGPoint(x: 12, y: 22), radius: 9, startAngle: .pi, endAngle: 0, clockwise: false)
            body.closeSubpath()
            return joined(CGPath(ellipseIn: circle(12, 6.5, 4.8), transform: nil), body)
        case .calendar:
            return joined(lines {
                $0.addRoundedRect(in: CGRect(x: 3, y: 4.5, width: 18, height: 16.5), cornerWidth: 2, cornerHeight: 2)
                $0.addLines(between: [CGPoint(x: 8, y: 2), CGPoint(x: 8, y: 6)])
                $0.addLines(between: [CGPoint(x: 16, y: 2), CGPoint(x: 16, y: 6)])
            }, CGPath(rect: CGRect(x: 3, y: 7.5, width: 18, height: 3), transform: nil),
            CGPath(rect: CGRect(x: 7, y: 13, width: 4, height: 4), transform: nil))
        }
    }

    // MARK: Parts

    private func circle(_ x: Double, _ y: Double, _ radius: Double) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
    }

    private func shape(_ points: [(x: Double, y: Double)]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.x, y: $0.y) })
        path.closeSubpath()
        return path
    }

    /// Lines as areas, so that an icon is filled in one go.
    private func lines(_ width: Double = 2.2, _ draw: (CGMutablePath) -> Void) -> CGPath {
        let path = CGMutablePath()
        draw(path)
        return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }

    private func joined(_ parts: CGPath...) -> CGPath {
        parts.dropFirst().reduce(parts[0]) { $0.union($1) }
    }
}

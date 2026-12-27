import CoreText
import ShotMetricsCore
import UIKit

/// The lines of a text element, measured and ready to draw.
struct TextLayout {
    private struct Piece {
        let line: CTLine
        let width: Double
        let colour: CGColor
        let isHidden: Bool
    }

    let box: CGSize
    private let rows: [[Piece]]
    private let style: OverlayStyle
    private let padding: Double
    private let outline: Double
    private let ascent: Double
    private let rowHeight: Double

    init(lines: [OverlayScene.Line], style: OverlayStyle, height: Double) {
        let font = style.uiFont(size: height)
        self.style = style
        padding = style.padding * height
        outline = style.outlineWidth * height
        ascent = font.ascender
        rowHeight = font.ascender - font.descender
        rows = lines.map { line in
            line.pieces.map { piece in
                let text = NSAttributedString(string: piece.text, attributes: [
                    .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
                ])
                let line = CTLineCreateWithAttributedString(text)
                return Piece(
                    line: line, width: CTLineGetTypographicBounds(line, nil, nil, nil),
                    colour: (piece.colour ?? style.textColour).cgColor, isHidden: piece.isHidden
                )
            }
        }
        let width = rows.map(Self.width).max() ?? 0
        // A line has some room of its own above and below the letters, so the sides need more to look even.
        box = CGSize(width: width + padding * 2.4, height: rowHeight * Double(rows.count) + padding)
    }

    private static func width(of row: [Piece]) -> Double {
        row.reduce(0) { $0 + $1.width }
    }

    /// - Parameter origin: the bottom left corner of the box.
    func draw(in context: CGContext, from origin: CGPoint) {
        // The outline goes under all of the letters, so that it never covers a neighbour.
        if outline > 0 {
            context.setTextDrawingMode(.stroke)
            context.setLineWidth(outline * 2)
            context.setLineJoin(.round)
            context.setStrokeColor(style.outlineColour.cgColor)
            forEachPiece(from: origin) { piece, position in
                context.textPosition = position
                CTLineDraw(piece.line, context)
            }
        }
        context.setTextDrawingMode(.fill)
        forEachPiece(from: origin) { piece, position in
            context.setFillColor(piece.colour)
            context.textPosition = position
            CTLineDraw(piece.line, context)
        }
    }

    private func forEachPiece(from origin: CGPoint, _ draw: (Piece, CGPoint) -> Void) {
        let room = box.width - padding * 2.4
        for (index, row) in rows.enumerated() {
            let free = room - Self.width(of: row)
            let indent = switch style.alignment {
            case .leading: 0.0
            case .center: free / 2
            case .trailing: free
            }
            var position = CGPoint(
                x: origin.x + padding * 1.2 + indent,
                y: origin.y + box.height - padding / 2 - rowHeight * Double(index) - ascent
            )
            for piece in row {
                if !piece.isHidden { draw(piece, position) }
                position.x += piece.width
            }
        }
    }
}

extension OverlayStyle {
    /// Every font has digits of the same width, so that a running clock stands still.
    func uiFont(size: Double) -> UIFont {
        let systemWeight: UIFont.Weight = switch weight {
        case .regular: .regular
        case .semibold: .semibold
        case .bold: .bold
        }
        let base = UIFont.systemFont(ofSize: size, weight: systemWeight)
        let chosen = switch font {
        case .system: base
        case .condensed: UIFont.systemFont(ofSize: size, weight: systemWeight, width: .condensed)
        case .technical: UIFont.systemFont(ofSize: size, weight: systemWeight, width: .expanded)
        case .monospaced: UIFont.monospacedSystemFont(ofSize: size, weight: systemWeight)
        case .serif: base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
        }
        let descriptor = chosen.fontDescriptor.addingAttributes([.featureSettings: [[
            UIFontDescriptor.FeatureKey.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector
        ]]])
        return UIFont(descriptor: descriptor, size: size)
    }
}

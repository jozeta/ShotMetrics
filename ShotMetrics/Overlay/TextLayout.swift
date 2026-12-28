import CoreText
import ShotMetricsCore
import UIKit

/// The lines of a text element, measured and ready to draw.
struct TextLayout {
    private struct Piece {
        let line: CTLine
        let width: Double
        /// Smaller than `width` in a tag, which has room around its letters.
        let textWidth: Double
        let colour: CGColor
        /// The colour of the tag behind the letters.
        let tag: CGColor?
        let isHidden: Bool
    }

    private struct Row {
        let pieces: [Piece]
        let opacity: Double
        /// Of the letters.
        let height: Double
        let room: Double
        let capHeight: Double
        let tagCapHeight: Double
        var isHidden: Bool { pieces.allSatisfy(\.isHidden) }
        var width: Double { pieces.reduce(0) { $0 + $1.width } }
        /// Hidden digits in front keep the box still, but must not push a number out of the middle.
        var hiddenLead: Double { pieces.prefix(while: \.isHidden).reduce(0) { $0 + $1.width } }
    }

    let box: CGSize
    /// How far down the text reaches so far. Rows that are still to come are empty.
    let filledHeight: Double
    private let rows: [Row]
    private let style: OverlayStyle
    private let side: Double

    init(lines: [OverlayScene.Line], style: OverlayStyle, height: Double) {
        self.style = style
        // Most texts have one size, and looking up a font takes time.
        var fonts: [Double: Fonts] = [:]
        rows = lines.map { line in
            let height = height * line.size, known = fonts[line.size] ?? Fonts(style, height)
            fonts[line.size] = known
            return Row(
                pieces: line.pieces.map { Self.piece($0, style, font: known[$0.role], height) }, opacity: line.opacity,
                height: height, room: known.room, capHeight: known.plain.capHeight, tagCapHeight: known.tag.capHeight
            )
        }
        // Without a box there is nothing to keep a distance to, and texts line up by their letters.
        let padding = style.background.opacity > 0 ? style.padding * height : 0
        // Letters have some room of their own above and below, so the sides need more to look even.
        side = padding * 1.4
        let filled = rows.prefix((rows.lastIndex { !$0.isHidden } ?? -1) + 1)
        filledHeight = filled.isEmpty ? 0 : Self.room(filled) + padding * 0.6
        box = CGSize(width: (rows.map(\.width).max() ?? 0) + side * 2, height: Self.room(rows[...]) + padding * 0.6)
    }

    private struct Fonts {
        let plain: UIFont
        let label: UIFont
        let tag: UIFont
        let room: Double

        init(_ style: OverlayStyle, _ height: Double) {
            var thin = style
            thin.weight = .regular
            (plain, label, tag) = (style.uiFont(size: height), thin.uiFont(size: height), style.uiFont(size: height * 0.74))
            // The same for every font, so that a design has room for all of them.
            let standard = UIFont.systemFont(ofSize: height)
            room = standard.ascender - standard.descender
        }

        subscript(role: OverlayPieceRole) -> UIFont {
            switch role {
            case .plain: plain
            case .label: label
            case .score: tag
            }
        }
    }

    private static func room(_ rows: ArraySlice<Row>) -> Double { rows.reduce(0) { $0 + $1.room } }

    private static func piece(_ piece: OverlayScene.Piece, _ style: OverlayStyle, font: UIFont, _ height: Double) -> Piece {
        let text = NSAttributedString(string: piece.text, attributes: [
            .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ])
        let line = CTLineCreateWithAttributedString(text), width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let colour = piece.colour ?? style.textColour
        guard piece.role == .score else {
            return Piece(line: line, width: width, textWidth: width, colour: colour.cgColor, tag: nil, isHidden: piece.isHidden)
        }
        // As wide as the widest, so that they make a column.
        let widest = CTLineCreateWithAttributedString(NSAttributedString(string: ShotScore.noShoot.letters, attributes: [.font: font]))
        let least = CTLineGetTypographicBounds(widest, nil, nil, nil)
        return Piece(
            line: line, width: max(width, least) + height * 0.2, textWidth: width,
            colour: colour.contrasting.cgColor, tag: colour.cgColor, isHidden: piece.isHidden
        )
    }

    // MARK: Drawing

    /// - Parameter origin: the bottom left corner of the box.
    func draw(in context: CGContext, from origin: CGPoint) {
        // The outline goes under all of the letters, so that it never covers a neighbour.
        if style.outlineWidth > 0 {
            context.setTextDrawingMode(.stroke)
            context.setLineJoin(.round)
            context.setStrokeColor(style.outlineColour.cgColor)
            forEachPiece(in: context, from: origin) { piece, row, x, middle in
                guard piece.tag == nil else { return }
                context.setLineWidth(style.outlineWidth * row.height * 2)
                context.textPosition = CGPoint(x: x, y: middle - row.capHeight / 2)
                CTLineDraw(piece.line, context)
            }
        }
        context.setTextDrawingMode(.fill)
        forEachPiece(in: context, from: origin) { piece, row, x, middle in
            var position = CGPoint(x: x, y: middle - row.capHeight / 2)
            if let tag = piece.tag {
                let tall = row.height * 0.86
                fill(CGRect(x: x, y: middle - tall / 2, width: piece.width, height: tall), radius: row.height * 0.12, tag, in: context)
                position = CGPoint(x: x + (piece.width - piece.textWidth) / 2, y: middle - row.tagCapHeight / 2)
            }
            context.setFillColor(piece.colour)
            context.textPosition = position
            CTLineDraw(piece.line, context)
        }
    }

    private func fill(_ rect: CGRect, radius: Double, _ colour: CGColor, in context: CGContext) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(colour)
        context.fillPath()
    }

    // MARK: Placing

    private func middle(of row: Int, from origin: CGPoint) -> Double {
        origin.y + (box.height + Self.room(rows[...])) / 2 - Self.room(rows[..<row]) - rows[row].room / 2
    }

    private func forEachPiece(
        in context: CGContext, from origin: CGPoint, _ draw: (_ piece: Piece, _ row: Row, _ x: Double, _ middle: Double) -> Void
    ) {
        for (index, row) in rows.enumerated() {
            let free = box.width - side * 2 - row.width
            // A table keeps its columns, but on a single line only what is seen counts.
            let lead = rows.count == 1 ? row.hiddenLead : 0
            let indent = switch style.alignment {
            case .leading: -lead
            case .center: (free - lead) / 2
            case .trailing: free
            }
            var x = origin.x + side + indent
            context.setAlpha(row.opacity)
            for piece in row.pieces {
                if !piece.isHidden { draw(piece, row, x, middle(of: index, from: origin)) }
                x += piece.width
            }
        }
        context.setAlpha(1)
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
        case .rounded: base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
        default: font.faces.flatMap { UIFont(name: $0.name(for: weight), size: size) } ?? base
        }
        let descriptor = chosen.fontDescriptor.addingAttributes([.featureSettings: [[
            UIFontDescriptor.FeatureKey.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector
        ]]])
        return UIFont(descriptor: descriptor, size: size)
    }
}

/// The names of a font's own weights. Not every font has three.
struct FontFaces {
    let regular: String
    let semibold: String
    let bold: String

    init(_ regular: String, _ semibold: String? = nil, _ bold: String? = nil) {
        self.regular = regular
        self.semibold = semibold ?? bold ?? regular
        self.bold = bold ?? semibold ?? regular
    }

    func name(for weight: OverlayStyle.Weight) -> String {
        switch weight {
        case .regular: regular
        case .semibold: semibold
        case .bold: bold
        }
    }
}

extension OverlayStyle.Font {
    /// `nil` for the variants of the system's own font.
    var faces: FontFaces? {
        switch self {
        case .avenir: FontFaces("AvenirNext-Regular", "AvenirNext-DemiBold", "AvenirNext-Bold")
        case .avenirCondensed: FontFaces("AvenirNextCondensed-Regular", "AvenirNextCondensed-DemiBold", "AvenirNextCondensed-Bold")
        case .din: FontFaces("DINAlternate-Bold")
        case .dinCondensed: FontFaces("DINCondensed-Bold")
        case .futura: FontFaces("Futura-Medium", nil, "Futura-Bold")
        case .helvetica: FontFaces("HelveticaNeue", "HelveticaNeue-Medium", "HelveticaNeue-Bold")
        case .gillSans: FontFaces("GillSans", "GillSans-SemiBold", "GillSans-Bold")
        case .menlo: FontFaces("Menlo-Regular", nil, "Menlo-Bold")
        case .typewriter: FontFaces("AmericanTypewriter", "AmericanTypewriter-Semibold", "AmericanTypewriter-Bold")
        case .marker: FontFaces("MarkerFelt-Thin", nil, "MarkerFelt-Wide")
        case .system, .rounded, .condensed, .technical, .monospaced, .serif: nil
        }
    }
}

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
    private let height: Double
    private let side: Double
    private let outline: Double
    private let rowHeight: Double
    private let capHeight: Double
    private let tagCapHeight: Double

    init(lines: [OverlayScene.Line], style: OverlayStyle, height: Double) {
        let font = style.uiFont(size: height), tagFont = style.uiFont(size: height * 0.74)
        var thin = style
        thin.weight = .regular
        let labelFont = thin.uiFont(size: height)
        self.style = style
        self.height = height
        outline = style.outlineWidth * height
        capHeight = font.capHeight
        tagCapHeight = tagFont.capHeight
        rows = lines.map { line in
            Row(pieces: line.pieces.map { piece in
                let font = switch piece.role {
                case .plain: font
                case .label: labelFont
                case .score: tagFont
                }
                return Self.piece(piece, style, font: font, height)
            }, opacity: line.opacity)
        }
        // Without a box there is nothing to keep a distance to, and texts line up by their letters.
        let padding = style.background.opacity > 0 ? style.padding * height : 0
        // Letters have some room of their own above and below, so the sides need more to look even.
        side = padding * 1.4
        // The same for every font, so that a design has room for all of them.
        let standard = UIFont.systemFont(ofSize: height)
        rowHeight = standard.ascender - standard.descender
        let filled = rows.lastIndex { !$0.isHidden }.map { Double($0 + 1) } ?? 0
        filledHeight = filled > 0 ? rowHeight * filled + padding * 0.6 : 0
        box = CGSize(width: (rows.map(\.width).max() ?? 0) + side * 2, height: rowHeight * Double(rows.count) + padding * 0.6)
    }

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
        if outline > 0 {
            context.setTextDrawingMode(.stroke)
            context.setLineWidth(outline * 2)
            context.setLineJoin(.round)
            context.setStrokeColor(style.outlineColour.cgColor)
            forEachPiece(in: context, from: origin) { piece, x, middle in
                guard piece.tag == nil else { return }
                context.textPosition = CGPoint(x: x, y: middle - capHeight / 2)
                CTLineDraw(piece.line, context)
            }
        }
        context.setTextDrawingMode(.fill)
        forEachPiece(in: context, from: origin) { piece, x, middle in
            var position = CGPoint(x: x, y: middle - capHeight / 2)
            if let tag = piece.tag {
                let tall = height * 0.86
                fill(CGRect(x: x, y: middle - tall / 2, width: piece.width, height: tall), radius: height * 0.12, tag, in: context)
                position = CGPoint(x: x + (piece.width - piece.textWidth) / 2, y: middle - tagCapHeight / 2)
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
        origin.y + (box.height + rowHeight * Double(rows.count)) / 2 - rowHeight * (Double(row) + 0.5)
    }

    private func forEachPiece(
        in context: CGContext, from origin: CGPoint, _ draw: (_ piece: Piece, _ x: Double, _ middle: Double) -> Void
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
                if !piece.isHidden { draw(piece, x, middle(of: index, from: origin)) }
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

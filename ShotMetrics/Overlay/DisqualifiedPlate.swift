import CoreImage
import CoreImage.CIFilterBuiltins
import ShotMetricsCore
import UIKit

/// "DQ" in large letters on a red plate, with the reason on a black strip under it.
///
/// Laid out once for letters of 100 points and then scaled, so that the reason has the same lines in every size of the video.
struct DisqualifiedPlate {
    private static let letters = 100.0
    private static let strip = UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)

    private let style: OverlayStyle
    private let title: NSAttributedString
    private let reason: NSAttributedString?
    private let titleFont: UIFont
    private let reasonSize: CGSize
    private let size: CGSize
    private let plateHeight: Double

    init(reason text: String, style: OverlayStyle) {
        self.style = style
        titleFont = style.uiFont(size: Self.letters)
        let white = UIColor(cgColor: style.textColour.cgColor)
        title = NSAttributedString(string: "DQ", attributes: [.font: titleFont, .foregroundColor: white, .kern: 2])
        plateHeight = titleFont.capHeight + 2 * (14 + style.padding * 30)
        let least = title.size().width + 2 * (26 + style.padding * 30)
        guard !text.isEmpty else {
            reason = nil
            reasonSize = .zero
            size = CGSize(width: least, height: plateHeight)
            return
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        // Spread out, as on a sign.
        let words = NSAttributedString(string: text.uppercased(), attributes: [
            .font: style.uiFont(size: 17), .foregroundColor: UIColor.white, .kern: 2.4, .paragraphStyle: paragraph
        ])
        let room = CGSize(width: max(least, 260) - 24, height: 10_000)
        let needed = words.boundingRect(with: room, options: .usesLineFragmentOrigin, context: nil).size
        reason = words
        reasonSize = CGSize(width: needed.width.rounded(.up) + 1, height: needed.height.rounded(.up))
        size = CGSize(width: max(least, reasonSize.width + 24), height: plateHeight + reasonSize.height + 16)
    }

    func size(height: Double) -> CGSize {
        CGSize(width: size.width * height / Self.letters, height: size.height * height / Self.letters)
    }

    /// Smaller letters when the plate wouldn't fit in the video.
    func height(asLargeAs height: Double, widest: Double, tallest: Double) -> Double {
        let wanted = size(height: height)
        return height * min(1, widest / wanted.width, tallest / wanted.height)
    }

    /// - Parameter origin: the lower left corner. Upwards is positive.
    func draw(in context: CGContext, from origin: CGPoint, height: Double) {
        let scale = height / Self.letters
        context.saveGState()
        UIGraphicsPushContext(context)
        defer {
            UIGraphicsPopContext()
            context.restoreGState()
        }
        // From the top left corner and downwards, which text drawing expects.
        context.translateBy(x: origin.x, y: origin.y + size.height * scale)
        context.scaleBy(x: scale, y: -scale)
        let radius = min(style.cornerRadius * Self.letters, min(size.width, size.height) / 2)
        let whole = CGRect(origin: .zero, size: size)
        context.addPath(CGPath(roundedRect: whole, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.setFillColor(style.background.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: plateHeight))
        // The letters have space above and below them in their line, so they are placed by their own height.
        let baseline = (plateHeight + titleFont.capHeight) / 2
        // The space after the last letter isn't seen.
        title.draw(at: CGPoint(x: (size.width - title.size().width + 2) / 2, y: baseline - titleFont.ascender))
        guard let reason else { return }
        context.setFillColor(Self.strip.cgColor)
        context.fill(CGRect(x: 0, y: plateHeight, width: size.width, height: size.height - plateHeight))
        let place = CGPoint(x: (size.width - reasonSize.width + 2.4) / 2, y: plateHeight + 8)
        reason.draw(with: CGRect(origin: place, size: reasonSize), options: .usesLineFragmentOrigin, context: nil)
    }
}

extension OverlayRenderer {
    /// Darker towards the corners, which leads the eye to the middle.
    static func darkened(_ below: CIImage?, by amount: Double, in frame: CGSize) -> CIImage? {
        let gradient = CIFilter.radialGradient()
        gradient.center = CGPoint(x: frame.width / 2, y: frame.height / 2)
        gradient.radius0 = 0
        gradient.radius1 = Float(hypot(frame.width, frame.height) / 2)
        gradient.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 0.45 * amount)
        gradient.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0.88 * amount)
        guard let shade = gradient.outputImage?.cropped(to: CGRect(origin: .zero, size: frame)) else { return below }
        return below.map { shade.composited(over: $0) } ?? shade
    }
}

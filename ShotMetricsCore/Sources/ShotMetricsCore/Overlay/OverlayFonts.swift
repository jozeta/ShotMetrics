/// The fonts that new overlays start with.
public struct OverlayFonts: Hashable, Sendable {
    public var numbers: OverlayStyle.Font
    public var texts: OverlayStyle.Font

    public init(numbers: OverlayStyle.Font = .system, texts: OverlayStyle.Font = .system) {
        self.numbers = numbers
        self.texts = texts
    }
}

extension OverlayElement {
    /// Leaves a font that was chosen for this element alone, and pictures, which have no letters.
    public func using(_ fonts: OverlayFonts) -> OverlayElement {
        guard style.font == .system, ![.icon, .logo].contains(kind) else { return self }
        var element = self
        element.style.font = kind.isWords ? fonts.texts : fonts.numbers
        element.scaleSizes(by: element.style.font.fittingScale)
        return element
    }
}

extension OverlayTemplate {
    public func using(_ fonts: OverlayFonts) -> OverlayTemplate {
        var template = self
        template.elements = elements.map { $0.using(fonts) }
        return template
    }
}

extension OverlayElement.Kind {
    /// Names and other words, as opposed to what the run came to.
    fileprivate var isWords: Bool {
        [.text, .tag, .shooter, .division, .drill, .date, .runName].contains(self)
    }
}

extension OverlayStyle.Font {
    /// Wide letters are made a little smaller, so that a design has room for them.
    fileprivate var fittingScale: Double {
        switch self {
        case .monospaced, .menlo: 0.7
        case .technical: 0.8
        case .futura, .typewriter: 0.92
        default: 1
        }
    }
}

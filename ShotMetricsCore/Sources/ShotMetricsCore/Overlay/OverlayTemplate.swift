import Foundation

/// A colour with opacity. Each part goes from 0 to 1.
public struct OverlayColour: Hashable, Sendable, Codable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    public static let white = OverlayColour(red: 1, green: 1, blue: 1)
    public static let black = OverlayColour(red: 0, green: 0, blue: 0)
    public static let clear = OverlayColour(red: 0, green: 0, blue: 0, opacity: 0)
    /// The dark grey of the boxes, which the picture shows through.
    public static let slate = OverlayColour(red: 0.09, green: 0.1, blue: 0.11, opacity: 0.62)
    public static let lime = OverlayColour(red: 0.78, green: 0.94, blue: 0.2)

    /// Whether large text in this colour can be read on a box: a contrast of at least 3:1, as in WCAG.
    func isReadable(on box: OverlayColour) -> Bool {
        // Through a thin box it is the video that decides.
        guard box.opacity >= 0.5 else { return true }
        let (first, second) = (luminance, box.luminance)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05) >= 3
    }

    /// Black or white, whichever is easier to read on this colour.
    public var contrasting: OverlayColour { luminance > 0.18 ? .black : .white }

    /// How bright it looks, from 0 to 1.
    private var luminance: Double {
        func linear(_ part: Double) -> Double {
            part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

/// The shapes of video that can have a layout of their own.
public enum OverlayAspect: String, Hashable, Sendable, Codable, CodingKeyRepresentable, CaseIterable {
    /// 9:16
    case tall
    /// 4:5
    case portrait
    /// 1:1
    case square
    /// 16:9
    case wide

    /// Width divided by height.
    public var ratio: Double {
        switch self {
        case .tall: 9.0 / 16
        case .portrait: 4.0 / 5
        case .square: 1
        case .wide: 16.0 / 9
        }
    }

    public static func nearest(width: Double, height: Double) -> OverlayAspect {
        guard width > 0, height > 0 else { return .tall }
        // Logarithms, so that twice as wide is as far away as twice as tall.
        let shape = log(width / height)
        return allCases.min { abs(log($0.ratio) - shape) < abs(log($1.ratio) - shape) } ?? .tall
    }
}

/// Where an element is, relative to the frame, so that it works in any size of video.
public struct OverlayPlacement: Hashable, Sendable, Codable {
    /// The middle of the element. 0 is the left edge and 1 the right one.
    public var x: Double
    /// 0 is the top and 1 the bottom.
    public var y: Double
    /// Height of the text, or of an image, as a part of the frame's shorter side.
    public var size: Double
    /// Degrees clockwise.
    public var rotation: Double

    public static let sizes = 0.015...0.6

    public init(x: Double, y: Double, size: Double, rotation: Double = 0) {
        self.x = x
        self.y = y
        self.size = size
        self.rotation = rotation
    }
}

public struct OverlayStyle: Hashable, Sendable, Codable {
    public enum Font: String, Hashable, Sendable, Codable, CaseIterable {
        case system, condensed, technical, monospaced, serif
    }

    public enum Weight: String, Hashable, Sendable, Codable, CaseIterable {
        case regular, semibold, bold
    }

    public enum Alignment: String, Hashable, Sendable, Codable, CaseIterable {
        case leading, center, trailing
    }

    public var font = Font.system
    public var weight = Weight.bold
    public var textColour = OverlayColour.white
    /// None as standard: the text stands on the picture, with a shadow to be readable on anything.
    public var background = OverlayColour.clear
    /// For the whole element.
    public var opacity = 1.0
    // These follow the size of the text, where 1 is its full height.
    public var cornerRadius = 0.12
    public var padding = 0.24
    public var outlineWidth = 0.0
    public var outlineColour = OverlayColour.black
    public var hasShadow = true
    /// The box does what the shadow is for.
    mutating func useBox() {
        background = .slate
        hasShadow = false
    }

    public var alignment = Alignment.center

    public init() {}
}

/// One thing drawn on top of the video.
public struct OverlayElement: Hashable, Sendable, Codable, Identifiable {
    public enum Kind: String, Hashable, Sendable, Codable, CaseIterable {
        case icon, countdown, clock, facts, shotNumber, split, firstShot, splitList, lastScore, points, hitCounts, hitFactor, powerFactor
        case shooter, division, drill, date, text, logo
    }

    public enum Showing: Hashable, Sendable, Codable {
        case always, fromBeep
        case afterShot(seconds: Double)
    }

    public enum Animation: String, Hashable, Sendable, Codable, CaseIterable {
        case none, fade, pop
    }

    public let id: UUID
    public let kind: Kind
    private var standardPlacement: OverlayPlacement
    /// Only for the shapes where the user has moved something.
    private var ownPlacements: [OverlayAspect: OverlayPlacement] = [:]
    public var style = OverlayStyle()
    public var showing = Showing.always
    public var animation = Animation.none
    public var isHidden = false
    /// Only for `text`.
    public var text = ""
    /// Only for `logo`: which saved picture to show.
    public var imageID: UUID?
    /// Only for `splitList`.
    public var maximumLines = 8
    /// Not in designs that were saved before it existed.
    private var symbol: OverlayIcon?
    /// Only for `icon`.
    public var icon: OverlayIcon {
        get { symbol ?? .stopwatch }
        set { symbol = newValue }
    }
    /// Not in designs that were saved before it existed.
    private var newestIsFirst: Bool?
    /// Only for `splitList`: the newest shot on top with its time and split, and older ones fading below it.
    public var isFeed: Bool {
        get { newestIsFirst ?? false }
        set { newestIsFirst = newValue }
    }
    /// Not in designs that were saved before it existed.
    private var edge: OverlayStyle.Alignment?
    /// What the place across is measured to: the middle, or an edge that stays where it is when the text gets longer.
    public var anchor: OverlayStyle.Alignment {
        get { edge ?? .center }
        set { edge = newValue }
    }
    /// Not in designs that were saved before it existed.
    private var countdownLength: Int?
    /// Only for `countdown`: how long before the beep it starts.
    public var countdownSeconds: Int {
        get { countdownLength ?? 3 }
        set { countdownLength = newValue }
    }

    /// Not in designs that were saved before it existed.
    private var labelIsShown: Bool?
    /// Writes what a number is in front of it.
    public var hasLabel: Bool {
        get { labelIsShown ?? false }
        set { labelIsShown = newValue }
    }

    public init(id: UUID = UUID(), kind: Kind, placement: OverlayPlacement) {
        self.id = id
        self.kind = kind
        standardPlacement = placement
    }

    /// As it looks when it has just been added.
    public static func new(_ kind: Kind) -> OverlayElement {
        let size = switch kind {
        case .countdown: 0.4
        case .logo: 0.2
        default: 0.07
        }
        var element = OverlayElement(kind: kind, placement: OverlayPlacement(x: 0.5, y: 0.5, size: size))
        switch kind {
        case .countdown:
            element.animation = .pop
        case .logo: element.style.hasShadow = false
        case .firstShot, .shotNumber: element.hasLabel = true
        case .icon: element.style.textColour = .lime
        case .facts:
            element.style.useBox()
            element.style.alignment = .leading
        case .splitList:
            element.isFeed = true
            element.style.useBox()
            element.style.alignment = .trailing
        default: break
        }
        return element
    }

    public func placement(for aspect: OverlayAspect) -> OverlayPlacement {
        ownPlacements[aspect] ?? standardPlacement
    }

    public mutating func setPlacement(_ placement: OverlayPlacement, for aspect: OverlayAspect) {
        ownPlacements[aspect] = placement
    }

    /// The same element once more, a little beside.
    public func duplicated() -> OverlayElement {
        var copy = OverlayElement(kind: kind, placement: standardPlacement.beside)
        copy.ownPlacements = ownPlacements.mapValues(\.beside)
        copy.style = style
        copy.showing = showing
        copy.animation = animation
        copy.text = text
        copy.imageID = imageID
        copy.maximumLines = maximumLines
        copy.countdownLength = countdownLength
        copy.labelIsShown = labelIsShown
        copy.newestIsFirst = newestIsFirst
        copy.edge = edge
        copy.symbol = symbol
        return copy
    }
}

extension OverlayPlacement {
    fileprivate var beside: OverlayPlacement {
        OverlayPlacement(x: min(x + 0.05, 1), y: min(y + 0.05, 1), size: size, rotation: rotation)
    }
}

/// A complete design. A session has its own copy, so changing a saved template later changes no old video.
public struct OverlayTemplate: Hashable, Sendable, Codable, Identifiable {
    /// Colours for hits, wherever a score is shown.
    public struct ScoreColours: Hashable, Sendable, Codable {
        public var alpha = OverlayColour(red: 0.35, green: 0.9, blue: 0.45)
        public var charlie = OverlayColour(red: 1, green: 0.82, blue: 0.25)
        public var delta = OverlayColour(red: 1, green: 0.58, blue: 0.2)
        public var miss = OverlayColour(red: 1, green: 0.36, blue: 0.36)

        public init() {}

        /// `nil` for scores that are drawn like other text.
        public func colour(of score: ShotScore) -> OverlayColour? {
            switch score {
            case .alpha: alpha
            case .charlie: charlie
            case .delta: delta
            case .miss, .noShoot: miss
            case .steel, .extra: nil
            }
        }
    }

    public var id: UUID
    public var name: String
    /// Later ones are drawn on top.
    public var elements: [OverlayElement]
    public var scoreColours = ScoreColours()
    /// Everything about the score: with each split, and the totals.
    public var showsScores = false
    /// Whether the picture tells when it was filmed.
    public var showsDate: Bool { elements.contains { $0.kind == .date && !$0.isHidden } }

    public init(id: UUID = UUID(), name: String, elements: [OverlayElement]) {
        self.id = id
        self.name = name
        self.elements = elements
    }
}

/// Ready-made pictures, drawn by the app in any size and colour.
public enum OverlayIcon: String, CaseIterable, Codable, Hashable, Sendable {
    case stopwatch, target, trophy, star, flag, tick, bolt, pin, person, calendar
}

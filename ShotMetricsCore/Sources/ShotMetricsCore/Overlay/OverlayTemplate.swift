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
    /// Dark enough for white letters.
    static let alarm = OverlayColour(red: 0.82, green: 0.06, blue: 0.09)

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
        case system, rounded, condensed, technical, monospaced, serif
        /// These come with iOS under their own names.
        case avenir, avenirCondensed, din, dinCondensed, futura, helvetica, gillSans, menlo, typewriter, marker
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
            case .steel, .extra, .retry: nil
            }
        }
    }

    public var id: UUID
    public var name: String
    /// Later ones are drawn on top.
    public var elements: [OverlayElement]
    public var scoreColours = ScoreColours()
    /// Set for a design made for two runs, which can't always be told from its elements. `nil` in older ones.
    public var isMadeForComparisons: Bool?
    /// To use for other videos, where a place in this one means nothing.
    public var withoutMoments: OverlayTemplate {
        var copy = self
        for index in copy.elements.indices { copy.elements[index].startSeconds = nil }
        return copy
    }

    /// For a small picture of the design: what comes some time after the last shot is there at once.
    public var withoutWaiting: OverlayTemplate {
        var copy = self
        for index in copy.elements.indices where copy.elements[index].isAtTheEnd {
            copy.elements[index].endDelay = 0
            copy.elements[index].startSeconds = nil
            copy.elements[index].shownSeconds = nil
            copy.elements[index].animation = .none
            copy.elements[index].resultLook.countsUp = false
        }
        return copy
    }

    /// Whether the picture tells when it was filmed.
    public var showsDate: Bool { elements.contains { $0.kind == .date && !$0.isHidden } }

    public init(id: UUID = UUID(), name: String, elements: [OverlayElement]) {
        self.id = id
        self.name = name
        self.elements = elements
    }

    /// Whether anything about the score is in the picture.
    public var showsScores: Bool {
        elements.contains { !$0.isHidden && ($0.hasScore || $0.kind.isScoring) }
    }

    /// Tells about two runs, so it says too little about one.
    public var isForComparisons: Bool {
        isMadeForComparisons ?? elements.contains { $0.side == .second || $0.kind.isForComparisons }
    }

    // MARK: Older designs

    private enum CodingKeys: String, CodingKey {
        case id, name, elements, scoreColours, isMadeForComparisons
    }

    private enum OldKeys: String, CodingKey {
        case showsScores
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        elements = try values.decode([OverlayElement].self, forKey: .elements)
        scoreColours = try values.decode(ScoreColours.self, forKey: .scoreColours)
        isMadeForComparisons = try values.decodeIfPresent(Bool.self, forKey: .isMadeForComparisons)
        // There used to be one switch for all of the scoring. It moves to each element, so that the picture stays the same.
        guard let showed = try decoder.container(keyedBy: OldKeys.self).decodeIfPresent(Bool.self, forKey: .showsScores) else { return }
        for index in elements.indices {
            if elements[index].kind.canHaveScore { elements[index].hasScore = showed }
            if elements[index].kind.isScoring, !showed { elements[index].isHidden = true }
        }
    }
}

extension OverlayElement.Kind {
    /// Where the score of a shot can follow its time.
    public var canHaveScore: Bool { [.split, .splitList].contains(self) }
    /// Says something only when there are two runs.
    public var isForComparisons: Bool { [.lead, .runName].contains(self) }
    /// Says nothing but the score.
    public var isScoring: Bool { [.lastScore, .points, .hitCounts, .hitFactor].contains(self) }
}

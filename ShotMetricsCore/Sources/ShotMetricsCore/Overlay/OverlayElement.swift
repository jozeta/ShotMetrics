import Foundation

/// One thing drawn on top of the video.
public struct OverlayElement: Hashable, Sendable, Codable, Identifiable {
    public enum Kind: String, Hashable, Sendable, Codable, CaseIterable {
        case icon, tag, countdown, clock, facts, summary, shotNumber, split, firstShot, splitList
        case lastScore, points, hitCounts, hitFactor, powerFactor, disqualified
        case shooter, division, drill, date, text, logo
        /// Only in comparisons of two runs.
        case lead, runName
    }

    public enum Showing: Hashable, Sendable, Codable {
        case always, untilBeep, fromBeep, afterLastShot
        case afterShot(seconds: Double)
    }

    public enum Animation: String, Hashable, Sendable, Codable, CaseIterable {
        case none, fade, pop, grow, slam, pushLeft, pushRight, pushTop, pushBottom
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
    /// Only for `text`, `tag` and `disqualified`, which has the reason here.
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
    private var repeats: Bool?
    /// Otherwise the animation only runs when the element appears and goes.
    public var runsWithEveryShot: Bool {
        get {
            if let repeats { return repeats }
            // As a pop did before this could be chosen.
            guard animation == .pop else { return false }
            if case .afterShot = showing { return true }
            return kind.changesWithShots
        }
        set { repeats = newValue }
    }

    /// Not in designs that were saved before it existed.
    private var chosenColumns: [OverlayListColumn]?
    /// Only for `splitList`: what each row tells.
    public var columns: [OverlayListColumn] {
        get { chosenColumns ?? (isFeed ? [.shot, .time, .split] : [.shot, .split]) }
        set { chosenColumns = newValue }
    }

    /// Not in designs that were saved before it existed.
    private var scoreIsShown: Bool?
    /// Only for `split` and `splitList`: whether each split has its score.
    public var hasScore: Bool {
        get { kind.canHaveScore && scoreIsShown ?? false }
        set { scoreIsShown = newValue }
    }

    /// Not in designs that were saved before it existed.
    private var chosenFacts: [OverlayFact]?
    /// Only for `facts` and `summary`: what they tell.
    public var facts: [OverlayFact] {
        get {
            let standard: [OverlayFact] = kind == .summary
                ? [.total, .bestSplit, .averageSplit, .slowestSplit, .firstShot] : [.total, .shots, .bestSplit, .firstShot]
            return chosenFacts ?? standard
        }
        set { chosenFacts = newValue }
    }

    /// Not in designs that were saved before it existed.
    private var labelIsShown: Bool?
    /// Writes what a number is in front of it.
    public var hasLabel: Bool {
        get { labelIsShown ?? false }
        set { labelIsShown = newValue }
    }

    /// Not in designs that were saved before it existed.
    private var chosenResultLook: OverlayResultLook?
    /// Only for `hitFactor`.
    public var resultLook: OverlayResultLook {
        get { chosenResultLook ?? OverlayResultLook() }
        set { chosenResultLook = newValue }
    }

    /// Not in designs that were saved before it existed.
    private var videoIsDarkened: Bool?
    /// Only for `disqualified`: whether the video behind it gets darker.
    public var darkensVideo: Bool {
        get { videoIsDarkened ?? true }
        set { videoIsDarkened = newValue }
    }

    /// Seconds to choose from.
    public static let endDelays = 0.0...5.0
    /// Not in designs that were saved before it existed.
    private var secondsAfterLastShot: Double?
    /// Only for what comes at the end: how long after the last shot.
    public var endDelay: Double {
        get { min(max(secondsAfterLastShot ?? 0, Self.endDelays.lowerBound), Self.endDelays.upperBound) }
        set { secondsAfterLastShot = newValue }
    }

    /// Only for `hitFactor` and `disqualified`: where in the recording it comes, or in a comparison
    /// where in that. `nil` is `endDelay` after the last shot.
    public var startSeconds: Double?

    /// Seconds to choose from.
    public static let shownLengths = 0.5...30.0
    private var secondsShown: Double?
    /// Only for `hitFactor` and `disqualified`: how long it stays. `nil` is until the video ends.
    public var shownSeconds: Double? {
        get { secondsShown.map { min(max($0, Self.shownLengths.lowerBound), Self.shownLengths.upperBound) } }
        set { secondsShown = newValue }
    }

    /// Not in designs that were saved before it existed, or that belong to the first run.
    private var comparedRun: RunSide?
    /// Which of two compared runs it tells about.
    public var side: RunSide {
        get { comparedRun ?? .first }
        set { comparedRun = newValue == .first ? nil : newValue }
    }

    /// Longer texts are made smaller, so that they stay in their half of the picture. A part of the frame's width. `nil` has no limit.
    public var maximumWidth: Double?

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
        case .tag: 0.05
        case .hitFactor: 0.13
        case .disqualified: 0.34
        default: 0.07
        }
        var element = OverlayElement(kind: kind, placement: OverlayPlacement(x: 0.5, y: 0.5, size: size))
        element.dress()
        return element
    }

    private mutating func dress() {
        dressForTheEnd()
        switch kind {
        case .countdown: animation = .pop
        case .logo: style.hasShadow = false
        case .firstShot, .shotNumber: hasLabel = true
        case .icon: style.textColour = .lime
        case .tag:
            text = "Run 1"
            style.background = .lime
            style.textColour = .black
            style.hasShadow = false
        case .facts, .summary:
            style.useBox()
            style.alignment = .leading
            if kind == .summary { animation = .fade }
        case .splitList:
            isFeed = true
            style.useBox()
            style.alignment = .trailing
        default: break
        }
    }

    private mutating func dressForTheEnd() {
        switch kind {
        case .hitFactor:
            resultLook = OverlayResultLook(label: .above, hasPoints: true, countsUp: true)
            endDelay = 2
            animation = .grow
            style.useBox()
            style.textColour = .lime
        case .disqualified:
            text = "Disqualified"
            endDelay = 2
            animation = .slam
            style.background = .alarm
            style.cornerRadius = 0.05
        default: break
        }
    }

    public func placement(for aspect: OverlayAspect) -> OverlayPlacement {
        ownPlacements[aspect] ?? standardPlacement
    }

    public mutating func setPlacement(_ placement: OverlayPlacement, for aspect: OverlayAspect) {
        ownPlacements[aspect] = placement
    }

    mutating func scaleSizes(by factor: Double) {
        standardPlacement.size *= factor
        for aspect in ownPlacements.keys { ownPlacements[aspect]?.size *= factor }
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
        copy.repeats = repeats
        copy.chosenColumns = chosenColumns
        copy.scoreIsShown = scoreIsShown
        copy.chosenFacts = chosenFacts
        copy.comparedRun = comparedRun
        copy.chosenResultLook = chosenResultLook
        copy.secondsAfterLastShot = secondsAfterLastShot
        copy.videoIsDarkened = videoIsDarkened
        copy.startSeconds = startSeconds
        copy.secondsShown = secondsShown
        copy.maximumWidth = maximumWidth
        return copy
    }
}

extension OverlayPlacement {
    fileprivate var beside: OverlayPlacement {
        OverlayPlacement(x: min(x + 0.05, 1), y: min(y + 0.05, 1), size: size, rotation: rotation)
    }
}

/// Ready-made pictures, drawn by the app in any size and colour.
public enum OverlayIcon: String, CaseIterable, Codable, Hashable, Sendable {
    case stopwatch, target, trophy, star, flag, tick, bolt, pin, person, calendar
}

/// How the hit factor is written at the end of a run.
public struct OverlayResultLook: Hashable, Sendable, Codable {
    public enum Label: String, CaseIterable, Codable, Hashable, Sendable {
        case none
        /// "HF" in front of the number.
        case short
        /// "Hit factor" in small letters over it.
        case above
    }

    public var label: Label
    /// What it is worked out from.
    public var hasPoints: Bool
    public var hasHits: Bool
    /// Otherwise four, as in the results of a match.
    public var hasTwoDecimals: Bool
    /// From zero, in a second.
    public var countsUp: Bool

    public init(
        label: Label = .short, hasPoints: Bool = false, hasHits: Bool = false, hasTwoDecimals: Bool = false, countsUp: Bool = false
    ) {
        self.label = label
        self.hasPoints = hasPoints
        self.hasHits = hasHits
        self.hasTwoDecimals = hasTwoDecimals
        self.countsUp = countsUp
    }
}

/// What can be told about a whole run, in the order it is written.
public enum OverlayFact: String, CaseIterable, Codable, Hashable, Sendable {
    case total, shots, bestSplit, averageSplit, slowestSplit, firstShot
}

/// The columns of a list of shots, in the order they are written.
public enum OverlayListColumn: String, CaseIterable, Codable, Hashable, Sendable {
    case shot, time, split
}

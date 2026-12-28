import Foundation

/// How two recordings share the picture.
public enum ComparisonArrangement: String, Hashable, Sendable, Codable, CodingKeyRepresentable, CaseIterable {
    case sideBySide, stacked, pictureInPicture
    /// The second one is see-through and lies on top of the first.
    case ghost
}

public enum InsetCorner: String, Hashable, Sendable, Codable, CaseIterable {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    var isLeading: Bool { [.topLeading, .bottomLeading].contains(self) }
    var isTop: Bool { [.topLeading, .topTrailing].contains(self) }
}

/// How the see-through recording is laid over the other one.
public struct GhostSettings: Hashable, Sendable, Codable {
    public static let opacities = 0.1...0.9
    public static let scales = 0.5...2.0
    public static let rotations = -45.0...45.0

    public var opacity: Double
    /// How far it is moved, as a part of the frame's width.
    public var x: Double
    /// As a part of the frame's height.
    public var y: Double
    public var scale: Double
    /// Degrees clockwise.
    public var rotation: Double

    public init(opacity: Double = 0.5, x: Double = 0, y: Double = 0, scale: Double = 1, rotation: Double = 0) {
        self.opacity = opacity
        self.x = x
        self.y = y
        self.scale = scale
        self.rotation = rotation
    }

    /// A damaged file can say anything.
    var usable: GhostSettings {
        func kept(_ value: Double, in range: ClosedRange<Double>, standard: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : standard
        }
        return GhostSettings(
            opacity: kept(opacity, in: Self.opacities, standard: 0.5),
            x: kept(x, in: -1...1, standard: 0), y: kept(y, in: -1...1, standard: 0),
            scale: kept(scale, in: Self.scales, standard: 1), rotation: kept(rotation, in: Self.rotations, standard: 0)
        )
    }
}

/// Everything the user can edit about a comparison. The runs keep their own documents, which this one never changes.
public struct ComparisonDocument: Hashable, Sendable, Codable {
    /// Raise this when the format changes, and convert older versions in `init(data:)`.
    public static let currentVersion = 1

    /// The moment that comes at the same time in both.
    public enum Sync: Hashable, Sendable, Codable {
        case beep
        case shots(first: Shot.ID, second: Shot.ID)
    }

    public enum Sound: String, Hashable, Sendable, Codable, CaseIterable {
        case first, second, both, none
    }

    public var arrangement = ComparisonArrangement.sideBySide
    public var insetCorner = InsetCorner.topTrailing
    public var ghost = GhostSettings()
    public var sync = Sync.beep
    /// How many seconds later the second run comes.
    public var offset = 0.0
    public var sound = Sound.first
    public var gaps = ShotGaps()
    /// How it was last exported.
    public var export: ExportSettings?
    /// The second run is on the left, at the top or at the back.
    public private(set) var isSwapped = false
    /// Only those that the user has changed. Each arrangement has other places that are free.
    private var overlays: [ComparisonArrangement: OverlayTemplate] = [:]

    public init() {}

    /// The design for the chosen arrangement.
    /// Those that the user has changed.
    public var ownOverlays: [OverlayTemplate] { Array(overlays.values) }

    public var overlay: OverlayTemplate {
        if let own = overlays[arrangement] { return own }
        return arranged(ComparisonTemplate.standard.template(for: arrangement))
    }

    /// A design that comes with the app, with each run's texts where the run is.
    public func arranged(_ template: OverlayTemplate) -> OverlayTemplate { isSwapped ? template.swapped : template }

    public mutating func setOverlay(_ overlay: OverlayTemplate) {
        overlays[arrangement] = overlay
    }

    /// What belongs to a run follows it to its new place.
    public mutating func swapPlaces() {
        isSwapped.toggle()
        overlays = overlays.mapValues(\.swapped)
    }

    /// `nil` when neither the chosen shots nor both beeps are there.
    public func syncPoints(first: OverlayRun, second: OverlayRun) -> BySide<Double>? {
        if case .shots(let one, let other) = sync,
           let one = first.shots.first(where: { $0.id == one }), let other = second.shots.first(where: { $0.id == other }) {
            return BySide(first: one.seconds, second: other.seconds)
        }
        guard let one = first.beepSeconds, let other = second.beepSeconds else { return nil }
        return BySide(first: one, second: other)
    }

    // MARK: Saving and loading

    public func encoded() throws -> Data {
        try VersionedFile(version: Self.currentVersion, document: self).encoded()
    }

    public init(data: Data) throws(SessionDocument.LoadingError) {
        self = try VersionedFile.document(in: data, upTo: Self.currentVersion)
    }
}

extension OverlayTemplate {
    /// The same design with the runs in each other's places.
    var swapped: OverlayTemplate {
        var copy = self
        for index in copy.elements.indices { copy.elements[index].side = copy.elements[index].side.other }
        return copy
    }
}

import Foundation

/// Something drawn by hand on the video. It belongs to the picture, so it stays in place whatever shape the video is exported in.
public struct Sketch: Hashable, Sendable, Codable, Identifiable {
    public enum Shape: String, Hashable, Sendable, Codable, CaseIterable {
        case line, arrow, circle
    }

    /// As a part of the picture, from its top left corner.
    public struct Point: Hashable, Sendable, Codable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        var insidePicture: Point { Point(x: min(max(x, 0), 1), y: min(max(y, 0), 1)) }

        func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
    }

    /// To choose from, in seconds.
    public static let lengths = [1.0, 2, 3, 5, 10]
    /// Enough for any line, and little enough to draw in no time.
    public static let mostPoints = 1_000
    /// Closer points can't be told apart.
    private static let closest = 0.003
    /// Anything smaller is a finger that touched the picture.
    private static let smallest = 0.01

    public let id: UUID
    public let shape: Shape
    public let colour: OverlayColour
    /// All of a line, or the two ends of an arrow or a circle.
    public private(set) var points: [Point] = []
    /// Seconds into the recording.
    public let start: Double
    /// How long it is shown, in seconds of the recording.
    public var length = 2.0

    public init(id: UUID = UUID(), shape: Shape, colour: OverlayColour, start: Double) {
        self.id = id
        self.shape = shape
        self.colour = colour
        self.start = start
    }

    /// The finger has moved here.
    public mutating func add(_ point: Point) {
        guard point.x.isFinite, point.y.isFinite else { return }
        let point = point.insidePicture
        if shape != .line, points.count == 2 {
            points[1] = point
        } else if points.count < Self.mostPoints, points.last.map({ $0.distance(to: point) >= Self.closest || shape != .line }) ?? true {
            points.append(point)
        }
    }

    public var isDrawable: Bool {
        guard let first = points.first else { return false }
        return points.contains { $0.distance(to: first) >= Self.smallest }
    }

    /// A paused video shows the last picture before that moment, which can be this much older.
    private static let oldestPicture = 0.05

    public func isShown(at seconds: Double) -> Bool { seconds >= start - Self.oldestPicture && seconds < start + length }
}

extension Sketch {
    /// A damaged library can hold anything, so what is read is brought within the limits of what can be made.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id), shape: try values.decode(Shape.self, forKey: .shape),
            colour: try values.decode(OverlayColour.self, forKey: .colour), start: try values.decode(Double.self, forKey: .start)
        )
        points = try values.decode([Point].self, forKey: .points).prefix(Self.mostPoints).map(\.insidePicture)
        length = min(max(try values.decode(Double.self, forKey: .length), Self.lengths[0]), Self.lengths[Self.lengths.count - 1])
    }
}

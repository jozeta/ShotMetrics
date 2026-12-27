/// One of the two runs in a comparison.
public enum RunSide: String, Hashable, Sendable, Codable, CaseIterable {
    case first, second

    public var other: RunSide { self == .first ? .second : .first }

    /// What the run is called in the app and in the video, so that colour isn't the only thing that tells them apart.
    public var letter: String { self == .first ? "A" : "B" }
}

/// One value for each run.
public struct BySide<Value> {
    public var first: Value
    public var second: Value

    public init(first: Value, second: Value) {
        self.first = first
        self.second = second
    }

    public subscript(side: RunSide) -> Value {
        get { side == .first ? first : second }
        set { if side == .first { first = newValue } else { second = newValue } }
    }

    public func map<Other>(_ change: (Value) throws -> Other) rethrows -> BySide<Other> {
        BySide<Other>(first: try change(first), second: try change(second))
    }
}

extension BySide: Equatable where Value: Equatable {}
extension BySide: Hashable where Value: Hashable {}
extension BySide: Sendable where Value: Sendable {}
extension BySide: Codable where Value: Codable {}

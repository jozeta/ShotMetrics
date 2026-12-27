/// Undo and redo by keeping whole versions. That way every edit can be undone, whatever it changed.
public struct EditHistory<Value: Equatable> {
    public private(set) var current: Value
    private var past: [Value] = []
    private var future: [Value] = []
    private let limit: Int

    public init(_ value: Value, limit: Int = 200) {
        current = value
        self.limit = limit
    }

    /// How many steps from the start, also when the oldest ones have been forgotten.
    public private(set) var position = 0
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    public mutating func record(_ value: Value) {
        guard value != current else { return }
        past.append(current)
        past.removeFirst(max(0, past.count - limit))
        current = value
        future = []
        position += 1
    }

    public mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(current)
        current = previous
        position -= 1
    }

    public mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(current)
        current = next
        position += 1
    }
}

extension EditHistory: Sendable where Value: Sendable {}

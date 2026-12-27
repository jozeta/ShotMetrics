/// Empty places that the user put before shots, so that the shots after them are paired with the right ones.
public struct ShotGaps: Hashable, Sendable, Codable {
    private var first: [Shot.ID: Int] = [:]
    private var second: [Shot.ID: Int] = [:]
    /// Keeps a damaged file from asking for more rows than there is room for.
    private static let most = 99

    public init() {}

    public func count(before shot: Shot.ID, in side: RunSide) -> Int {
        min(max((side == .first ? first : second)[shot] ?? 0, 0), Self.most)
    }

    public mutating func insert(before shot: Shot.ID, in side: RunSide) {
        set(count(before: shot, in: side) + 1, before: shot, in: side)
    }

    public mutating func remove(before shot: Shot.ID, in side: RunSide) {
        set(count(before: shot, in: side) - 1, before: shot, in: side)
    }

    private mutating func set(_ count: Int, before shot: Shot.ID, in side: RunSide) {
        let kept = count > 0 ? min(count, Self.most) : nil
        if side == .first { first[shot] = kept } else { second[shot] = kept }
    }
}

/// Who is ahead, and by how much.
public struct Lead: Hashable, Sendable {
    /// `nil` when the runs are equal.
    public let side: RunSide?
    /// Never negative.
    public let time: DisplayTime

    public init(side: RunSide?, by time: DisplayTime) {
        self.side = side
        self.time = time
    }

    /// - Parameter hundredths: how far ahead the first run is. Negative when it is behind.
    init(ofFirst hundredths: Int) {
        self.init(side: hundredths == 0 ? nil : hundredths > 0 ? .first : .second, by: DisplayTime(hundredths: abs(hundredths)))
    }
}

/// The shots of two runs next to each other. Times are counted from the beep of each run.
public struct ShotPairing: Hashable, Sendable {
    public struct Row: Hashable, Sendable {
        /// At least one of them is there.
        public let first: OverlayRun.TimedShot?
        public let second: OverlayRun.TimedShot?
        /// Who won time since the last pair, and how much. `nil` for a shot without a partner.
        public let difference: Lead?
        /// `nil` for a shot without a partner.
        public let lead: Lead?

        public subscript(side: RunSide) -> OverlayRun.TimedShot? { side == .first ? first : second }
    }

    public let rows: [Row]

    public init(first: OverlayRun, second: OverlayRun, gaps: ShotGaps) {
        let columns = [Self.column(first, .first, gaps), Self.column(second, .second, gaps)]
        // Times are whole hundredths, so the differences add up to the lead.
        var before = 0
        rows = (0..<max(columns[0].count, columns[1].count)).compactMap { index in
            let shots = columns.map { index < $0.count ? $0[index] : nil }
            guard let one = shots[0], let other = shots[1] else {
                // Nothing on either side is no row.
                return shots[0] == nil && shots[1] == nil ? nil : Row(first: shots[0], second: shots[1], difference: nil, lead: nil)
            }
            let lead = other.time.hundredths - one.time.hundredths
            defer { before = lead }
            return Row(first: one, second: other, difference: Lead(ofFirst: lead - before), lead: Lead(ofFirst: lead))
        }
    }

    private static func column(_ run: OverlayRun, _ side: RunSide, _ gaps: ShotGaps) -> [OverlayRun.TimedShot?] {
        run.shots.flatMap { shot in Array(repeating: nil, count: gaps.count(before: shot.id, in: side)) + [shot] }
    }
}

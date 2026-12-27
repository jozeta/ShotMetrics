/// When the pictures of two runs are shown, so that the chosen moments come at the same time.
///
/// The shorter one stands still on its first or last picture while the other goes on.
public struct ComparisonTimeline: Hashable, Sendable {
    /// The part of each recording that is used, in seconds.
    public let clips: BySide<ClosedRange<Double>>
    private let starts: BySide<Double>

    /// - Parameters:
    ///   - sync: the moment in each recording that comes at the same time.
    ///   - offset: how much later the second run comes.
    public init(clips: BySide<ClosedRange<Double>>, sync: BySide<Double>, offset: Double) {
        self.clips = clips
        let offset = offset.isFinite ? min(max(offset, -60), 60) : 0
        let first = clips.first.lowerBound - sync.first, second = clips.second.lowerBound - sync.second + offset
        let earliest = min(first, second)
        starts = BySide(first: first - earliest, second: second - earliest)
    }

    public var duration: Double { max(end(of: .first), end(of: .second)) }

    /// When the recording starts to move.
    public func start(of side: RunSide) -> Double { starts[side] }

    /// When it stops moving.
    public func end(of side: RunSide) -> Double { starts[side] + clips[side].upperBound - clips[side].lowerBound }

    public func outputTime(of side: RunSide, atSource seconds: Double) -> Double {
        starts[side] + seconds - clips[side].lowerBound
    }

    /// As if the recording had gone on before and after the part that is used.
    func sourceTime(of side: RunSide, atOutput seconds: Double) -> Double {
        clips[side].lowerBound + seconds - starts[side]
    }

    /// Which picture of the recording is shown.
    public func pictureTime(of side: RunSide, atOutput seconds: Double) -> Double {
        min(max(sourceTime(of: side, atOutput: seconds), clips[side].lowerBound), clips[side].upperBound)
    }
}

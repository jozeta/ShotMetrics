/// What a single shot was worth.
public enum ShotScore: String, Sendable, Codable, CaseIterable {
    case alpha, charlie, delta, steel, miss, noShoot
    /// A make-up or surplus shot: no points and no penalty.
    case extra
    /// Missed its target, and a later shot hit it. No points and no penalty either, and nothing about it is shown in the video.
    case retry

    /// Whether the video has a sign for it.
    var isShown: Bool { self != .retry }
}

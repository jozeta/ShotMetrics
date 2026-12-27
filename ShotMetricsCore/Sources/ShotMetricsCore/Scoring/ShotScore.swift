/// What a single shot was worth.
public enum ShotScore: String, Sendable, Codable, CaseIterable {
    case alpha, charlie, delta, steel, miss, noShoot
    /// A make-up or surplus shot: no points and no penalty.
    case extra
}

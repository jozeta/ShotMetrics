import Foundation

/// A point the user can see and edit on the waveform: the start beep or a shot.
public struct Marker: Hashable, Sendable, Codable, Identifiable {
    public enum Origin: String, Sendable, Codable {
        /// Placed by the analysis and not touched since.
        case detected
        /// Placed by the analysis, then moved or confirmed by the user.
        case adjusted
        /// Placed by the user.
        case added
    }

    public let id: UUID
    public private(set) var position: AudioPosition
    /// How sure the analysis was, 0 to 1. `nil` for markers the user added.
    public let confidence: Double?
    public private(set) var origin: Origin
    /// Where the analysis put the marker, kept so that a deleted detection can be recognised if it comes back.
    public let detectedPosition: AudioPosition?

    public init(id: UUID = UUID(), position: AudioPosition, confidence: Double? = nil, origin: Origin) {
        self.id = id
        self.position = position
        self.confidence = confidence
        self.origin = origin
        detectedPosition = origin == .detected ? position : nil
    }

    mutating func move(to newPosition: AudioPosition) {
        position = newPosition
        confirm()
    }

    /// The user has taken over a detected marker, so a new detection leaves it alone.
    mutating func confirm() {
        if origin == .detected {
            origin = .adjusted
        }
    }
}

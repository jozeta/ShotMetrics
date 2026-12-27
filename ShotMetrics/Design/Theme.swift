import SwiftUI

/// The app's colours. Few and calm, so that the video and the waveform get the attention.
enum Theme {
    /// Nearly black with a cold tint.
    static let background = Color(red: 0x0E / 255, green: 0x11 / 255, blue: 0x13 / 255)
    static let surface = Color(red: 0x1A / 255, green: 0x1F / 255, blue: 0x23 / 255)
    /// High-visibility lime, readable in sunlight. Used for shots and the main action.
    static let accent = Color.accentColor
    /// Text on top of the accent colour.
    static let onAccent = background
}

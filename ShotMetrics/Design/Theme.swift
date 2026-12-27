import SwiftUI

/// The app's colours. Few and calm, so that the video and the waveform get the attention.
enum Theme {
    /// Nearly black with a cold tint.
    static let background = Color(red: 0x0E / 255, green: 0x11 / 255, blue: 0x13 / 255)
    static let surface = Color(red: 0x1A / 255, green: 0x1F / 255, blue: 0x23 / 255)
    /// High-visibility lime, readable in sunlight. Used for shots and the main action.
    static let accent = Color.accentColor
    /// The start beep. Blue keeps apart from lime also for people who see red and green alike.
    static let beep = Color(red: 0x5A / 255, green: 0xB8 / 255, blue: 0xFF / 255)
    /// The second of two compared runs, where the first is lime. The same blue as the beep.
    static let second = beep
    /// Behind the selected row in a list.
    static let selection = Color(red: 0x33 / 255, green: 0x3D / 255, blue: 0x45 / 255)
    /// Text on top of the accent colour.
    static let onAccent = background
}

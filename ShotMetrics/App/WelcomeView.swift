import SwiftUI

/// Shown once, before anything is filmed.
struct WelcomeView: View {
    nonisolated static let key = "hasSeenWelcome"
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Welcome to ShotMetrics").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                part("Safety first", "exclamationmark.shield", """
                    Follow the rules of the range and the range officer. Set up the phone before anybody handles a firearm, and leave it \
                    alone until the run is over.
                    """)
                part("For training", "stopwatch", """
                    Times are for training and are not certified match timing. Sound takes about 3 ms per metre to reach the phone, so \
                    times can shift slightly when the shooter moves nearer or farther away.
                    """)
                part("Your videos stay with you", "lock.iphone", """
                    Videos never leave your phone unless you share them. If one says where it was filmed, a rounded position is sent to \
                    Apple to name the town. You can turn that off in Settings.
                    """)
            }
            .padding(20)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: done) { Text("I understand").font(.headline).frame(maxWidth: 400, minHeight: 44) }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onAccent)
                .padding()
                .frame(maxWidth: .infinity)
                .background(Theme.background)
                .accessibilityIdentifier("welcome-done")
        }
        .background(Theme.background)
        .interactiveDismissDisabled()
    }

    private func part(_ title: LocalizedStringKey, _ image: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: image).font(.title2).foregroundStyle(Theme.accent).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(.secondary)
            }
        }
    }

    /// UI tests start with an empty library and go straight to it, unless they ask for this.
    static var isWanted: Bool {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--in-memory-library") { return arguments.contains("--welcome") }
        #endif
        return !UserDefaults.standard.bool(forKey: key)
    }
}

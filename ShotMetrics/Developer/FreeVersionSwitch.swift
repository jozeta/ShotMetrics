#if DEBUG
import SwiftUI

/// Everything is open in builds from Xcode. This shows the limits. What has been used is forgotten when the app starts again.
struct FreeVersionSwitch: View {
    @AppStorage(ProStore.triesFreeVersionKey) private var isFree = false

    var body: some View {
        Toggle(isOn: $isFree) { Text(verbatim: "Try the free version") }
            .accessibilityIdentifier("tries-free-version")
            .onChange(of: isFree) { Task { await ProStore.shared.tryFreeVersion(isFree) } }
    }
}
#endif

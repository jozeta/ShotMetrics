import ShotMetricsCore
import SwiftUI

/// What the hit factor at the end tells, and how.
struct ResultLookEditor: View {
    @Binding var look: OverlayResultLook

    var body: some View {
        Section("Shows") {
            Picker("Label", selection: $look.label) {
                ForEach(OverlayResultLook.Label.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Points and time", isOn: $look.hasPoints)
            Toggle("Hits by zone", isOn: $look.hasHits)
            Picker("Decimals", selection: $look.hasTwoDecimals) {
                Text(verbatim: "2").tag(true)
                Text(verbatim: "4").tag(false)
            }
            Toggle("Count up from zero", isOn: $look.countsUp)
        }
    }
}

extension OverlayElement {
    /// Has the colours of the scores.
    var showsHits: Bool { [.lastScore, .hitCounts].contains(kind) || (kind == .hitFactor && resultLook.hasHits) }
}

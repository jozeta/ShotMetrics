import SwiftUI

/// Lists that use the screen for what is in them. The system's own leave wide edges, and add space to rows that are already tall enough
/// for a finger.
extension View {
    /// For the rows of a list, or a group of them. A row can still have its own background and insets.
    func card() -> some View {
        listRowBackground(Theme.surface).compactRow()
    }

    func compactRow() -> some View {
        listRowInsets(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12))
    }

    func compactList() -> some View {
        scrollContentBackground(.hidden)
            .listSectionSpacing(10)
            .contentMargins(.horizontal, 10, for: .scrollContent)
            .contentMargins(.top, 6, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, 44)
    }
}

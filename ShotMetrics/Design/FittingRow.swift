import SwiftUI

/// Next to each other, or below each other when the user has chosen a very large text, so that nothing is cut off.
struct FittingRow<Content: View>: View {
    var spacing: Double?
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: spacing.map { CGFloat($0) }))
        layout(content)
    }
}

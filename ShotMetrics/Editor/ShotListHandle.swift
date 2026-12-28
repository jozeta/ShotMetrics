import ShotMetricsCore
import SwiftUI

/// The shots of the run in one line, above the list. A tap or a drag folds the list away, so that the video and the sound get its room.
struct ShotListHandle: View {
    let model: EditorModel
    @Binding var isFolded: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button { fold(!isFolded) } label: {
            VStack(spacing: 6) {
                Capsule().fill(.secondary).frame(width: 36, height: 5)
                HStack(spacing: 12) {
                    FittingRow { numbers }
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isFolded ? 180 : 0))
                        .foregroundStyle(Theme.accent)
                }
            }
            .font(.subheadline)
            .padding(.horizontal)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.surface)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(DragGesture(minimumDistance: 15).onEnded { value in
            // The direction of the finger, and not how far it went.
            if abs(value.translation.height) > abs(value.translation.width) { fold(value.translation.height > 0) }
        })
        // It is always on screen, so it can't take all of the height from the rest.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { fold(!isFolded) }
        .accessibilityValue(isFolded ? Text("List hidden") : Text("List shown"))
        .accessibilityIdentifier("shot-list-handle")
    }

    private func fold(_ folds: Bool) {
        guard folds != isFolded else { return }
        withAnimation(reducesMotion ? nil : .snappy) { isFolded = folds }
    }

    @ViewBuilder private var numbers: some View {
        let shots = model.document.timing?.shots.count ?? 0
        Group {
            Text("Shots: \(shots)").frame(maxWidth: .infinity, alignment: .leading)
            Text("Scored: \(model.scoredShots) of \(shots)")
                .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
            if let total = model.document.timing?.total {
                Text("Total: \(total.localizedText)").monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: textSize.isAccessibilitySize ? .leading : .trailing)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

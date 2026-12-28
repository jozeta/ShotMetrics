import ShotMetricsCore
import SwiftUI

/// The shots of the run in one line, above the list. A tap or a drag folds the list away, so that the video and the sound get its room.
struct ShotListHandle: View {
    let model: EditorModel
    @Binding var isFolded: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        VStack(spacing: 6) {
            Capsule().fill(.secondary).frame(width: 36, height: 5)
            HStack(spacing: 12) {
                numbers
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
        .gesture(tapOrDrag)
        // One line that is always on screen, so it can't grow at the cost of the list. All of it is also in the list.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { fold(!isFolded) }
        .accessibilityValue(isFolded ? Text("List hidden") : Text("List shown"))
        .accessibilityIdentifier("shot-list-handle")
    }

    /// One gesture for both, because a short drag would otherwise also be a tap, which undoes it.
    private var tapOrDrag: some Gesture {
        DragGesture(minimumDistance: 0).onEnded { value in
            let across = abs(value.translation.width), along = value.translation.height
            if across < 10, abs(along) < 10 {
                fold(!isFolded)
            } else if abs(along) > across {
                // The direction of the finger, and not how far it went.
                fold(along > 0)
            }
        }
    }

    private func fold(_ folds: Bool) {
        guard folds != isFolded else { return }
        withAnimation(reducesMotion ? nil : .snappy) { isFolded = folds }
    }

    /// What needs a look is told here while the list is away.
    @ViewBuilder private var numbers: some View {
        let shots = model.document.timing?.shots.count ?? 0
        Group {
            if model.document.markers.beep == nil {
                Label("No start beep found", systemImage: "exclamationmark.triangle").frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Shots: \(shots)").frame(maxWidth: .infinity, alignment: .leading)
                if isFolded, model.soundsToCheck > 0 {
                    Label("To check: \(model.soundsToCheck)", systemImage: "questionmark.circle")
                } else {
                    Text("Scored: \(model.scoredShots) of \(shots)")
                }
                if let total = model.document.timing?.total {
                    Text("Total: \(total.localizedText)").monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

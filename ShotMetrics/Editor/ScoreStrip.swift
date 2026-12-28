import ShotMetricsCore
import SwiftUI

/// The score buttons, over the lower part of the timeline so that they take no room of their own.
struct ScoreStrip: View {
    let model: EditorModel

    var body: some View {
        HStack(spacing: 4) {
            ScoreButtons(model: model)
            Button { model.isScoring = false } label: {
                // The size belongs to the label, or only the cross itself can be tapped.
                Label("Close scoring", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityIdentifier("score-close")
        }
        .padding(4)
        .background(Theme.background.opacity(0.92))
        // The buttons share one row whatever the text size is. VoiceOver reads their full names.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// One tap per shot. The next shot is selected by itself.
private struct ScoreButtons: View {
    let model: EditorModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ShotScore.allCases, id: \.self) { score in
                let isChosen = current == score
                Button { model.score(score) } label: {
                    Text(score.shortName)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 3)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isChosen ? Theme.onAccent : .white)
                        .background(isChosen ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.selection), in: .rect(cornerRadius: 8))
                }
                .accessibilityLabel(score.fullName)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("score-\(score.rawValue)")
            }
        }
        .buttonStyle(.plain)
    }

    private var current: ShotScore? {
        guard case .shot(let id) = model.selection else { return nil }
        return model.shot(id)?.score
    }
}

/// Filled with the score under the number once it is set, and a dashed outline until then.
struct ScoreBadge: View {
    /// `nil` for a shot without a time, which has no number.
    let number: Int?
    let score: ShotScore?

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: number.map(String.init) ?? "–").font(.subheadline.weight(.bold)).monospacedDigit()
            if let score { Text(score.shortName).font(.caption2.weight(.heavy)) }
        }
        .lineLimit(1)
        .foregroundStyle(score == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.onAccent))
        .padding(.horizontal, 4)
        .frame(minWidth: 40, minHeight: 36)
        .background {
            if score == nil {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [3]))
            } else {
                RoundedRectangle(cornerRadius: 8).fill(Theme.accent)
            }
        }
        .frame(minWidth: 48, minHeight: 44)
        .contentShape(.rect)
    }
}

extension ShotScore {
    /// Letters as on the target and the score sheet.
    var shortName: LocalizedStringKey {
        switch self {
        case .alpha: "A"
        case .charlie: "C"
        case .delta: "D"
        case .miss: "M"
        case .noShoot: "NS"
        case .steel: "Steel"
        case .extra: "Extra"
        case .retry: "Retry"
        }
    }

    var fullName: LocalizedStringKey {
        switch self {
        case .alpha: "A hit"
        case .charlie: "C hit"
        case .delta: "D hit"
        case .miss: "Miss"
        case .noShoot: "No-shoot"
        case .steel: "Steel hit"
        case .extra: "Extra shot, no points"
        case .retry: "Missed and shot again, no points"
        }
    }
}

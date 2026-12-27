import ShotMetricsCore
import SwiftUI

extension ComparisonModel {
    func binding<Value: Equatable>(_ path: WritableKeyPath<ComparisonDocument, Value>) -> Binding<Value> {
        Binding { self.document[keyPath: path] } set: { value in
            if value != self.document[keyPath: path] { self.change { $0[keyPath: path] = value } }
        }
    }

    /// For a slider. Saved when it is let go.
    fileprivate func following(_ path: WritableKeyPath<ComparisonDocument, Double>) -> Binding<Double> {
        Binding { self.document[keyPath: path] } set: { value in self.change(isFinal: false) { $0[keyPath: path] = value } }
    }
}

// MARK: - Layout

struct LayoutPage: View {
    let model: ComparisonModel

    var body: some View {
        Section {
            HStack(spacing: 8) {
                ForEach(ComparisonArrangement.allCases, id: \.self) { arrangement in
                    let isChosen = model.document.arrangement == arrangement
                    Button { model.change { $0.arrangement = arrangement } } label: {
                        VStack(spacing: 6) {
                            Image(systemName: arrangement.icon).font(.title2)
                            Text(arrangement.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(isChosen ? Theme.onAccent : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(isChosen ? Theme.accent : Theme.background, in: .rect(cornerRadius: 10))
                    }
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .buttonStyle(.borderless)
            Button("Swap places", systemImage: "arrow.left.arrow.right") { model.change { $0.swapPlaces() } }.frame(minHeight: 32)
            if model.document.arrangement == .pictureInPicture {
                Picker("Corner", selection: model.binding(\.insetCorner)) {
                    ForEach(InsetCorner.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        }
        if model.document.arrangement == .ghost { ghost }
        Section {
            Picker("Sound", selection: model.binding(\.sound)) {
                Text(verbatim: "A, \(model.name(of: .first))").tag(ComparisonDocument.Sound.first)
                Text(verbatim: "B, \(model.name(of: .second))").tag(ComparisonDocument.Sound.second)
                Text("Both").tag(ComparisonDocument.Sound.both)
                Text("None").tag(ComparisonDocument.Sound.none)
            }
            .accessibilityIdentifier("comparison-sound")
        }
    }

    private var ghost: some View {
        Section {
            slider("Opacity", \.ghost.opacity, GhostSettings.opacities)
            slider("Size", \.ghost.scale, GhostSettings.scales)
            slider("Rotation", \.ghost.rotation, GhostSettings.rotations)
            Button("Start over", systemImage: "arrow.counterclockwise") { model.change { $0.ghost = GhostSettings() } }
                .frame(minHeight: 32)
                .disabled(model.document.ghost == GhostSettings())
        } footer: {
            Text("""
                Drag, pinch and turn the picture to lay one run over the other. It works best when both are filmed from the same \
                place, with the phone on a tripod.
                """)
        }
    }

    private func slider(
        _ title: LocalizedStringKey, _ path: WritableKeyPath<ComparisonDocument, Double>, _ range: ClosedRange<Double>
    ) -> some View {
        HStack {
            // The slider says it itself.
            Text(title).accessibilityHidden(true)
            Spacer()
            Slider(value: model.following(path), in: range) { Text(title) } onEditingChanged: { isEditing in
                if !isEditing { model.change { _ in } }
            }
            .frame(maxWidth: 220)
        }
    }
}

// MARK: - Sync

struct SyncPage: View {
    let model: ComparisonModel

    var body: some View {
        let (first, second) = (model.run(.first), model.run(.second))
        Section {
            Picker("Line up", selection: isAtShots(first, second)) {
                Text("Start beep").tag(false)
                Text("Chosen shots").tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(first.shotIDs.isEmpty || second.shotIDs.isEmpty)
            if case .shots(let one, let other) = model.document.sync {
                shot(.first, first, one) { .shots(first: $0, second: other) }
                shot(.second, second, other) { .shots(first: one, second: $0) }
            }
        } footer: {
            if !model.isInSync {
                Label("One of the runs has no start beep, so the videos start together. Line them up with a shot in each.",
                      systemImage: "exclamationmark.triangle")
            }
        }
        Section {
            LabeledContent("B comes later by") {
                Text(verbatim: "\(model.document.offset.formatted(.number.precision(.fractionLength(2)))) s").monospacedDigit()
            }
            .accessibilityIdentifier("comparison-offset")
            HStack(spacing: 8) {
                ForEach([-0.1, -0.01, 0.01, 0.1], id: \.self) { step in
                    Button { shift(step) } label: {
                        Text(verbatim: step.formatted(.number.sign(strategy: .always())))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .buttonStyle(.borderless)
            if model.document.offset != 0 { Button("Remove the shift") { model.change { $0.offset = 0 } }.frame(minHeight: 32) }
        } footer: {
            Text("Only moves the videos. The times are always counted from each run's own beep.")
        }
    }

    private func shift(_ step: Double) {
        // Whole hundredths, so that small steps don't leave a remainder.
        model.change { $0.offset = min(max((($0.offset + step) * 100).rounded() / 100, -60), 60) }
    }

    private func isAtShots(_ first: OverlayRun, _ second: OverlayRun) -> Binding<Bool> {
        Binding { if case .shots = model.document.sync { true } else { false } } set: { usesShots in
            guard let one = first.shotIDs.first, let other = second.shotIDs.first else { return }
            model.change { $0.sync = usesShots ? .shots(first: one, second: other) : .beep }
        }
    }

    private func shot(
        _ side: RunSide, _ run: OverlayRun, _ chosen: Shot.ID, sync: @escaping (Shot.ID) -> ComparisonDocument.Sync
    ) -> some View {
        Picker(selection: Binding { chosen } set: { id in model.change { $0.sync = sync(id) } }) {
            ForEach(Array(run.shotIDs.enumerated()), id: \.element) { index, id in Text("Shot \(index + 1)").tag(id) }
        } label: {
            HStack {
                RunLetter(side: side)
                Text(verbatim: model.name(of: side)).lineLimit(1)
            }
        }
    }
}

// MARK: - Shots

/// The shots next to each other. An empty place moves the following ones down, when one of the runs has an extra shot.
struct PairsPage: View {
    let model: ComparisonModel

    var body: some View {
        Section {
            ComparisonHeader(model: model)
            ForEach(Array(model.pairing.rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 6) {
                    shot(row.first, .first)
                    LeadText(lead: row.lead).frame(width: 84)
                    shot(row.second, .second)
                }
                .frame(minHeight: 40)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("pair-\(index + 1)")
                .contextMenu {
                    gaps(row.first, .first)
                    gaps(row.second, .second)
                }
            }
        } footer: {
            Text("Hold a row to leave an empty place before a shot, if one of the runs has a shot that the other doesn't.")
        }
    }

    private func shot(_ shot: OverlayRun.TimedShot?, _ side: RunSide) -> some View {
        HStack(spacing: 6) {
            if let shot {
                Text(verbatim: "\(shot.number)").foregroundStyle(.secondary).frame(minWidth: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: shot.time.localizedText).fontWeight(.semibold)
                    Text(verbatim: shot.split.localizedText).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(verbatim: "–").foregroundStyle(.secondary).accessibilityLabel("No shot")
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func gaps(_ shot: OverlayRun.TimedShot?, _ side: RunSide) -> some View {
        if let shot {
            Section {
                Button("Empty place before shot \(shot.number) of \(side.letter)", systemImage: "arrow.down.to.line") {
                    model.change { $0.gaps.insert(before: shot.id, in: side) }
                }
                if model.document.gaps.count(before: shot.id, in: side) > 0 {
                    Button("Remove the empty place in \(side.letter)", systemImage: "arrow.up.to.line") {
                        model.change { $0.gaps.remove(before: shot.id, in: side) }
                    }
                }
            }
        }
    }
}

/// Who is ahead, with a letter and an arrow as well as the colour.
private struct LeadText: View {
    let lead: Lead?

    var body: some View {
        if let lead {
            if let side = lead.side {
                Text(verbatim: "▲ \(side.letter) \(lead.time.localizedText)")
                    .foregroundStyle(side.colour)
                    .accessibilityLabel("\(side.letter) leads by \(lead.time.localizedText)")
            } else {
                Text(verbatim: "=").accessibilityLabel("Equal")
            }
        } else {
            Text(verbatim: "")
        }
    }
}

struct ComparisonHeader: View {
    let model: ComparisonModel

    var body: some View {
        HStack(spacing: 6) {
            name(.first)
            Color.clear.frame(width: 84, height: 1)
            name(.second)
        }
    }

    private func name(_ side: RunSide) -> some View {
        HStack(spacing: 6) {
            RunLetter(side: side)
            Text(verbatim: model.name(of: side)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Result

struct ResultPage: View {
    let model: ComparisonModel

    var body: some View {
        Section {
            ComparisonHeader(model: model)
            ForEach(model.summary.lines, id: \.metric) { line in
                HStack(spacing: 6) {
                    value(line.first, isBetter: line.better == .first, .first)
                    Text(line.metric.title).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: 84)
                    value(line.second, isBetter: line.better == .second, .second)
                }
                .frame(minHeight: 40)
                .accessibilityElement(children: .combine)
            }
        } footer: {
            Text("▲ marks the better one of each. Points and hit factor are shown once every shot has a score.")
        }
    }

    private func value(_ value: ComparisonSummary.Value?, isBetter: Bool, _ side: RunSide) -> some View {
        HStack(spacing: 4) {
            if isBetter { Text(verbatim: "▲").font(.caption).accessibilityLabel("Better") }
            Text(verbatim: value?.text ?? "–").fontWeight(isBetter ? .bold : .regular)
        }
        .foregroundStyle(isBetter ? side.colour : Color.primary)
        .monospacedDigit()
        .frame(maxWidth: .infinity)
    }
}

extension ComparisonSummary.Value {
    fileprivate var text: String {
        switch self {
        case .time(let time): time.localizedText
        case .points(let points): "\(points)"
        case .hitFactor(let factor): factor.fourDecimals
        }
    }
}

extension ComparisonSummary.Metric {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .total: "Total time"
        case .firstShot: "First shot"
        case .averageSplit: "Average split"
        case .fastestSplit: "Fastest split"
        case .slowestSplit: "Slowest split"
        case .points: "Points"
        case .hitFactor: "Hit factor"
        }
    }
}

extension ComparisonArrangement {
    var title: LocalizedStringKey {
        switch self {
        case .sideBySide: "Side by side"
        case .stacked: "Stacked"
        case .pictureInPicture: "Small on top"
        case .ghost: "Ghost"
        }
    }

    fileprivate var icon: String {
        switch self {
        case .sideBySide: "rectangle.split.2x1"
        case .stacked: "rectangle.split.1x2"
        case .pictureInPicture: "pip"
        case .ghost: "square.on.square.dashed"
        }
    }
}

extension InsetCorner {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .topLeading: "Top left"
        case .topTrailing: "Top right"
        case .bottomLeading: "Bottom left"
        case .bottomTrailing: "Bottom right"
        }
    }
}

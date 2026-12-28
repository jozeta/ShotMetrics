import ShotMetricsCore
import SwiftUI

/// The score of a run, counted on the targets. Everything starts as the best hit, so only the others are entered.
struct MatchScoreView: View {
    let turn: MatchScreen.Turn
    let session: Session
    let store: SessionStore
    let whenDone: () -> Void
    @State private var model: EditorModel
    @State private var hits: StageHits
    @State private var officialTime = ""
    @State private var hasLoaded = false
    @State private var error: (any Error)?
    @Environment(\.dismiss) private var dismiss

    init(turn: MatchScreen.Turn, session: Session, store: SessionStore, whenDone: @escaping () -> Void) {
        self.turn = turn
        self.session = session
        self.store = store
        self.whenDone = whenDone
        _model = State(initialValue: EditorModel(session: session, store: store))
        _hits = State(initialValue: StageHits(stage: turn.stage))
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    time
                    targets
                }
                .listRowBackground(Theme.surface)
            }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(Text("\(turn.shooter.name), stage \(turn.stage.number)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Score later") { dismiss() } } }
            .safeAreaInset(edge: .bottom) { total }
        }
        .task {
            guard !hasLoaded else { return }
            await model.load()
            hasLoaded = true
            guard let document = try? store.document(of: session) else { return }
            officialTime = document.officialTime?.localizedText ?? ""
            if let card = document.scoreCard { hits = StageHits(stage: turn.stage, card: card) }
        }
        // It can also be entered in the editor, which is opened from here.
        .onChange(of: model.document.officialTime) { _, time in officialTime = time?.localizedText ?? "" }
        .saveError($error)
    }

    // MARK: Time

    private var time: some View {
        Section {
            if hasLoaded {
                if case .ready = model.state {
                    NavigationLink { EditorView(model: model) } label: { heardTime }
                        .accessibilityHint("Checks the beep and the shots")
                        .accessibilityIdentifier("heard-time")
                } else {
                    heardTime.accessibilityIdentifier("heard-time")
                }
                LabeledContent("Official time") {
                    TextField("Official time", text: $officialTime, prompt: Text("If it differs"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .accessibilityIdentifier("official-time")
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Finding the beep and the shots…")
                }
            }
        } footer: {
            if !isTimeValid { Text("Enter a time in seconds, with at most two decimals.") }
        }
        .frame(minHeight: 32)
    }

    private var heardTime: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: document.timing?.total.map { "\($0.localizedText) s" } ?? "–").font(.title2.weight(.bold))
            Spacer()
            Text("Shots: \(document.timing?.shots.count ?? 0)").foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private var isTimeEmpty: Bool { officialTime.allSatisfy(\.isWhitespace) }
    private var isTimeValid: Bool { isTimeEmpty || (DisplayTime(text: officialTime)?.hundredths ?? 0) > 0 }

    // MARK: Targets

    private var targets: some View {
        Section {
            if turn.stage.paper > 0 {
                HStack {
                    Text(verbatim: "A")
                    Spacer()
                    // In line with the numbers that have buttons on both sides.
                    Text(verbatim: "\(hits.alpha)").font(.title2.weight(.bold)).monospacedDigit().padding(.trailing, 72)
                }
                .frame(minHeight: 36)
                .listRowInsets(EdgeInsets(top: 3, leading: 20, bottom: 3, trailing: 16))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("alpha-hits")
                count(Text(verbatim: "C"), .charlie)
                count(Text(verbatim: "D"), .delta)
                count(Text("Miss"), .miss)
            }
            if turn.stage.steel > 0 { count(Text("Steel left standing"), .steelLeft) }
            if turn.stage.noShoots > 0 { count(Text("No-shoot hits"), .noShoot) }
            count(Text("Procedurals"), .procedural)
        } footer: {
            Text("Every hit counts as an A and every steel as down until you enter something else.")
        }
    }

    private func count(_ title: Text, _ kind: StageHits.Kind) -> some View {
        HStack(spacing: 4) {
            title.frame(maxWidth: .infinity, alignment: .leading)
            step("minus", -1, kind).accessibilityLabel(Text("Fewer")).disabled(hits[kind] == 0)
            Text(verbatim: "\(hits[kind])")
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(hits[kind] == 0 ? .secondary : .primary)
                .frame(minWidth: 40)
            step("plus", 1, kind).accessibilityLabel(Text("More")).disabled(hits[kind] >= hits.limit(of: kind))
        }
        .listRowInsets(EdgeInsets(top: 3, leading: 20, bottom: 3, trailing: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func step(_ icon: String, _ change: Int, _ kind: StageHits.Kind) -> some View {
        Button { hits.set(hits[kind] + change, of: kind) } label: {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 56, height: 44)
                .background(Theme.background, in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("\(kind)-\(icon)")
    }

    // MARK: Result

    private var document: SessionDocument { model.document }

    /// As it will be saved.
    private var result: RunResult {
        var document = document
        document.scoreCard = hits.card
        document.power = .level(turn.shooter.isMajor ? .major : .minor)
        document.officialTime = isTimeEmpty ? nil : DisplayTime(text: officialTime)
        return RunResult(document, division: turn.shooter.division)
    }

    private var total: some View {
        let result = result
        return VStack(spacing: 10) {
            HStack {
                Text("\(result.points) points")
                Spacer()
                Text(verbatim: "HF \(result.hitFactor?.fourDecimals ?? "–")").foregroundStyle(Theme.accent)
            }
            .font(.title3.weight(.bold))
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("match-total")
            if hasLoaded, result.hitFactor == nil {
                Text("No time was found. Enter the official time.").font(.footnote).foregroundStyle(.secondary)
            }
            Button(action: save) { Text("Save the score").font(.headline).frame(maxWidth: .infinity, minHeight: 44) }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onAccent)
                .disabled(!hasLoaded || !isTimeValid || result.hitFactor == nil)
                .accessibilityIdentifier("save-score")
        }
        .padding(.horizontal)
        .padding(.top, 12)
        .background(Theme.surface)
    }

    private func save() {
        do {
            try store.score(session, card: hits.card, officialTime: isTimeEmpty ? nil : DisplayTime(text: officialTime))
            whenDone()
        } catch {
            self.error = error
        }
    }
}

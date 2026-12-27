import ShotMetricsCore
import SwiftUI

/// Who shoots, and what there is to hit. The only thing to fill in before a match.
struct MatchSetupView: View {
    let store: SessionStore
    let sessions: [Session]
    /// `nil` makes a new match.
    let match: MatchRecord?
    let whenDone: (MatchRecord) -> Void
    @State private var name: String
    @State private var plan: MatchPlan
    @State private var newShooter = ""
    @State private var hasChanges = false
    @State private var error: (any Error)?
    @FocusState private var isAddingShooter: Bool
    @Environment(\.dismiss) private var dismiss

    /// - Parameter plan: `nil` starts from an empty one.
    init(
        store: SessionStore, sessions: [Session], match: MatchRecord? = nil, plan: MatchPlan? = nil,
        whenDone: @escaping (MatchRecord) -> Void
    ) {
        self.store = store
        self.sessions = sessions
        self.match = match
        self.whenDone = whenDone
        _name = State(initialValue: match?.name ?? "")
        _plan = State(initialValue: plan ?? MatchPlan())
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        TextField("Name of the match", text: $name, prompt: Text(verbatim: standardName))
                            .limited($name, to: RunNames.longest)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("match-name")
                    }
                    shooters
                    ForEach($plan.stages) { StageSection(stage: $0, isOnly: plan.stages.count == 1) }
                    stageButtons
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(match == nil ? "New match" : "Edit the match")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(match == nil ? "Start" : "Save", action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("save-match")
                }
            }
            .onChange(of: name) { hasChanges = true }
            .onChange(of: plan) { hasChanges = true }
            // A swipe down would lose what was written.
            .interactiveDismissDisabled(hasChanges)
            .saveError($error)
        }
    }

    // MARK: Shooters

    private var shooters: some View {
        Section {
            ForEach($plan.shooters) { $shooter in
                ShooterRow(shooter: $shooter).deleteDisabled(hasRuns(shooter.id, nil))
            }
            .onDelete { plan.shooters.remove(atOffsets: $0) }
            .onMove { plan.shooters.move(fromOffsets: $0, toOffset: $1) }
            if plan.shooters.count < MatchPlan.mostShooters {
                HStack {
                    TextField("Add a shooter", text: $newShooter)
                        .limited($newShooter, to: RunNames.longest)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.next)
                        .focused($isAddingShooter)
                        .onSubmit {
                            addShooter(newShooter)
                            // Ready for the next name at once.
                            isAddingShooter = true
                        }
                        .accessibilityIdentifier("new-shooter")
                    Button { addShooter(newShooter) } label: {
                        Label("Add", systemImage: "plus.circle.fill").labelStyle(.iconOnly).font(.title3).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .disabled(newShooter.allSatisfy(\.isWhitespace))
                }
                if !knownNames.isEmpty { suggestions }
            }
        } header: {
            Text("Shooters")
        } footer: {
            if plan.shooters.count > 1 { Text("They shoot in this order. Hold and drag a name to move it, or swipe to remove it.") }
        }
    }

    /// Those who have shot before, so that a name is seldom written twice.
    private var suggestions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(knownNames, id: \.self) { name in
                    Button { addShooter(name) } label: { Label { Text(verbatim: name) } icon: { Image(systemName: "plus") } }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private var knownNames: [String] {
        var seen = Set(plan.shooters.map { $0.name.lowercased() })
        let names = sessions.map(\.shooter).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return Array(names.prefix(12))
    }

    private func addShooter(_ name: String) {
        let name = RunNames(shooter: name).trimmed.shooter
        guard !name.isEmpty, plan.shooters.count < MatchPlan.mostShooters else { return }
        // What they shot in the last time.
        let last = sessions.first { $0.shooter.lowercased() == name.lowercased() && $0.division != nil }
        plan.shooters.append(MatchShooter(name: name, division: last?.division))
        newShooter = ""
    }

    // MARK: Stages

    private var stageButtons: some View {
        Section {
            if plan.stages.count < RunMatch.stages.upperBound {
                Button("Add a stage", systemImage: "plus") {
                    guard let last = plan.stages.last else { return }
                    plan.stages.append(MatchStage(
                        number: last.number + 1, paper: last.paper, hitsPerPaper: last.hitsPerPaper, steel: last.steel,
                        noShoots: last.noShoots
                    ))
                }
                .accessibilityIdentifier("add-stage")
            }
            if plan.stages.count > 1, let last = plan.stages.last, !hasRuns(nil, last.number) {
                Button("Remove stage \(last.number)", systemImage: "minus", role: .destructive) { plan.stages.removeLast() }
            }
        }
        .frame(minHeight: 44)
    }

    /// What has been filmed must keep its shooter and its stage.
    private func hasRuns(_ shooter: UUID?, _ stage: Int?) -> Bool {
        guard let match else { return false }
        return sessions.contains { session in
            session.matchID == match.id && session.matchShooterID != nil
                && (shooter.map { $0 == session.matchShooterID } ?? true) && (stage.map { $0 == session.stageNumber } ?? true)
        }
    }

    // MARK: Saving

    private var standardName: String {
        String(localized: "Match \(Date.now.formatted(.dateTime.year().month().day()))")
    }

    private var canSave: Bool {
        let hasShooters = !plan.shooters.isEmpty || !newShooter.allSatisfy(\.isWhitespace)
        return hasShooters && plan.shooters.allSatisfy { !$0.name.allSatisfy(\.isWhitespace) } && plan.stages.allSatisfy { $0.rounds > 0 }
    }

    private func save() {
        // A name that was written but not added is easy to miss.
        addShooter(newShooter)
        do {
            let isUnnamed = name.allSatisfy(\.isWhitespace)
            let saved = try store.savePlan(plan, name: isUnnamed ? match?.name ?? standardName : name, of: match)
            dismiss()
            whenDone(saved)
        } catch {
            self.error = error
        }
    }
}

private struct ShooterRow: View {
    @Binding var shooter: MatchShooter

    var body: some View {
        HStack {
            TextField("Name", text: $shooter.name)
                .limited($shooter.name, to: RunNames.longest)
                .textContentType(.name)
            Menu {
                Picker("Division", selection: $shooter.division) {
                    Text("None").tag(Division?.none)
                    ForEach(Division.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag(Division?.some($0)) }
                }
                if allowsMajor {
                    Picker("Power", selection: $shooter.isMajor) {
                        Text("Minor").tag(false)
                        Text("Major").tag(true)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    shooter.division.map { Text(verbatim: $0.rawValue) } ?? Text("Division")
                    if allowsMajor, shooter.isMajor { Text("Major") }
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.footnote)
                .lineLimit(1)
                .frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
        }
    }

    private var allowsMajor: Bool { shooter.division.map { $0.rules.minimumPowerFactorForMajor != nil } ?? true }
}

private struct StageSection: View {
    @Binding var stage: MatchStage
    let isOnly: Bool

    var body: some View {
        Section {
            count("Paper targets", $stage.paper, 0...MatchStage.mostTargets, "paper-targets")
            if stage.paper > 0 { count("Hits on each paper", $stage.hitsPerPaper, MatchStage.hits, "hits-per-paper") }
            count("Steel targets", $stage.steel, 0...MatchStage.mostTargets, "steel-targets")
            count("No-shoots", $stage.noShoots, 0...MatchStage.mostTargets, "no-shoots")
        } header: {
            isOnly ? Text("Targets") : Text("Stage \(stage.number)")
        } footer: {
            stage.rounds > 0
                ? Text("At least \(stage.rounds) rounds, \(stage.maximumPoints) points")
                : Text("Add at least one paper or steel target.")
        }
    }

    private func count(_ title: LocalizedStringKey, _ value: Binding<Int>, _ range: ClosedRange<Int>, _ id: String) -> some View {
        Stepper(value: value, in: range) {
            LabeledContent(title) { Text(verbatim: "\(value.wrappedValue)").monospacedDigit().foregroundStyle(.primary) }
        }
        .accessibilityIdentifier(id)
    }
}

extension View {
    func saveError(_ error: Binding<(any Error)?>) -> some View {
        alert(
            "Your change couldn't be saved",
            isPresented: Binding { error.wrappedValue != nil } set: { if !$0 { error.wrappedValue = nil } },
            presenting: error.wrappedValue
        ) { _ in
            Button("OK") {}
        } message: { Text(verbatim: $0.localizedDescription) }
    }
}

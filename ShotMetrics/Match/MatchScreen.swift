import ShotMetricsCore
import SwiftData
import SwiftUI

/// A match while it is shot: who is next, and how it went for those before.
struct MatchScreen: View {
    /// A shooter on a stage, to film or to score.
    struct Turn: Identifiable {
        let shooter: MatchShooter
        let stage: MatchStage
        /// Already filmed, and only waits for its score.
        var session: Session?
        var id: String { "\(shooter.id) \(stage.number)" }
    }

    let match: MatchRecord
    let store: SessionStore
    let makeRecorder: () -> RecorderModel
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]
    @State private var stageNumber = 1
    /// Coming back from the results must not move to another stage.
    @State private var hasChosenStage = false
    @State private var turn: Turn?
    @State private var reshooting: Turn?
    @State private var choosing: Turn?
    /// A video was chosen for it. Scored when the list of videos has gone, as only one screen can be shown at a time.
    @State private var chosen: Turn?
    @State private var isEditing = false
    @State private var isShowingResults = false
    @State private var error: (any Error)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let plan = try? store.plan(of: match) {
                    content(plan)
                } else {
                    ContentUnavailableView(
                        "This match can't be opened", systemImage: "exclamationmark.triangle",
                        description: Text("Its sessions are still in the library.")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(Text(verbatim: match.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .saveError($error)
    }

    private var runs: [MatchRun] { sessions.filter { $0.matchID == match.id }.compactMap(\.matchRun) }

    /// Those that aren't a result, or in another match.
    private var free: [Session] { sessions.filter { $0.matchID == nil || ($0.matchID == match.id && $0.matchShooterID == nil) } }

    private func content(_ plan: MatchPlan) -> some View {
        let stage = plan.stages.first { $0.number == stageNumber } ?? plan.stages[0]
        return List {
            Group {
                if plan.stages.count > 1 { stages(plan) }
                Section { next(plan, stage) }
                Section("Shooters") {
                    ForEach(plan.shooters) { shooter in row(shooter, stage, plan) }
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Results", systemImage: "list.number") { isShowingResults = true }.accessibilityIdentifier("match-results")
                Button("Edit the match", systemImage: "pencil") { isEditing = true }.accessibilityIdentifier("edit-match")
            }
        }
        .onAppear {
            guard !hasChosenStage else { return }
            hasChosenStage = true
            stageNumber = firstUnfinished(plan) ?? stageNumber
        }
        .navigationDestination(isPresented: $isShowingResults) {
            MatchResultsView(name: match.name, plan: plan, runs: runs, stage: plan.stages.count == 1 ? stage.number : nil)
        }
        .sheet(isPresented: $isEditing) {
            MatchSetupView(store: store, sessions: sessions, match: match, plan: plan) { _ in }
        }
        .sheet(item: $choosing) {
            turn = chosen
            chosen = nil
        } content: { turn in
            SessionChooser(sessions: free, store: store) { assign($0, turn) }
        }
        .fullScreenCover(item: $turn) { turn in
            TurnView(turn: turn, match: match, store: store, makeRecorder: makeRecorder) { finished(stage) }
        }
        .alert(
            "Shoot again?", isPresented: Binding { reshooting != nil } set: { if !$0 { reshooting = nil } }, presenting: reshooting
        ) { again in
            Button("Shoot again") { turn = again }
            Button("Cancel", role: .cancel) {}
        } message: { again in
            Text("The new run replaces the result of \(again.shooter.name). The earlier video stays in the library.")
        }
    }

    private func stages(_ plan: MatchPlan) -> some View {
        Section {
            Picker("Stage", selection: $stageNumber) {
                ForEach(plan.stages) { stage in
                    // A check mark tells which are done.
                    Label("Stage \(stage.number)", systemImage: plan.isFinished(stage.number, runs: runs) ? "checkmark" : "circle.dotted")
                        .tag(stage.number)
                }
            }
            .frame(minHeight: 44)
            .accessibilityValue(Text("Stage \(stageNumber)"))
            .accessibilityIdentifier("match-stage")
        }
    }

    // MARK: The next one

    @ViewBuilder private func next(_ plan: MatchPlan, _ stage: MatchStage) -> some View {
        if let unscored = plan.shooters.lazy.compactMap({ unscoredTurn($0, stage, plan) }).first {
            card("Waiting for a score", unscored.shooter) {
                large("Enter the score", "checklist") { turn = unscored }.accessibilityIdentifier("score-next")
            }
        } else if let shooter = plan.next(on: stage.number, after: runs) {
            card("Next shooter", shooter) {
                large("Record", "video.fill") { turn = Turn(shooter: shooter, stage: stage) }.accessibilityIdentifier("record-next")
            }
        } else {
            VStack(spacing: 12) {
                Label("Everybody has shot", systemImage: "flag.checkered").font(.title3.weight(.semibold))
                if let following = firstUnfinished(plan) {
                    large("Go on with stage \(following)", "arrow.right") { stageNumber = following }
                } else {
                    large("Show the results", "list.number") { isShowingResults = true }
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
    }

    private func card(
        _ title: LocalizedStringKey, _ shooter: MatchShooter, @ViewBuilder action: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(verbatim: shooter.name).font(.largeTitle.weight(.bold)).lineLimit(2).minimumScaleFactor(0.6)
                if let division = shooter.division { Text(verbatim: division.rawValue).font(.subheadline) }
            }
            action()
        }
        .padding(.vertical, 8)
    }

    private func large(_ title: LocalizedStringKey, _ icon: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity, minHeight: 44) }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Theme.onAccent)
    }

    // MARK: Everybody

    private func row(_ shooter: MatchShooter, _ stage: MatchStage, _ plan: MatchPlan) -> some View {
        let run = plan.run(of: shooter.id, on: stage.number, in: runs)
        let turn = Turn(shooter: shooter, stage: stage, session: run.flatMap { run in sessions.first { $0.id == run.session } })
        return Menu {
            if run != nil {
                Button("Enter the score", systemImage: "checklist") { self.turn = turn }
                Button("Shoot again", systemImage: "video") { reshooting = Turn(shooter: shooter, stage: stage) }
            } else {
                Button("Record", systemImage: "video") { self.turn = turn }
            }
            Button("Choose a video from the library", systemImage: "film") { choosing = Turn(shooter: shooter, stage: stage) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: run == nil ? "circle" : run?.isScored == true ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(.title3)
                    .foregroundStyle(run == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: shooter.name).font(.headline).lineLimit(2)
                    status(run).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "ellipsis").foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityIdentifier("match-shooter")
    }

    private func status(_ run: MatchRun?) -> Text {
        guard let run else { return Text("Hasn't shot yet") }
        guard run.isScored, let time = run.result.total, let factor = run.result.hitFactor else { return Text("Score missing") }
        return Text("\(time.localizedText) s, \(run.result.points) points, HF \(factor.fourDecimals)")
    }

    // MARK: Changes

    private func unscoredTurn(_ shooter: MatchShooter, _ stage: MatchStage, _ plan: MatchPlan) -> Turn? {
        guard let run = plan.run(of: shooter.id, on: stage.number, in: runs), !run.isScored,
              let session = sessions.first(where: { $0.id == run.session }) else { return nil }
        return Turn(shooter: shooter, stage: stage, session: session)
    }

    private func firstUnfinished(_ plan: MatchPlan) -> Int? {
        let runs = runs
        return plan.stages.first { !plan.isFinished($0.number, runs: runs) }?.number
    }

    /// Asks the store, because the list of sessions on screen isn't updated yet.
    private func finished(_ stage: MatchStage) {
        guard let plan = try? store.plan(of: match), let runs = try? store.runs(in: match.id) else { return }
        if plan.stages.allSatisfy({ plan.isFinished($0.number, runs: runs) }) { isShowingResults = true }
    }

    private func assign(_ session: Session, _ place: Turn) {
        do {
            try store.assign(session, to: place.shooter, stage: place.stage.number, in: match)
            chosen = Turn(shooter: place.shooter, stage: place.stage, session: session)
            choosing = nil
        } catch {
            self.error = error
        }
    }
}

/// Sets up a match and opens it, on top of the library.
struct MatchPresentation: ViewModifier {
    @Binding var isMaking: Bool
    @Binding var open: MatchRecord?
    let sessions: [Session]
    let store: SessionStore
    let makeRecorder: () -> RecorderModel
    @State private var made: MatchRecord?

    func body(content: Content) -> some View {
        content
            // Opened when the sheet has gone, as only one of them can be shown at a time.
            .sheet(isPresented: $isMaking) {
                if let made { open = made }
                made = nil
            } content: {
                MatchSetupView(store: store, sessions: sessions) { made = $0 }
            }
            .fullScreenCover(item: $open) { MatchScreen(match: $0, store: store, makeRecorder: makeRecorder) }
    }
}

/// Films a shooter, and goes straight on to the score.
private struct TurnView: View {
    @State var turn: MatchScreen.Turn
    let match: MatchRecord
    let store: SessionStore
    let whenScored: () -> Void
    @State private var recorder: RecorderModel?
    @State private var error: (any Error)?
    @Environment(\.dismiss) private var dismiss

    init(
        turn: MatchScreen.Turn, match: MatchRecord, store: SessionStore, makeRecorder: () -> RecorderModel,
        whenScored: @escaping () -> Void
    ) {
        _turn = State(initialValue: turn)
        self.match = match
        self.store = store
        self.whenScored = whenScored
        _recorder = State(initialValue: turn.session == nil ? makeRecorder() : nil)
    }

    var body: some View {
        Group {
            if let session = turn.session {
                MatchScoreView(turn: turn, session: session, store: store) {
                    dismiss()
                    whenScored()
                }
            } else if let recorder {
                RecorderView(model: recorder, title: turn.shooter.name) { session in
                    do {
                        try store.assign(session, to: turn.shooter, stage: turn.stage.number, in: match)
                        turn.session = session
                    } catch {
                        self.error = error
                    }
                }
            }
        }
        // The video is in the library, and can be chosen from there.
        .saveError($error)
    }
}

/// Picks a run that was filmed outside the match, such as with another phone.
private struct SessionChooser: View {
    let sessions: [Session]
    let store: SessionStore
    let choose: (Session) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(sessions) { session in
                Button { choose(session) } label: {
                    HStack(spacing: 12) {
                        SessionThumbnail(id: session.id, folders: store.folders).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: session.record.listName).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(verbatim: session.createdAt.dayAndTime).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.surface)
            }
            .overlay { if sessions.isEmpty { ContentUnavailableView("No other videos in the library", systemImage: "film") } }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Choose a video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

extension Double {
    /// How hit factors and stage points are written.
    var fourDecimals: String { formatted(.number.precision(.fractionLength(4))) }
}

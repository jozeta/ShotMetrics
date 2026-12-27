import ShotMetricsCore
import SwiftUI

enum EditedMatch: Identifiable {
    case new(startingWith: UUID)
    case existing(RunMatch)

    var id: UUID {
        switch self {
        case .new(let session): session
        case .existing(let match): match.id
        }
    }
}

/// The name of a match, and which runs are its stages.
struct MatchView: View {
    private struct Member: Identifiable, Equatable {
        let id: UUID
        var stage: Int?
    }

    let sessions: [Session]
    let store: SessionStore
    private let match: UUID
    private let isNew: Bool
    @State private var name: String
    @State private var members: [Member]
    @State private var hasChanges = false
    @State private var error: (any Error)?
    @Environment(\.dismiss) private var dismiss

    init(edited: EditedMatch, sessions: [Session], store: SessionStore) {
        self.sessions = sessions
        self.store = store
        switch edited {
        case .new(let first):
            match = UUID()
            isNew = true
            _name = State(initialValue: "")
            _members = State(initialValue: [Member(id: first, stage: 1)])
        case .existing(let known):
            match = known.id
            isNew = false
            _name = State(initialValue: known.name)
            let runs = RunMatch.inOrder(sessions.filter { $0.matchID == known.id }.map(\.record))
            _members = State(initialValue: runs.map { Member(id: $0.id, stage: $0.stage) })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        TextField("Name of the match", text: $name)
                            .limited($name, to: RunNames.longest)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("match-name")
                    }
                    Section {
                        ForEach($members) { $member in
                            if let session = session(member.id) { row(session, $member) }
                        }
                    } header: {
                        Text("Stages")
                    } footer: {
                        if members.isEmpty { Text("Add at least one session.") }
                    }
                    if !others.isEmpty {
                        Section("Add sessions") {
                            ForEach(others) { session in
                                Button { add(session) } label: {
                                    HStack(spacing: 12) {
                                        about(session)
                                        Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(Theme.accent)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("add-to-match")
                            }
                        }
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(isNew ? "New match" : "Edit the match")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.allSatisfy(\.isWhitespace) || members.isEmpty)
                        .accessibilityIdentifier("save-match")
                }
            }
            .onChange(of: name) { hasChanges = true }
            .onChange(of: members) { hasChanges = true }
            // A swipe down would lose what was written.
            .interactiveDismissDisabled(hasChanges)
            .alert(
                "Your change couldn't be saved",
                isPresented: Binding { error != nil } set: { if !$0 { error = nil } }, presenting: error
            ) { _ in
                Button("OK") {}
            } message: { Text(verbatim: $0.localizedDescription) }
        }
    }

    private func row(_ session: Session, _ member: Binding<Member>) -> some View {
        HStack(spacing: 8) {
            about(session)
            Picker("Stage", selection: member.stage) { StageChoices() }
                .labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("choose-stage")
            Button { members.removeAll { $0.id == session.id } } label: {
                Label("Remove from the match", systemImage: "minus.circle").labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
    }

    private func about(_ session: Session) -> some View {
        let record = session.record
        return HStack(spacing: 12) {
            SessionThumbnail(id: session.id, folders: store.folders).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: record.name ?? record.date.dayAndTime).font(.subheadline.weight(.semibold)).lineLimit(2)
                if record.name != nil { Text(verbatim: record.date.dayAndTime).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func session(_ id: UUID) -> Session? { sessions.first { $0.id == id } }

    /// Those that aren't in another match.
    private var others: [Session] {
        let chosen = Set(members.map(\.id))
        return sessions.filter { !chosen.contains($0.id) && ($0.matchID == nil || $0.matchID == match) }
    }

    private func add(_ session: Session) {
        members.append(Member(id: session.id, stage: RunMatch.nextStage(after: members.map(\.stage))))
    }

    private func save() {
        do {
            try store.saveMatch(match, name: name, stages: Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0.stage) }))
            dismiss()
        } catch {
            self.error = error
        }
    }
}

import ShotMetricsCore
import SwiftUI

/// Which matches only show their name. Remembered between launches.
struct CollapsedMatches: RawRepresentable, Equatable {
    private(set) var ids: Set<UUID> = []

    init() {}

    init?(rawValue: String) { ids = Set(rawValue.split(separator: ",").compactMap { UUID(uuidString: String($0)) }) }

    var rawValue: String { ids.map(\.uuidString).sorted().joined(separator: ",") }

    mutating func toggle(_ match: UUID) {
        if ids.remove(match) == nil { ids.insert(match) }
    }
}

/// The name of a match, above its runs.
struct MatchHeader: View {
    let match: RunMatch
    /// Set up with shooters and targets.
    let isPlanned: Bool
    let count: Int
    let isOpen: Bool
    /// Not while searching, when everything that was found is shown.
    let canCollapse: Bool
    let toggle: () -> Void
    let edit: () -> Void
    let open: () -> Void
    let ungroup: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .foregroundStyle(Theme.accent)
                        .opacity(canCollapse ? 1 : 0)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: match.name).font(.headline).lineLimit(2)
                        Text("Sessions: \(count)").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canCollapse)
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("match")
            Menu {
                if isPlanned {
                    Button("Open the match", systemImage: "list.number", action: open)
                } else {
                    Button("Edit the match", systemImage: "pencil", action: edit)
                }
                Button("Ungroup", systemImage: "rectangle.3.group", role: .destructive, action: ungroup)
            } label: {
                Label("More", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("match-actions")
        }
    }
}

/// Puts a run in a match, or chooses its stage.
struct MatchMenu: View {
    let session: Session
    let matches: [RunMatch]
    let attempt: (() throws -> Void) -> Void
    let store: SessionStore
    let make: () -> Void

    var body: some View {
        if session.match != nil {
            // In a match with shooters, the stage is part of the result.
            if session.matchShooterID == nil {
                Menu("Stage", systemImage: "number") {
                    Picker("Stage", selection: Binding { session.record.stage } set: { stage in
                        attempt { try store.setStage(stage, of: session) }
                    }) {
                        StageChoices()
                    }
                }
            }
            Button("Remove from the match", systemImage: "rectangle.badge.minus") { attempt { try store.removeFromMatch(session) } }
        } else {
            Menu("Add to a match", systemImage: "rectangle.stack.badge.plus") {
                Button("New match…", systemImage: "plus", action: make)
                ForEach(matches) { match in
                    Button { attempt { try store.add(session, to: match) } } label: { Text(verbatim: match.name) }
                }
            }
        }
    }
}

struct StageChoices: View {
    var body: some View {
        Text("No stage").tag(Int?.none)
        ForEach(RunMatch.stages, id: \.self) { Text("Stage \($0)").tag(Int?.some($0)) }
    }
}

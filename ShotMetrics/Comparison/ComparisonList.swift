import ShotMetricsCore
import SwiftUI

/// What to show about comparisons.
enum ComparisonRequest: Identifiable {
    /// Those that are saved, and a way to make another.
    case list
    /// Chooses the run to compare this one with.
    case with(Session)

    var id: String {
        switch self {
        case .list: "list"
        case .with(let session): session.id.uuidString
        }
    }
}

/// Saved comparisons, or the choice of two runs for a new one.
struct ComparisonList: View {
    let request: ComparisonRequest
    let sessions: [Session]
    let comparisons: [ComparisonRecord]
    let store: SessionStore
    let open: (ComparisonRecord) -> Void
    @State private var chosen: [Session] = []
    @State private var error: (any Error)?
    @State private var needed: ProReason?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if case .list = request, !comparisons.isEmpty { saved }
                    Section {
                        ForEach(sessions.filter { !$0.videoIsRemoved }) { row($0) }
                    } header: {
                        Text("Choose two runs")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("The first one is A and the second one is B.")
                            FreeLeft(allowance: .comparisons, kept: comparisons.count)
                        }
                    }
                }
                .card()
            }
            .compactList()
            .background(Theme.background)
            .navigationTitle("Compare runs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Compare", action: compare).disabled(chosen.count != 2).accessibilityIdentifier("compare")
                }
            }
            .saveError($error)
            .sheet(item: $needed) { ProView(reason: $0) }
        }
        .onAppear { if case .with(let session) = request, chosen.isEmpty { chosen = [session] } }
    }

    private var saved: some View {
        Section("Saved comparisons") {
            ForEach(comparisons) { comparison in
                Button { open(comparison) } label: {
                    HStack {
                        Image(systemName: "rectangle.split.2x1").foregroundStyle(Theme.accent).accessibilityHidden(true)
                        Text(verbatim: "\(name(comparison.firstID)) – \(name(comparison.secondID))").lineLimit(2)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("saved-comparison")
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        do { try store.delete(comparison) } catch { self.error = error }
                    }
                }
            }
        }
    }

    private func name(_ id: UUID) -> String {
        guard let record = sessions.first(where: { $0.id == id })?.record else { return "–" }
        return record.shooter.isEmpty ? record.listName : "\(record.shooter), \(record.listName)"
    }

    private func row(_ session: Session) -> some View {
        let place = chosen.firstIndex(of: session)
        return Button { choose(session) } label: {
            HStack(spacing: 12) {
                SessionThumbnail(id: session.id, folders: store.folders).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: session.record.listName).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(verbatim: details(session))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let place { RunLetter(side: place == 0 ? .first : .second) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(place == nil ? [] : .isSelected)
        .accessibilityIdentifier("choose-run")
    }

    /// Without the date when that already is the name.
    private func details(_ session: Session) -> String {
        [session.shooter, session.createdAt.dayAndTime].filter { !$0.isEmpty && $0 != session.record.listName }.joined(separator: ", ")
    }

    private func choose(_ session: Session) {
        if let index = chosen.firstIndex(of: session) {
            chosen.remove(at: index)
        } else {
            // A third one takes the place of the last.
            chosen = chosen.prefix(1) + [session]
        }
    }

    private func compare() {
        guard chosen.count == 2 else { return }
        let isKnown = comparisons.contains { $0.includes(chosen[0].id) && $0.includes(chosen[1].id) }
        guard isKnown || ProStore.shared.entitlements.allowsOneMore(.comparisons, kept: comparisons.count) else {
            needed = .limit(.comparisons)
            return
        }
        do {
            open(try store.compare(chosen[0], with: chosen[1]))
        } catch {
            self.error = error
        }
    }
}

/// Chooses and shows comparisons on top of the library.
struct ComparisonPresentation: ViewModifier {
    @Binding var request: ComparisonRequest?
    @Binding var open: ComparisonRecord?
    let sessions: [Session]
    let comparisons: [ComparisonRecord]
    let store: SessionStore
    @State private var chosen: ComparisonRecord?

    func body(content: Content) -> some View {
        content
            // Opened when the sheet has gone, as only one of them can be shown at a time.
            .sheet(item: $request) {
                if let chosen { open = chosen }
                chosen = nil
            } content: { request in
                ComparisonList(request: request, sessions: sessions, comparisons: comparisons, store: store) {
                    chosen = $0
                    self.request = nil
                }
            }
            .fullScreenCover(item: $open) { record in
                if let model = ComparisonModel(record: record, sessions: sessions, store: store) { ComparisonView(model: model) }
            }
    }
}

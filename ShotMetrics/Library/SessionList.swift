import ShotMetricsCore
import SwiftUI

/// The saved runs, with search, filters and what can be done with each of them.
struct SessionList: View {
    let sessions: [Session]
    let store: SessionStore
    /// A run is played or described over the whole screen.
    @Binding var isCovered: Bool
    let open: (Session) -> Void
    @State private var query = LibraryQuery()
    @State private var period = Period.always
    @AppStorage("librarySort") private var savedSort = LibraryQuery.Sort.newest
    @State private var playing: Session?
    @State private var editing: Session?
    @State private var deleting: Session?
    @State private var problem: Problem?

    private struct Problem {
        let title: LocalizedStringKey
        let error: any Error
    }

    var body: some View {
        let records = sessions.map(\.record)
        let known = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        let found = query.apply(to: records).compactMap { known[$0.id] }
        List {
            Section {
                ForEach(found) { row($0) }
            } footer: {
                if !found.isEmpty { Text("Sessions: \(found.count) of \(sessions.count)").accessibilityIdentifier("session-count") }
            }
        }
        .scrollContentBackground(.hidden)
        .overlay { if found.isEmpty { nothingFound } }
        // At the top, because the bottom belongs to the record button.
        .searchable(text: $query.text, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("Name, shooter, drill, tag or note"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                FilterMenu(query: $query, period: $period, choices: RunChoices(records))
            }
        }
        .onAppear { query.sort = savedSort }
        .onChange(of: query.sort) { _, sort in savedSort = sort }
        .fullScreenCover(item: $playing) { SessionPlayer(model: EditorModel(session: $0, store: store)) }
        .sheet(item: $editing) { SessionDetailsView(session: $0, store: store, known: RunChoices(records)) }
        .onChange(of: playing != nil || editing != nil) { _, covers in isCovered = covers }
        .alert("Delete this session?", isPresented: isShown($deleting), presenting: deleting) { session in
            Button("Delete", role: .destructive) { delete(session) }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            let name = session.record.name ?? session.createdAt.dayAndTime
            Text("“\(name)” and its video are removed from the app. This can't be undone.")
        }
        .alert(problem.map { Text($0.title) } ?? Text(verbatim: ""), isPresented: isShown($problem), presenting: problem) { _ in
            Button("OK") {}
        } message: { Text(verbatim: $0.error.localizedDescription) }
    }

    private func isShown<Item>(_ item: Binding<Item?>) -> Binding<Bool> {
        Binding { item.wrappedValue != nil } set: { if !$0 { item.wrappedValue = nil } }
    }

    private var nothingFound: some View {
        ContentUnavailableView {
            Label("No sessions match", systemImage: "magnifyingglass")
        } actions: {
            Button("Show all sessions") {
                query.text = ""
                query.filter = RunFilter()
                period = .always
            }
        }
    }

    private func row(_ session: Session) -> some View {
        SessionRow(session: session, store: store) { open(session) } actions: { actions(session) }
        .listRowBackground(Theme.surface)
        .contextMenu { actions(session) }
        .swipeActions(allowsFullSwipe: false) {
            // Not with the destructive role, which takes the row away before the question is answered.
            Button("Delete", systemImage: "trash") { deleting = session }.tint(.red)
        }
    }

    @ViewBuilder private func actions(_ session: Session) -> some View {
        Button("Play", systemImage: "play") { playing = session }
        Button("Name and details", systemImage: "pencil") { editing = session }
        Button("Duplicate", systemImage: "plus.square.on.square") {
            do {
                try store.duplicate(session)
            } catch {
                problem = Problem(title: "The session couldn't be copied", error: error)
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = session }
    }

    private func delete(_ session: Session) {
        let id = session.id
        do {
            try store.delete(session)
            ThumbnailStore.standard.remove(id)
        } catch {
            problem = Problem(title: "The session couldn't be deleted", error: error)
        }
    }
}

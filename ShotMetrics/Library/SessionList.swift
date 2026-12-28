import ShotMetricsCore
import SwiftUI

/// The saved runs, with search, filters and what can be done with each of them.
struct SessionList: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let sessions: [Session]
    let matches: [MatchRecord]
    let store: SessionStore
    /// A run is played or described over the whole screen.
    @Binding var isCovered: Bool
    let openMatch: (MatchRecord) -> Void
    let compare: (Session) -> Void
    let open: (Session) -> Void
    @State private var query = LibraryQuery()
    @State private var period = Period.always
    @AppStorage("librarySort") private var savedSort = LibraryQuery.Sort.newest
    @State private var playing: Session?
    @State private var editing: Session?
    @State private var deleting: Session?
    @State private var losingVideo: Session?
    @State private var problem: Problem?
    @State private var editedMatch: EditedMatch?
    @State private var ungrouping: RunMatch?
    @State private var needed: ProReason?
    @AppStorage("collapsedMatches") private var collapsed = CollapsedMatches()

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
                if !isSearching {
                    ForEach(matchesWithoutRuns) { matchRows(RunMatch(id: $0.id, name: $0.name), []) }
                }
                ForEach(LibraryEntry.entries(of: found.map(\.record))) { entry in
                    switch entry {
                    case .run(let record): known[record.id].map { row($0).card() }
                    case .match(let match, let runs): matchRows(match, runs.compactMap { known[$0.id] })
                    }
                }
            } footer: {
                if !found.isEmpty { Text("Sessions: \(found.count) of \(sessions.count)").accessibilityIdentifier("session-count") }
            }
        }
        .compactList()
        .overlay { if found.isEmpty, isSearching { nothingFound } }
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
        .sheet(item: $needed) { ProView(reason: $0) }
        .sheet(item: $editedMatch) { MatchView(edited: $0, sessions: sessions, store: store) }
        .onChange(of: playing != nil || editing != nil || editedMatch != nil || needed != nil) { _, covers in isCovered = covers }
        .alert("Delete this session?", isPresented: isShown($deleting), presenting: deleting) { session in
            Button("Delete", role: .destructive) { delete(session) }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            let name = session.record.listName
            if store.hasComparisons(session) {
                Text("“\(name)”, its video and its comparisons are removed from the app. This can't be undone.")
            } else {
                Text("“\(name)” and its video are removed from the app. This can't be undone.")
            }
        }
        .modifier(RemoveVideoQuestion(session: $losingVideo, store: store) { error in
            problem = Problem(title: "The video couldn't be removed", error: error)
        })
        .alert("Ungroup this match?", isPresented: isShown($ungrouping), presenting: ungrouping) { match in
            Button("Ungroup", role: .destructive) { attempt { try store.ungroup(match.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { match in
            if planned(match) == nil {
                Text("The sessions in “\(match.name)” stay in the library, without their stage numbers.")
            } else {
                Text("""
                    The sessions in “\(match.name)” stay in the library, without their stage numbers. The list of shooters, the targets \
                    and the match results are removed. This can't be undone.
                    """)
            }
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

    /// A search shows everything it finds.
    private var isSearching: Bool { !query.text.allSatisfy(\.isWhitespace) || !query.filter.isEmpty }

    private func planned(_ match: RunMatch) -> MatchRecord? { matches.first { $0.id == match.id } }

    /// Set up, but nobody has shot yet.
    private var matchesWithoutRuns: [MatchRecord] {
        let used = Set(sessions.compactMap(\.matchID))
        return matches.filter { !used.contains($0.id) }
    }

    @ViewBuilder private func matchRows(_ match: RunMatch, _ runs: [Session]) -> some View {
        let isOpen = isSearching || !collapsed.ids.contains(match.id)
        MatchHeader(
            match: match, isPlanned: planned(match) != nil, count: runs.count, isOpen: isOpen, canCollapse: !isSearching
        ) {
            withAnimation(reducesMotion ? nil : .default) { collapsed.toggle(match.id) }
        } edit: {
            editedMatch = .existing(match)
        } open: {
            planned(match).map(openMatch)
        } ungroup: {
            ungrouping = match
        }
        .card()
        if isOpen, let planned = planned(match) {
            Button { openMatch(planned) } label: {
                Label("Shoot, score and results", systemImage: "list.number")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .compactRow()
            .listRowBackground(Theme.surface.overlay(alignment: .leading) { Theme.accent.frame(width: 4) })
            .accessibilityIdentifier("open-match")
        }
        if isOpen {
            ForEach(runs) { session in
                row(session).compactRow().listRowBackground(
                    // Tells which rows belong to the match.
                    Theme.surface.overlay(alignment: .leading) { Theme.accent.frame(width: 4) }
                )
            }
        }
    }

    private func row(_ session: Session) -> some View {
        SessionRow(session: session, store: store) { open(session) } actions: { actions(session) }
        .contextMenu { actions(session) }
        .swipeActions(allowsFullSwipe: false) {
            // Not with the destructive role, which takes the row away before the question is answered.
            Button("Delete", systemImage: "trash") { deleting = session }.tint(.red)
        }
    }

    /// Those that runs are added to by hand, the one with the newest run first. The others are filled by their shooters.
    private var joinable: [RunMatch] {
        var seen = Set(matches.map(\.id))
        return sessions.compactMap(\.match).filter { seen.insert($0.id).inserted }
    }

    @ViewBuilder private func actions(_ session: Session) -> some View {
        if !session.videoIsRemoved { Button("Play", systemImage: "play") { playing = session } }
        Button("Name and details", systemImage: "pencil") { editing = session }
        MatchMenu(session: session, matches: joinable, attempt: attempt, store: store) { group(session) }
        if !session.videoIsRemoved, sessions.count(where: { !$0.videoIsRemoved }) > 1 {
            Button("Compare with…", systemImage: "rectangle.split.2x1") { compare(session) }
        }
        Button("Duplicate", systemImage: "plus.square.on.square") {
            do {
                try store.duplicate(session)
            } catch {
                problem = Problem(title: "The session couldn't be copied", error: error)
            }
        }
        if session.canLoseVideo {
            Button("Remove the video", systemImage: "video.slash", role: .destructive) { losingVideo = session }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = session }
    }

    /// Starts a new match with a run.
    private func group(_ session: Session) {
        let kept = SessionStore.matchCount(sessions, matches)
        if ProStore.shared.entitlements.allowsOneMore(.matches, kept: kept) {
            editedMatch = .new(startingWith: session.id)
        } else {
            needed = .limit(.matches)
        }
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            problem = Problem(title: "Your change couldn't be saved", error: error)
        }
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

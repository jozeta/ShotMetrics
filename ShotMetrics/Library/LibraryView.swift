import SwiftData
import SwiftUI

/// The saved sessions, and where videos are imported. Searching and thumbnails come in a later phase.
struct LibraryView: View {
    let store: SessionStore
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]
    @State private var isShowingAbout = false
    @State private var path: [Session] = []
    @State private var importModel: ImportModel

    init(store: SessionStore) {
        self.store = store
        _importModel = State(initialValue: ImportModel(importer: VideoImporter(store: store)))
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "No sessions yet",
                        systemImage: "waveform",
                        description: Text("Your recorded and imported runs will show up here.")
                    )
                } else {
                    List(sessions) { session in
                        NavigationLink(value: session) { SessionRow(session: session) }
                            .listRowBackground(Theme.surface)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(Text(verbatim: "ShotMetrics"))
            .navigationDestination(for: Session.self) { session in
                ResultsView(model: ResultsModel(session: session, store: store))
            }
            .modifier(VideoImport(model: importModel) { path = [$0] })
            .toolbar {
                ImportMenu(model: importModel)
                #if DEBUG
                NavigationLink {
                    TestRecorderView()
                } label: {
                    Image(systemName: "hammer")
                }
                .accessibilityLabel(Text(verbatim: "Test recorder"))
                #endif
                Button("About", systemImage: "info.circle") { isShowingAbout = true }
                    .accessibilityIdentifier("about")
            }
            .sheet(isPresented: $isShowingAbout) { AboutView() }
        }
    }
}

private struct SessionRow: View {
    let session: Session

    var body: some View {
        VStack(alignment: .leading) {
            Text(session.createdAt, format: .dateTime.year().month().day())
                + Text(verbatim: " ")
                + Text(verbatim: session.createdAt.formatted(.verbatim(
                    "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                    timeZone: .current, calendar: .current
                )))
            if session.wasRecovered {
                Label("Recovered recording", systemImage: "arrow.counterclockwise")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 44)
    }
}

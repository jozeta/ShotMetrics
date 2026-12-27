import SwiftData
import SwiftUI

/// The saved sessions. For now a plain list; searching, thumbnails and playback come in a later phase.
struct LibraryView: View {
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]
    @State private var isShowingAbout = false

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "No sessions yet",
                        systemImage: "waveform",
                        description: Text("Your recorded and imported runs will show up here.")
                    )
                } else {
                    List(sessions) { session in
                        SessionRow(session: session)
                            .listRowBackground(Theme.surface)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(Text(verbatim: "ShotMetrics"))
            .toolbar {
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

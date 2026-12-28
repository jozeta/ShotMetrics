import ShotMetricsCore
import SwiftData
import SwiftUI

/// The saved sessions, and where new ones are filmed or imported.
struct LibraryView: View {
    let store: SessionStore
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]
    @Query(sort: \MatchRecord.createdAt, order: .reverse) private var matches: [MatchRecord]
    @Query(sort: \ComparisonRecord.createdAt, order: .reverse) private var comparisons: [ComparisonRecord]
    @State private var comparing: ComparisonRequest?
    @State private var openComparison: ComparisonRecord?
    @State private var isMakingMatch = false
    @State private var needed: ProReason?
    @State private var openMatch: MatchRecord?
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingSettings = false
    @State private var isRecording = false
    @State private var isShowingStatistics = false
    @State private var isListCovered = false
    @State private var path: [Session] = []
    @State private var importModel: ImportModel
    @State private var placeFinder: PlaceFinder
    @AppStorage(PlaceFinder.settingKey) private var findsPlaces = true
    @AppStorage(WelcomeView.key) private var hasSeenWelcome = false

    init(store: SessionStore) {
        self.store = store
        _importModel = State(initialValue: ImportModel(importer: VideoImporter(store: store)))
        _placeFinder = State(initialValue: Self.makePlaceFinder(store: store))
    }

    private var canCompare: Bool { sessions.count { !$0.videoIsRemoved } > 1 }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if sessions.isEmpty, matches.isEmpty {
                    ContentUnavailableView(
                        "No sessions yet",
                        systemImage: "waveform",
                        description: Text("Your recorded and imported runs will show up here.")
                    )
                } else {
                    SessionList(sessions: sessions, matches: matches, store: store, isCovered: $isListCovered) { openMatch = $0 } compare: {
                        comparing = .with($0)
                    } open: {
                        path = [$0]
                    }
                        // The names change with the setting.
                        .id(findsPlaces)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(Text(verbatim: "ShotMetrics"))
            .navigationDestination(for: Session.self) { session in
                EditorView(model: EditorModel(session: session, store: store))
            }
            .modifier(VideoImport(model: importModel) { if !isCovered { path = [$0] } })
            .safeAreaInset(edge: .bottom) {
                Button { isRecording = true } label: {
                    Label("Record a run", systemImage: "video.fill")
                        .font(.headline)
                        .frame(maxWidth: 400, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                // Its progress and errors would be hidden behind the camera.
                .disabled(importModel.isImporting)
                .accessibilityIdentifier("record-run")
            }
            .onChange(of: isCovered) { _, isCovered in
                if !isCovered { importShared(opensResult: path.isEmpty) }
            }
            .fullScreenCover(isPresented: $isRecording) {
                RecorderView(model: Self.makeRecorder(store: store)) { session in
                    isRecording = false
                    path = [session]
                }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                importShared(opensResult: true)
                findPlaces()
            }
            .onChange(of: sessions.count) { findPlaces() }
            .onChange(of: findsPlaces) { findPlaces() }
            .onChange(of: hasSeenWelcome) { findPlaces() }
            // Something may have been shared while another import was running.
            .onChange(of: importModel.isImporting) { _, isImporting in
                if !isImporting { importShared(opensResult: false) }
            }
            .toolbar {
                if !sessions.isEmpty {
                    Button("Statistics", systemImage: "chart.bar.xaxis") { isShowingStatistics = true }
                        .accessibilityIdentifier("statistics")
                }
                ImportMenu(model: importModel, canCompare: canCompare, makeMatch: makeMatch) { comparing = .list }
                Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
                    .accessibilityIdentifier("settings")
            }
            .modifier(MatchPresentation(isMaking: $isMakingMatch, open: $openMatch, sessions: sessions, store: store) {
                Self.makeRecorder(store: store)
            })
            .modifier(ComparisonPresentation(
                request: $comparing, open: $openComparison, sessions: sessions, comparisons: comparisons, store: store
            ))
            .sheet(isPresented: $isShowingSettings) { SettingsView() }
            .sheet(item: $needed) { ProView(reason: $0) }
            .sheet(isPresented: $isShowingStatistics) {
                StatisticsView(records: sessions.map(\.record)) { id in
                    isShowingStatistics = false
                    path = sessions.filter { $0.id == id }
                }
            }
        }
    }

    /// Something else fills the screen, and would hide the progress and the errors of an import.
    private var isCovered: Bool {
        isRecording || isShowingSettings || isShowingStatistics || isListCovered || isMakingMatch || openMatch != nil
            || comparing != nil || openComparison != nil || needed != nil
    }

    private func makeMatch() {
        let kept = SessionStore.matchCount(sessions, matches)
        if ProStore.shared.entitlements.allowsOneMore(.matches, kept: kept) { isMakingMatch = true } else { needed = .limit(.matches) }
    }

    /// - Parameter opensResult: false when the user is looking at something else that just opened.
    private func importShared(opensResult: Bool) {
        // Waits until the library can be seen again.
        guard !isCovered, let inbox = Self.inbox else { return }
        importModel.importShared(from: inbox) { session in
            if opensResult, !isCovered { path = [session] }
        }
    }

    private func findPlaces() {
        Task { await placeFinder.findPlaces() }
    }

    private static func makePlaceFinder(store: SessionStore) -> PlaceFinder {
        #if DEBUG
        // UI tests send nothing anywhere.
        if ProcessInfo.processInfo.arguments.contains("--in-memory-library") { return PlaceFinder(store: store) { false } }
        #endif
        return PlaceFinder(store: store)
    }

    private static var inbox: SharedInbox? {
        #if DEBUG
        // UI tests must not take videos that were really shared.
        if ProcessInfo.processInfo.arguments.contains("--in-memory-library") { return nil }
        #endif
        return .shared
    }

    private static func makeRecorder(store: SessionStore) -> RecorderModel {
        #if DEBUG
        // UI tests run in the simulator, which has no camera, and leave neither sounds nor settings behind.
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--fake-camera"), flag + 1 < arguments.count {
            let defaults = UserDefaults(suiteName: "fake-camera") ?? .standard
            defaults.removePersistentDomain(forName: "fake-camera")
            return RecorderModel(
                camera: FakeCamera(video: URL(filePath: arguments[flag + 1])), store: store,
                signal: SignalModel(player: SilentSignalPlayer(), defaults: defaults)
            )
        }
        #endif
        return RecorderModel(camera: PhoneCamera(), store: store)
    }
}

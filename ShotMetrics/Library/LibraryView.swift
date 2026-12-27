import ShotMetricsCore
import SwiftData
import SwiftUI

/// The saved sessions, and where new ones are filmed or imported.
struct LibraryView: View {
    let store: SessionStore
    @Query(sort: \Session.createdAt, order: .reverse) private var sessions: [Session]
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingAbout = false
    @State private var isRecording = false
    @State private var isShowingTrends = false
    @State private var isListCovered = false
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
                    SessionList(sessions: sessions, store: store, isCovered: $isListCovered) { path = [$0] }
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
                .padding()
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
                if phase == .active { importShared(opensResult: true) }
            }
            // Something may have been shared while another import was running.
            .onChange(of: importModel.isImporting) { _, isImporting in
                if !isImporting { importShared(opensResult: false) }
            }
            .toolbar {
                if !sessions.isEmpty {
                    Button("Trends", systemImage: "chart.xyaxis.line") { isShowingTrends = true }
                        .accessibilityIdentifier("trends")
                }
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
            .sheet(isPresented: $isShowingTrends) {
                TrendsView(records: sessions.map(\.record)) { id in
                    isShowingTrends = false
                    path = sessions.filter { $0.id == id }
                }
            }
        }
    }

    /// Something else fills the screen, and would hide the progress and the errors of an import.
    private var isCovered: Bool { isRecording || isShowingAbout || isShowingTrends || isListCovered }

    /// - Parameter opensResult: false when the user is looking at something else that just opened.
    private func importShared(opensResult: Bool) {
        // Waits until the library can be seen again.
        guard !isCovered, let inbox = Self.inbox else { return }
        importModel.importShared(from: inbox) { session in
            if opensResult, !isCovered { path = [session] }
        }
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

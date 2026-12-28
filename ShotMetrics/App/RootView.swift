import SwiftUI

/// Shows the library, or why it can't be shown.
struct RootView: View {
    @Bindable var model: AppModel
    @State private var isWelcoming = WelcomeView.isWanted

    var body: some View {
        library
            .task { await ProStore.shared.start() }
            .fullScreenCover(isPresented: $isWelcoming) {
                WelcomeView {
                    UserDefaults.standard.set(true, forKey: WelcomeView.key)
                    isWelcoming = false
                }
            }
    }

    @ViewBuilder private var library: some View {
        switch model.library {
        case .opening:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
                .task { model.openLibrary() }
        case .ready(let store):
            LibraryView(store: store)
                .modelContainer(store.container)
                .alert("Some recordings couldn't be repaired", isPresented: $model.hasRecoveryProblem) {
                    Button("OK") {}
                } message: {
                    Text("They are still on your phone. The app tries again the next time it starts.")
                }
        case .failed(let error):
            ContentUnavailableView {
                Label("Your library couldn't be opened", systemImage: "exclamationmark.triangle")
            } description: {
                Text("Nothing has been deleted. Free up some storage if the phone is full, then try again.")
                // The system's own explanation, useful when asking for help.
                Text(verbatim: error.localizedDescription).font(.footnote)
            } actions: {
                Button("Try again") { model.openLibrary() }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Theme.onAccent)
            }
            .background(Theme.background)
        }
    }
}

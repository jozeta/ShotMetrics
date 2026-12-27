import PhotosUI
import SwiftUI

struct ImportMenu: View {
    @Bindable var model: ImportModel
    /// There are two runs to compare.
    let canCompare: Bool
    let makeMatch: () -> Void
    let compare: () -> Void

    var body: some View {
        Menu("Add", systemImage: "plus") {
            Button("New match", systemImage: "trophy", action: makeMatch)
                .accessibilityIdentifier("new-match")
            Button("Compare runs", systemImage: "rectangle.split.2x1", action: compare).disabled(!canCompare)
            Section("Import video") {
                Button("From Photos", systemImage: "photo.on.rectangle") { model.isChoosingFromPhotos = true }
                Button("From Files", systemImage: "folder") { model.isChoosingFromFiles = true }
            }
        }
        .disabled(model.isImporting)
        .accessibilityIdentifier("import")
    }
}

/// The system's pickers, the progress and the error message. The pickers need no permission, because the app only
/// gets the video that the user chooses.
struct VideoImport: ViewModifier {
    @Bindable var model: ImportModel
    let whenDone: (Session) -> Void
    @State private var photo: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            // The current encoding avoids a conversion, which could change the sound.
            .photosPicker(
                isPresented: $model.isChoosingFromPhotos, selection: $photo, matching: .videos,
                preferredItemEncoding: .current
            )
            .onChange(of: photo) { _, chosen in
                guard let chosen else { return }
                photo = nil
                model.importFromPhotos(chosen, whenDone: whenDone)
            }
            .fileImporter(isPresented: $model.isChoosingFromFiles, allowedContentTypes: [.movie]) { result in
                model.importFromFiles(result, whenDone: whenDone)
            }
            .overlay {
                if model.isImporting {
                    VStack(spacing: 16) {
                        ProgressView("Importing video…")
                        Button("Cancel") { model.cancel() }
                            .frame(minHeight: 44)
                    }
                    .padding(24)
                    .background(Theme.surface, in: .rect(cornerRadius: 16))
                }
            }
            .alert(
                "Import failed", isPresented: Binding { model.failure != nil } set: { if !$0 { model.failure = nil } },
                presenting: model.failure
            ) { _ in
                Button("OK") {}
            } message: { Text($0) }
    }
}

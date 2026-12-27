import CoreTransferable
import ShotMetricsCore
import SwiftUI
import UniformTypeIdentifiers

/// Shows the result as a picture and shares it.
struct ResultPictureView: View {
    let editor: EditorModel
    let name: String
    @State private var hasVideo = true
    @State private var showsScores: Bool
    @State private var data: Data?
    @State private var hasFailed = false
    @Environment(\.dismiss) private var dismiss

    /// Starts with the scoring as it is in the video.
    init(editor: EditorModel, name: String) {
        self.editor = editor
        self.name = name
        _showsScores = State(initialValue: editor.template.showsScores)
    }

    private struct Choice: Equatable {
        let hasVideo: Bool
        let showsScores: Bool
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                picture
                Toggle("Show scoring", isOn: $showsScores)
                Toggle("Video behind", isOn: $hasVideo).accessibilityIdentifier("video-behind")
                if let data {
                    ShareLink(item: ResultFile(data: data, name: name), preview: SharePreview(name)) {
                        Label("Share", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: 400, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Theme.onAccent)
                    .accessibilityIdentifier("share-result")
                }
            }
            .padding()
            .background(Theme.background)
            .navigationTitle("Result")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task(id: Choice(hasVideo: hasVideo, showsScores: showsScores)) { await draw() }
    }

    @ViewBuilder private var picture: some View {
        Group {
            if let image = data.flatMap(UIImage.init(data:)) {
                Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 8))
                    .accessibilityLabel("Result")
                    .accessibilityIdentifier("result-picture")
            } else if hasFailed {
                Label("The picture couldn't be made. Try without the video behind.", systemImage: "exclamationmark.triangle.fill")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func draw() async {
        let picture = ResultPicture(
            run: editor.run, showsScores: showsScores, source: hasVideo ? editor.source : nil
        )
        let made = try? await picture.jpeg()
        // Another choice was made in the meantime, and has its own picture.
        guard !Task.isCancelled else { return }
        data = made
        hasFailed = made == nil
    }
}

private struct ResultFile: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { $0.data }.suggestedFileName { "\($0.name).jpg" }
    }
}

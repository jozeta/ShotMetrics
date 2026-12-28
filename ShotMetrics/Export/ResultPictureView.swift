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
    /// What `data` was made for. After a change, the old picture stays until the new one is ready, but can't be shared.
    @State private var drawn: Choice?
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

    private var choice: Choice { Choice(hasVideo: hasVideo, showsScores: showsScores) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                picture
                Toggle("Show scoring", isOn: $showsScores)
                if editor.source != nil { Toggle("Video behind", isOn: $hasVideo).accessibilityIdentifier("video-behind") }
                if let data {
                    ShareLink(item: ResultFile(data: data, name: name), preview: SharePreview(name)) {
                        Label("Share", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: 400, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(drawn != choice)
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
        .task(id: choice) { await draw(choice) }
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

    private func draw(_ choice: Choice) async {
        let picture = ResultPicture(
            run: editor.run, showsScores: choice.showsScores, source: choice.hasVideo ? editor.source : nil
        )
        let made = try? await picture.jpeg()
        // Another choice was made in the meantime, and has its own picture.
        guard !Task.isCancelled else { return }
        data = made
        drawn = choice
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

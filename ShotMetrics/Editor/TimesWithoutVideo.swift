import ShotMetricsCore
import SwiftUI

/// A run whose video was removed. It can still be scored, and its result shared.
struct TimesWithoutVideo: View {
    let model: EditorModel
    @Binding var isShowingDetails: Bool
    @State private var isShowingResult = false

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Label("The video has been removed", systemImage: "video.slash").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Result", systemImage: "photo") { isShowingResult = true }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("result")
            }
            .padding(.horizontal, 16)
            if model.isScoring { ScoreStrip(model: model).padding(.horizontal, 10) }
            ShotList(model: model, isShowingDetails: $isShowingDetails)
        }
        .sheet(isPresented: $isShowingResult) {
            ResultPictureView(editor: model, name: ExportName.make(from: model.exportNames))
        }
    }
}

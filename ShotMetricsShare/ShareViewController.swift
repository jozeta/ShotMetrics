import ShotMetricsCore
import SwiftUI
import UniformTypeIdentifiers

/// Shown when the user picks ShotMetrics in another app's share menu.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        let screen = UIHostingController(rootView: ShareView(model: model) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(screen)
        screen.view.frame = view.bounds
        screen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(screen.view)
        screen.didMove(toParent: self)

        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        model.save(items.flatMap { $0.attachments ?? [] })
    }
}

@MainActor
@Observable
final class ShareModel {
    enum State { case saving, saved, failed }

    private(set) var state = State.saving
    private var remaining = 0
    private var hasFailed = false

    func save(_ attachments: [NSItemProvider]) {
        let videos = attachments.filter { $0.hasItemConformingToTypeIdentifier(UTType.movie.identifier) }
        guard !videos.isEmpty, let inbox = SharedInbox.shared else {
            state = .failed
            return
        }
        remaining = videos.count
        for video in videos {
            _ = video.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] file, _ in
                // The system removes its file when this block ends, so the copy is made here.
                let isSaved = file.map { (try? inbox.add($0)) != nil } ?? false
                Task { @MainActor in self?.finishedOne(isSaved: isSaved) }
            }
        }
    }

    private func finishedOne(isSaved: Bool) {
        remaining -= 1
        hasFailed = hasFailed || !isSaved
        if remaining == 0 { state = hasFailed ? .failed : .saved }
    }
}

private struct ShareView: View {
    let model: ShareModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            switch model.state {
            case .saving:
                ProgressView("Sending to ShotMetrics…").controlSize(.large)
            case .saved:
                Label("Open ShotMetrics to see the times.", systemImage: "checkmark.circle")
            case .failed:
                Label(
                    "The video couldn't be sent. Open ShotMetrics and import it from there.",
                    systemImage: "exclamationmark.triangle"
                )
            }
            Button(model.state == .saving ? "Cancel" : "Done", action: close)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("close-share")
        }
        .font(.title3)
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

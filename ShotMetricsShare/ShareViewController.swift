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
            guard let self else { return }
            if model.state == .saving {
                model.cancel()
                extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            } else {
                extensionContext?.completeRequest(returningItems: nil)
            }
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
    enum State: Equatable {
        case saving, saved, failed
        /// Some of the videos couldn't be sent.
        case partlySaved(Int, total: Int)
    }

    private(set) var state = State.saving
    private var remaining = 0
    private var copies: [URL] = []
    private var loading: [Progress] = []
    private var isCancelled = false

    func save(_ attachments: [NSItemProvider]) {
        let videos = attachments.filter { $0.hasItemConformingToTypeIdentifier(UTType.movie.identifier) }
        guard !videos.isEmpty, let inbox = SharedInbox.shared else {
            state = .failed
            return
        }
        let total = videos.count
        remaining = total
        for video in videos {
            let progress = video.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [weak self] file, _ in
                // The system removes its file when this block ends, so the copy is made here.
                let copy = file.flatMap { try? inbox.add($0) }
                Task { @MainActor in self?.finishedOne(copy, of: total) }
            }
            loading.append(progress)
        }
    }

    func cancel() {
        isCancelled = true
        loading.forEach { $0.cancel() }
        copies.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func finishedOne(_ copy: URL?, of total: Int) {
        if isCancelled {
            // Finished just as the user cancelled.
            if let copy { try? FileManager.default.removeItem(at: copy) }
            return
        }
        if let copy { copies.append(copy) }
        remaining -= 1
        guard remaining == 0 else { return }
        state = copies.isEmpty ? .failed : copies.count == total ? .saved : .partlySaved(copies.count, total: total)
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
            case .partlySaved(let count, let total):
                Label(
                    "\(count) of \(total) videos were sent. Open ShotMetrics to see their times, and import the rest there.",
                    systemImage: "exclamationmark.triangle"
                )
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

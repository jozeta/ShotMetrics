import CoreImage
import ShotMetricsCore
import SwiftUI

/// The designs that come with the app, and the user's own.
struct TemplatePicker: View {
    let model: DesignerModel
    @State private var store = TemplateStore()
    @State private var naming: Naming?
    @State private var name = ""
    @State private var problem: String?
    @State private var isShowingPro = false
    @State private var deleting: OverlayTemplate?
    @Environment(\.dismiss) private var dismiss

    /// What the name being typed is for.
    private enum Naming {
        case save(OverlayTemplate)
        case rename(OverlayTemplate)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(builtIn, id: \.template.id) { template, name in
                        row(template, title: Text(verbatim: name)) {
                            Button("Duplicate", systemImage: "plus.square.on.square") { ask(.save(template), name) }
                        }
                    }
                } footer: {
                    Text("A template replaces the whole overlay of this video. You can undo it.")
                }
                Section("Your own") {
                    // A design for two runs says too little about one, and the other way round.
                    ForEach(store.templates.filter { $0.isForComparisons == isComparison }) { template in
                        row(template, title: Text(verbatim: template.name)) {
                            Button("Rename", systemImage: "pencil") { ask(.rename(template), template.name) }
                            Button("Duplicate", systemImage: "plus.square.on.square") { ask(.save(template), template.name) }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                if template.id == StandardOverlay.chosenID { deleting = template } else { delete(template) }
                            }
                        }
                    }
                    Button("Save this overlay as a template", systemImage: "square.and.arrow.down") { ask(.save(model.template), "") }
                        .frame(minHeight: 44)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Templates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .alert("Name of the template", isPresented: Binding { naming != nil } set: { if !$0 { naming = nil } }) {
                TextField("Name", text: $name)
                Button("Save") { finishNaming() }
                Button("Cancel", role: .cancel) {}
            }
        }
        .sheet(isPresented: $isShowingPro) { ProView(reason: .feature(.customTemplates)) }
        .alert(
            "Delete the overlay for new videos?",
            isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting
        ) { template in
            Button("Delete", role: .destructive) { delete(template) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Videos whose overlay you haven't changed also use it. They get the template Default instead.")
        }
        .alert("The template couldn't be saved", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            Button("OK") {}
        } message: { Text(verbatim: problem ?? "") }
    }

    private var isComparison: Bool { model.editor.sideNames != nil }

    private var builtIn: [(template: OverlayTemplate, name: String)] {
        guard let comparison = model.editor as? ComparisonModel else {
            return BuiltInTemplate.inOrder.map { ($0.template.using(.chosen), $0.name) }
        }
        return ComparisonTemplate.allCases.map {
            (comparison.document.arranged($0.template(for: comparison.document.arrangement)).using(.chosen), $0.name)
        }
    }

    private func row(_ template: OverlayTemplate, title: Text, @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: 12) {
            Button {
                model.use(template)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    TemplatePicture(template: template, aspect: model.aspect).accessibilityHidden(true)
                    title.frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            Menu("More", systemImage: "ellipsis.circle") { actions() }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .listRowBackground(Theme.surface)
    }

    private func delete(_ template: OverlayTemplate) {
        attempt { try store.delete(template) }
    }

    private func ask(_ purpose: Naming, _ start: String) {
        // Those that are saved already can be used, renamed and deleted by everybody.
        if case .save = purpose, !ProStore.shared.entitlements.allows(.customTemplates) {
            isShowingPro = true
            return
        }
        name = start
        naming = purpose
    }

    private func finishNaming() {
        attempt {
            switch naming {
            case .save(let template): try store.save(template, name: name)
            case .rename(let template): try store.rename(template, to: name)
            case nil: break
            }
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do {
            try action()
        } catch is TemplateStore.EmptyName {
            problem = String(localized: "Give it a name.")
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A small picture of a template, drawn the same way as in the video, with a made-up run.
struct TemplatePicture: View {
    let template: OverlayTemplate
    let aspect: OverlayAspect

    private static let height = 96.0
    private static let context = CIContext()

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 3) } else { Color.clear }
        }
        .frame(width: Self.height * min(aspect.ratio, 1.2), height: Self.height * min(1, 1.2 / aspect.ratio))
        .background(Theme.selection.gradient, in: .rect(cornerRadius: 6))
        .clipShape(.rect(cornerRadius: 6))
    }

    private var image: CGImage? {
        let width = Self.height * min(aspect.ratio, 1.2) * 3
        let frame = CGSize(width: width, height: width / aspect.ratio)
        // Right after a shot, so that everything shows.
        let scene = template.isForComparisons
            ? OverlayScene(at: 4.9, runs: Self.runs, template: template, aspect: aspect)
            : OverlayScene(at: 4.9, run: Self.run, template: template, aspect: aspect)
        guard let drawing = OverlayRenderer.standard.image(of: scene, in: frame) else { return nil }
        return Self.context.createCGImage(drawing, from: CGRect(origin: .zero, size: frame))
    }

    private static let run = made([2.5, 2.75, 3.6, 3.85, 4.7], "Kim Berg")
    private static let runs = ComparedRuns(
        first: run, second: made([2.6, 2.9, 3.7, 4.0, 4.85], "Robin Lind"),
        timeline: ComparisonTimeline(clips: BySide(first: 0...6, second: 0...6), sync: BySide(first: 1, second: 1), offset: 0),
        gaps: ShotGaps()
    )

    private static func made(_ shots: [Double], _ shooter: String) -> OverlayRun {
        let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        var document = SessionDocument()
        document.audio = audio
        document.markers.setBeep(at: audio.position(atAssetSeconds: 1))
        for (seconds, score) in zip(shots, [ShotScore.alpha, .charlie, .alpha, .delta, .alpha]) {
            let shot = document.markers.addShot(at: audio.position(atAssetSeconds: seconds))
            document.markers.setScore(score, for: shot)
        }
        return OverlayRun(
            document: document, names: .init(
                shooter: shooter, drill: "El Presidente", date: "2026-05-01", label: shooter
            ),
            division: .production, decimalSeparator: Locale.current.decimalSeparator ?? "."
        )
    }
}

import ShotMetricsCore
import SwiftUI

/// The template that new videos start with, chosen in Settings.
@MainActor
struct StandardOverlay {
    static let key = "standardOverlay"

    private let design: OverlayTemplate
    private let isBuiltIn: Bool

    /// The user's own templates have the fonts that the user gave them.
    var template: OverlayTemplate { isBuiltIn ? design.using(.chosen) : design }

    /// `nil` is the app's own standard.
    static var chosenID: UUID? {
        get { UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: key) }
    }

    static var chosen: StandardOverlay {
        // Reading the user's templates is only needed for one of them.
        builtIn(chosenID ?? BuiltInTemplate.standard.id) ?? find(in: TemplateStore())
    }

    /// Falls back to the app's own standard when the chosen one has been deleted.
    static func find(in store: TemplateStore) -> StandardOverlay {
        let standard = StandardOverlay(design: BuiltInTemplate.standard.template, isBuiltIn: true)
        guard let id = chosenID else { return standard }
        // One for two runs says too little about one.
        let own = store.templates.first { $0.id == id && !$0.isForComparisons }
        return builtIn(id) ?? own.map { StandardOverlay(design: $0, isBuiltIn: false) } ?? standard
    }

    private static func builtIn(_ id: UUID) -> StandardOverlay? {
        BuiltInTemplate.allCases.first { $0.id == id }.map { StandardOverlay(design: $0.template, isBuiltIn: true) }
    }

    /// - Parameter chosen: as it is stored.
    static func title(of chosen: String, in templates: [OverlayTemplate]) -> Text {
        let id = UUID(uuidString: chosen)
        if let own = templates.first(where: { $0.id == id }) { return Text(verbatim: own.name) }
        return Text((BuiltInTemplate.allCases.first { $0.id == id } ?? .standard).title)
    }
}

/// Every template with a picture of itself.
struct StandardOverlayChoice: View {
    @AppStorage(StandardOverlay.key) private var chosen = ""
    @State private var templates = TemplateStore().templates.filter { !$0.isForComparisons }

    var body: some View {
        List {
            Section {
                ForEach(BuiltInTemplate.inOrder, id: \.self) { row($0.template.using(.chosen), Text($0.title)) }
            }
            if !templates.isEmpty {
                Section("Your own") { ForEach(templates) { row($0, Text(verbatim: $0.name)) } }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Overlay for new videos")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ template: OverlayTemplate, _ title: Text) -> some View {
        let isChosen = template.id == current
        return Button { chosen = template.id.uuidString } label: {
            HStack(spacing: 12) {
                TemplatePicture(template: template, aspect: .portrait).accessibilityHidden(true)
                title.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").foregroundStyle(Theme.accent).opacity(isChosen ? 1 : 0).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .listRowBackground(Theme.surface)
    }

    private var current: UUID {
        let id = UUID(uuidString: chosen)
        let known = BuiltInTemplate.allCases.map(\.id) + templates.map(\.id)
        return id.flatMap { known.contains($0) ? $0 : nil } ?? BuiltInTemplate.standard.id
    }
}

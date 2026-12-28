import ShotMetricsCore
import SwiftUI

/// What the user writes about a run, so that it can be found again.
struct SessionDetailsView: View {
    let session: Session
    let store: SessionStore
    /// Tags used before, to choose from.
    let known: RunChoices
    @State private var details: SessionDetails
    /// Kept, because the session can change while this is open.
    @State private var opened: SessionDetails
    @State private var newTag = ""
    @State private var bytes: Int?
    @State private var tagsDontFit = false
    @State private var error: (any Error)?
    @Environment(\.dismiss) private var dismiss

    init(session: Session, store: SessionStore, known: RunChoices) {
        self.session = session
        self.store = store
        self.known = known
        _details = State(initialValue: SessionDetails(session))
        _opened = State(initialValue: SessionDetails(session))
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        LabeledContent("Name") {
                            TextField("Name", text: $details.title, prompt: Text("Optional"))
                                .multilineTextAlignment(.trailing)
                                .limited($details.title, to: RunNames.longest)
                                .accessibilityIdentifier("session-name")
                        }
                        .frame(minHeight: 44)
                        LabeledContent("Place") {
                            TextField("Place", text: $details.place, prompt: Text(verbatim: "–"))
                                .multilineTextAlignment(.trailing)
                                .limited($details.place, to: RunNames.longest)
                                .accessibilityIdentifier("session-place")
                        }
                        .frame(minHeight: 44)
                    }
                    NameFields(names: $details.names)
                    Section {
                        Picker("Division", selection: $details.division) {
                            Text("None").tag(Division?.none)
                            ForEach(Division.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag(Division?.some($0)) }
                        }
                        LabeledContent("Power") {
                            Text(verbatim: power)
                        }
                    }
                    tags
                    Section("Notes") {
                        TextField("Notes", text: $details.notes, axis: .vertical)
                            .lineLimit(3...12)
                            .limited($details.notes, to: SessionDetails.longestNotes)
                    }
                    Section {
                        LabeledContent("Filmed") { Text(verbatim: session.createdAt.dayAndTime) }
                        if session.videoIsRemoved {
                            LabeledContent("Video") { Text("Removed") }
                        } else if let bytes {
                            LabeledContent("Storage used") { Text(Int64(bytes), format: .byteCount(style: .file)) }
                        }
                    }
                }
                .card()
            }
            .compactList()
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("Name and details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).accessibilityIdentifier("save-details")
                }
            }
            .alert("The tag wasn't added", isPresented: $tagsDontFit) {
                Button("OK") {}
            } message: { Text("A run can have \(RunTags.most) tags with \(RunTags.longest) characters each.") }
            .task { bytes = await store.storageUsed(by: session.id) }
            // A swipe down would lose what was written.
            .interactiveDismissDisabled(details != opened || !newTag.isEmpty)
            .alert(
                "Your change couldn't be saved",
                isPresented: Binding { error != nil } set: { if !$0 { error = nil } }, presenting: error
            ) { _ in
                Button("OK") {}
            } message: { Text(verbatim: $0.localizedDescription) }
        }
    }

    private var tags: some View {
        Section("Tags") {
            ForEach(details.tags, id: \.self) { tag in
                HStack {
                    Text(verbatim: tag)
                    Spacer()
                    Button { details.tags.removeAll { $0 == tag } } label: {
                        Label("Remove \(tag)", systemImage: "xmark.circle.fill").labelStyle(.iconOnly).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
            HStack {
                TextField("New tag", text: $newTag)
                    .onSubmit { addTag() }
                    // Room for as many tags as a run can have.
                    .limited($newTag, to: RunTags.most * RunTags.longest)
                    .accessibilityIdentifier("new-tag")
                Button("Add") { addTag() }.buttonStyle(.borderless).disabled(RunTags.read(newTag).isEmpty)
            }
            .frame(minHeight: 44)
            let unused = known.tags.filter { !RunTags.clean(details.tags).contains($0) }
            if !unused.isEmpty, details.tags.count < RunTags.most {
                Menu("Tags used before") {
                    ForEach(unused, id: \.self) { tag in
                        Button { details.tags = RunTags.clean(details.tags + [tag]) } label: { Text(verbatim: tag) }
                    }
                }
            }
        }
    }

    /// As chosen under Score in the editor.
    private var power: String {
        guard let document = try? store.document(of: session) else { return "–" }
        let level = document.power.level(in: details.division, cylinderCapacity: document.cylinderCapacity)
        let name = level == .major ? "Major" : "Minor"
        return document.power.powerFactor.map { "\($0.value) \(name)" } ?? name
    }

    /// What doesn't fit stays in the field, so that nothing written is lost.
    @discardableResult
    private func addTag() -> Bool {
        guard let tags = RunTags.adding(newTag, to: details.tags) else {
            tagsDontFit = true
            return false
        }
        details.tags = tags
        newTag = ""
        return true
    }

    private func save() {
        // A tag that was written but not added is meant to be there.
        guard addTag() else { return }
        do {
            try store.save(details.catchingUp(with: session, since: opened), to: session)
            dismiss()
        } catch {
            self.error = error
        }
    }
}

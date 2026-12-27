import PhotosUI
import ShotMetricsCore
import SwiftUI

/// Everything in the overlay, with the topmost first, as it is stacked.
struct ElementList: View {
    @Bindable var model: DesignerModel
    @Binding var isChoosingTemplate: Bool
    @State private var isChoosingLogo = false

    var body: some View {
        List {
            Section {
                Toggle("Show scoring", isOn: $model.showsScores)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("show-scores")
                Toggle("Countdown to the beep", isOn: $model.showsCountdown)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("show-countdown")
            } header: {
                HStack {
                    Button("Templates", systemImage: "square.grid.2x2") { isChoosingTemplate = true }
                    Spacer()
                    addMenu
                }
                .buttonStyle(.bordered)
                .textCase(nil)
                .padding(.vertical, 6)
            }
            .listRowBackground(Theme.surface)
            Section { ownThings }
                .listRowBackground(Theme.surface)
            Section {
                ForEach(model.template.elements.reversed()) { element in
                    row(element)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                model.select(element.id)
                                model.removeSelected()
                            }
                        }
                }
            } footer: {
                Text("Tap an element here or in the video. Drag to move it, and pinch to resize and turn it.")
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .listSectionSpacing(.compact)
        .contentMargins(.top, 0)
        .modifier(LogoPicker(isPresented: $isChoosingLogo) { model.add(.logo, imageID: $0) })
        .accessibilityIdentifier("element-list")
    }

    /// What people add most, without having to look for it in the menu.
    private var ownThings: some View {
        HStack(spacing: 8) {
            quickAdd("Text", image: "textformat") { model.add(.text) }
            quickAdd("Date", image: "calendar") { model.add(.date) }
            quickAdd("Icon", image: "star") { model.add(.icon) }
            quickAdd("Picture", image: "photo") { isChoosingLogo = true }
        }
        .buttonStyle(.borderless)
    }

    private func quickAdd(_ title: LocalizedStringKey, image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: image)
                Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect)
        }
        .accessibilityLabel(Text("Add") + Text(verbatim: " ") + Text(title))
    }

    private func row(_ element: OverlayElement) -> some View {
        HStack {
            Button { model.select(element.id) } label: {
                HStack {
                    Text(element.kind.title)
                    if element.kind == .text {
                        Text(verbatim: element.text).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            Button(
                element.isHidden ? "Show" : "Hide", systemImage: element.isHidden ? "eye.slash" : "eye"
            ) { model.toggleHidden(element.id) }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .opacity(element.isHidden ? 0.6 : 1)
    }

    private var addMenu: some View {
        Menu("Add", systemImage: "plus") {
            ForEach(OverlayElement.Kind.allCases, id: \.self) { kind in
                Button(kind.title) {
                    if kind == .logo { isChoosingLogo = true } else { model.add(kind) }
                }
            }
        }
        .accessibilityIdentifier("add-element")
    }
}

/// Lets the user choose a picture in Photos, without giving the app access to the others.
struct LogoPicker: ViewModifier {
    @Binding var isPresented: Bool
    let whenAdded: (UUID) -> Void
    @State private var item: PhotosPickerItem?
    @State private var hasFailed = false

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $item, matching: .images)
            .onChange(of: item) { _, chosen in
                guard let chosen else { return }
                // So that the same picture can be chosen again.
                item = nil
                Task {
                    do {
                        guard let data = try await chosen.loadTransferable(type: Data.self) else { throw LogoStore.NotAPicture() }
                        whenAdded(try LogoStore.standard.add(data))
                    } catch {
                        hasFailed = true
                    }
                }
            }
            .alert("The picture couldn't be added", isPresented: $hasFailed) {
                Button("OK") {}
            } message: { Text("Try another picture, or free up some storage if the phone is full.") }
    }
}

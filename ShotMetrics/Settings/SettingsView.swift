import ShotMetricsCore
import SwiftUI

extension OverlayFonts {
    static let numbersKey = "overlayNumberFont", textsKey = "overlayTextFont"

    /// What the user has chosen in Settings.
    static var chosen: OverlayFonts {
        get {
            func font(_ key: String) -> OverlayStyle.Font {
                UserDefaults.standard.string(forKey: key).flatMap(OverlayStyle.Font.init(rawValue:)) ?? .system
            }
            return OverlayFonts(numbers: font(numbersKey), texts: font(textsKey))
        }
        set {
            UserDefaults.standard.set(newValue.numbers.rawValue, forKey: numbersKey)
            UserDefaults.standard.set(newValue.texts.rawValue, forKey: textsKey)
        }
    }
}

extension PlayAround {
    static let beforeKey = "secondsBeforeShot", afterKey = "secondsAfterShot", repeatsKey = "repeatsAroundShot"

    /// What the user has chosen in Settings.
    static var chosen: PlayAround {
        let settings = UserDefaults.standard
        return PlayAround(
            before: settings.object(forKey: beforeKey) as? Double ?? standard.before,
            after: settings.object(forKey: afterKey) as? Double ?? standard.after,
            repeats: settings.object(forKey: repeatsKey) as? Bool ?? standard.repeats
        )
    }
}

/// What applies to all of the app, as opposed to a single video.
struct SettingsView: View {
    @AppStorage(OverlayFonts.numbersKey) private var numbers = OverlayStyle.Font.system
    @AppStorage(OverlayFonts.textsKey) private var texts = OverlayStyle.Font.system
    @AppStorage(StandardOverlay.key) private var standardOverlay = ""
    @State private var templates = TemplateStore().templates
    @State private var export = StandardExport.chosen()
    @AppStorage(PlayAround.beforeKey) private var secondsBefore = PlayAround.standard.before
    @AppStorage(PlayAround.afterKey) private var secondsAfter = PlayAround.standard.after
    @AppStorage(PlayAround.repeatsKey) private var repeats = PlayAround.standard.repeats
    @AppStorage(PlaceFinder.settingKey) private var findsPlaces = true
    @State private var isShowingPro = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        NavigationLink { RecordingSettings() } label: { Text("Recording").frame(minHeight: 44) }
                            .accessibilityIdentifier("recording-settings")
                    } footer: {
                        Text("Lens, resolution, frames per second and the start signal.")
                    }
                    Section {
                        NavigationLink { StandardOverlayChoice() } label: {
                            LabeledContent("Overlay for new videos") { StandardOverlay.title(of: standardOverlay, in: templates) }
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("standard-overlay")
                    } footer: {
                        Text("Videos whose overlay you haven't changed follow it too.")
                    }
                    Section {
                        NavigationLink { StandardExportChoice(settings: $export) } label: {
                            LabeledContent("Export for new videos") {
                                // The names of shapes and resolutions are the same in every language, apart from "Original".
                                HStack(spacing: 8) {
                                    export.aspect.title
                                    Text(verbatim: export.resolution.title)
                                }
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("standard-export")
                    } footer: {
                        Text("What the video is for, its shape, resolution and format. You can still change them for each video.")
                    }
                    Section {
                        font("Times and numbers", $numbers, sample: "12" + (Locale.current.decimalSeparator ?? ".") + "34")
                            .accessibilityIdentifier("number-font")
                        font("Names and text", $texts, sample: "Bill drill").accessibilityIdentifier("text-font")
                    } header: {
                        Text("Standard fonts in the overlay")
                    } footer: {
                        Text("""
                            Used by the templates and by what you add to an overlay. Overlays you have already changed keep \
                            their fonts. You can still choose another font for each element.
                            """)
                    }
                    Section {
                        seconds("Before the shot", $secondsBefore).accessibilityIdentifier("seconds-before")
                        seconds("After the shot", $secondsAfter).accessibilityIdentifier("seconds-after")
                        Picker("At the end", selection: $repeats) {
                            Text("Stop").tag(false)
                            Text("Loop").tag(true)
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("at-the-end")
                    } header: {
                        Text("Playing a shot")
                    } footer: {
                        Text("Tap the number of a shot in the timeline, and then play, to see what happened around it.")
                    }
                    Section {
                        Toggle("Show the place in the name", isOn: $findsPlaces).accessibilityIdentifier("finds-places")
                    } footer: {
                        Text("""
                            When a video says where it was filmed, that position, rounded to about a kilometre, is sent to \
                            Apple to get the name of the town. Nothing else leaves your phone. Turn this off to send nothing.
                            """)
                    }
                    Section {
                        Button { isShowingPro = true } label: {
                            LabeledContent { if ProStore.shared.hasBought { Text("Bought") } } label: { Text(verbatim: "ShotMetrics Pro") }
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                        }
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("settings-pro")
                    }
                    Section {
                        NavigationLink("About ShotMetrics") { AboutView() }.accessibilityIdentifier("about")
                    }
                    #if DEBUG
                    Section {
                        FreeVersionSwitch()
                        NavigationLink { TestRecorderView() } label: { Text(verbatim: "Test recorder") }
                    }
                    #endif
                }
                .card()
            }
            .compactList()
            .background(Theme.background)
            .navigationTitle("Settings")
            .onChange(of: export) { StandardExport.choose(export) }
            .sheet(isPresented: $isShowingPro) { ProView(reason: .curious) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func seconds(_ title: LocalizedStringKey, _ value: Binding<Double>) -> some View {
        Stepper(value: value, in: PlayAround.seconds, step: 0.5) {
            LabeledContent(title) { Text("\(value.wrappedValue.formatted()) s").monospacedDigit() }
        }
        .frame(minHeight: 44)
    }

    private func font(_ title: LocalizedStringKey, _ choice: Binding<OverlayStyle.Font>, sample: String) -> some View {
        NavigationLink {
            FontChoice(title: title, choice: choice, sample: sample)
        } label: {
            LabeledContent(title) { Text(choice.wrappedValue.title) }.frame(minHeight: 44)
        }
    }
}

/// Every font with a sample of itself.
private struct FontChoice: View {
    let title: LocalizedStringKey
    @Binding var choice: OverlayStyle.Font
    let sample: String
    /// Grows with the text size chosen on the phone.
    @ScaledMetric private var size = 24.0

    var body: some View {
        List(OverlayStyle.Font.allCases, id: \.self) { font in
            Button { choice = font } label: {
                HStack {
                    Text(font.title)
                    Spacer()
                    Text(verbatim: sample).font(Font(style(font).uiFont(size: size))).lineLimit(1).accessibilityHidden(true)
                    Image(systemName: "checkmark").foregroundStyle(Theme.accent).opacity(font == choice ? 1 : 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(font == choice ? .isSelected : [])
            .card()
        }
        .compactList()
        .background(Theme.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func style(_ font: OverlayStyle.Font) -> OverlayStyle {
        var style = OverlayStyle()
        style.font = font
        return style
    }
}

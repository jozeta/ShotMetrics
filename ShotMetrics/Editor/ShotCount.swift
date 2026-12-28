import ShotMetricsCore
import SwiftUI

/// Why the list has another number of shots than the user has said.
enum ShotCountProblem {
    case tooFewSounds, tooManyOfYourOwn
}

extension EditorModel {
    static let shotCounts = 1...200

    var shotCount: Int? { settings.shotCount }
    /// Those with a time, as in the list.
    var countedShots: Int { document.timing?.shots.count ?? document.markers.shots.count }

    var countProblem: ShotCountProblem? {
        guard let shotCount, countedShots != shotCount else { return nil }
        return countedShots < shotCount ? .tooFewSounds : .tooManyOfYourOwn
    }

    /// - Parameter count: `nil` lets the app decide.
    func setShotCount(_ count: Int?) {
        settings.shotCount = count.map { min(max($0, Self.shotCounts.lowerBound), Self.shotCounts.upperBound) }
        saveSettings()
    }
}

/// How many shots there were, and how carefully to listen when nobody knows.
struct DetectionSection: View {
    @Bindable var model: EditorModel

    var body: some View {
        Section {
            Toggle("I know how many shots there were", isOn: Binding { model.shotCount != nil } set: { isOn in
                model.setShotCount(isOn ? model.countedShots : nil)
            })
            .accessibilityIdentifier("knows-shot-count")
            if let count = model.shotCount {
                Stepper(value: Binding { count } set: { model.setShotCount($0) }, in: EditorModel.shotCounts) {
                    LabeledContent("Shots") { Text(verbatim: "\(count)").monospacedDigit() }
                }
                .accessibilityIdentifier("shot-count")
                if let problem = model.countProblem { warning(problem) }
            } else {
                SettingSlider(title: "Sensitivity", value: $model.settings.sensitivity, whenDone: model.saveSettings)
            }
            SettingSlider(title: "Echo filter", value: $model.settings.echoFilter, whenDone: model.saveSettings)
        } header: {
            Text("Detection")
        } footer: {
            if model.shotCount != nil {
                Text("The most likely sounds are chosen. Shots that you have moved, added or scored stay.")
            }
        }
    }

    private func warning(_ problem: ShotCountProblem) -> some View {
        Label {
            switch problem {
            case .tooFewSounds: Text("Only \(model.countedShots) were found. Add the others by hand.")
            case .tooManyOfYourOwn: Text("You have moved, added or scored \(model.countedShots) shots. Delete those that are wrong.")
            }
        } icon: { Image(systemName: "exclamationmark.triangle") }
            .font(.footnote)
            .accessibilityIdentifier("shot-count-problem")
    }
}

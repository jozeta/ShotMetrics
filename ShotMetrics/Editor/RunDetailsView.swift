import ShotMetricsCore
import SwiftUI

/// Names, division, power factor, penalties and official time. Applied together, as one step to undo.
struct RunDetailsView: View {
    let model: EditorModel
    @State private var details: RunDetails
    @Environment(\.dismiss) private var dismiss

    init(model: EditorModel) {
        self.model = model
        _details = State(initialValue: RunDetails(document: model.document, division: model.division, names: model.names))
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    NameFields(names: $details.names)
                    power
                    if let card = details.scoreCard { counted(card) } else { penalties }
                    time
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Score details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        model.apply(details)
                        dismiss()
                    }
                    .disabled(!details.isValid)
                }
            }
        }
    }

    private var power: some View {
        Section {
            Picker("Division", selection: $details.division) {
                Text("None").tag(Division?.none)
                // The same names in every language.
                ForEach(Division.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag(Division?.some($0)) }
            }
            Picker("Power", selection: $details.power) {
                Text("Minor").tag(RunDetails.Power.minor)
                Text("Major").tag(RunDetails.Power.major)
                Text("Measured").tag(RunDetails.Power.measured)
            }
            .pickerStyle(.segmented)
            if details.power == .measured {
                number("Bullet weight (grains)", text: $details.bulletWeight)
                number("Velocity", text: $details.velocity)
                Picker("Unit", selection: $details.velocityUnit) {
                    Text(verbatim: "ft/s").tag(RunDetails.VelocityUnit.feetPerSecond)
                    Text(verbatim: "m/s").tag(RunDetails.VelocityUnit.metresPerSecond)
                }
                .pickerStyle(.segmented)
                if let factor = details.selection?.powerFactor {
                    LabeledContent("Power factor") { Text(verbatim: "\(factor.value)").monospacedDigit() }
                }
            }
            if details.division?.rules.largestCylinderForMajor != nil {
                Picker("Rounds in the cylinder", selection: $details.cylinderCapacity) {
                    Text("Not set").tag(Int?.none)
                    ForEach(5...12, id: \.self) { Text(verbatim: "\($0)").tag(Int?.some($0)) }
                }
            }
        } footer: {
            if let selection = details.selection {
                scoredAs(selection)
            } else {
                Text("Enter the bullet weight and the velocity.")
            }
        }
    }

    /// Says how the run is scored, and why when that isn't what was chosen.
    private func scoredAs(_ selection: PowerSelection) -> Text {
        if let factor = selection.powerFactor {
            guard let division = details.division else { return Text("Choose a division to rate the power factor.") }
            switch factor.rating(in: division, cylinderCapacity: details.cylinderCapacity) {
            case .major: return Text("Scored as Major.")
            case .minor: return Text("Scored as Minor.")
            case .belowMinor: return Text("Below the limit for Minor in this division. Scored as Minor here.")
            }
        }
        let level = selection.level(in: details.division, cylinderCapacity: details.cylinderCapacity)
        if level == .minor, details.power == .major { return Text("Major isn't possible in this division. Scored as Minor.") }
        return level == .major ? Text("Scored as Major.") : Text("Scored as Minor.")
    }

    private func counted(_ card: ScoreCard) -> some View {
        Section {
            LabeledContent("Hits") {
                Text(verbatim: "A \(card.alpha)  C \(card.charlie)  D \(card.delta)").monospacedDigit()
            }
            if card.steel > 0 { LabeledContent("Steel") { Text(verbatim: "\(card.steel)").monospacedDigit() } }
            LabeledContent("Miss") { Text(verbatim: "\(card.misses)").monospacedDigit() }
            LabeledContent("No-shoot") { Text(verbatim: "\(card.noShoots)").monospacedDigit() }
            LabeledContent("Procedurals") { Text(verbatim: "\(card.procedurals)").monospacedDigit() }
            Button("Use the scores of the shots instead") { details.scoreCard = nil }.frame(minHeight: 44)
        } header: {
            Text("Counted on the targets")
        } footer: {
            Text("Entered in the match, and used instead of the score of each shot.")
        }
    }

    private var penalties: some View {
        Section {
            count("Procedurals", $details.procedurals)
            count("Misses without a shot", $details.additionalMisses)
            count("Extra no-shoot hits", $details.additionalNoShoots)
        } header: {
            Text("Penalties")
        } footer: {
            Text("Each one costs 10 points.")
        }
    }

    private var time: some View {
        Section {
            number("Official time", text: $details.officialTime)
        } footer: {
            details.isTimeValid
                ? Text("Leave empty to use the last shot.")
                : Text("Enter a time in seconds, with at most two decimals.")
        }
    }

    private func count(_ title: LocalizedStringKey, _ value: Binding<Int>) -> some View {
        Stepper(value: value, in: 0...99) {
            LabeledContent(title) { Text(verbatim: "\(value.wrappedValue)").monospacedDigit() }
        }
    }

    private func number(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text(verbatim: "–"))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
        .frame(minHeight: 44)
    }
}

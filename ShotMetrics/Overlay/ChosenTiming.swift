import ShotMetricsCore
import SwiftUI

struct EndDelayStepper: View {
    let model: DesignerModel
    let element: OverlayElement

    var body: some View {
        Stepper(value: model.binding(element, \.endDelay), in: OverlayElement.endDelays, step: 0.5) {
            LabeledContent("Seconds after the last shot") {
                Text(element.endDelay, format: .number.precision(.fractionLength(1))).monospacedDigit()
            }
        }
        .accessibilityIdentifier("end-delay")
    }
}

/// When the hit factor or a disqualification is shown, and for how long.
struct ChosenTiming: View {
    let model: DesignerModel
    let element: OverlayElement
    let playback: Playback

    var body: some View {
        Section {
            Picker("Appears", selection: Binding { element.startSeconds != nil } set: { isChosen in
                if isChosen { start(at: here) } else { model.change { $0.startSeconds = nil } }
            }) {
                Text("After the last shot").tag(false)
                Text("At a time you choose").tag(true)
            }
            .accessibilityIdentifier("timing-appears")
            if let seconds = element.startSeconds {
                Stepper {
                    LabeledContent(fromBeep(seconds) == nil ? "Seconds into the video" : "Seconds after the beep") {
                        Text(fromBeep(seconds) ?? seconds, format: .number.precision(.fractionLength(2))).monospacedDigit()
                    }
                } onIncrement: { start(at: seconds + 0.1) } onDecrement: { start(at: seconds - 0.1) }
                    .accessibilityIdentifier("timing-start")
                Button("Use this place in the video", systemImage: "mappin.and.ellipse") { start(at: here) }
                    .disabled(abs(playback.seconds - shown(seconds)) < 0.02)
                    .accessibilityIdentifier("timing-here")
            } else {
                EndDelayStepper(model: model, element: element)
            }
        } header: {
            Text("When")
        } footer: {
            Text(element.startSeconds == nil
                ? "If the video ends soon after the last shot, it comes earlier."
                : "Play or drag to the right place in the video, and tap the button.")
        }
        Section {
            Toggle("Until the video ends", isOn: Binding { element.shownSeconds == nil } set: { isOn in
                model.change { $0.shownSeconds = isOn ? nil : 3 }
            })
            .accessibilityIdentifier("timing-until-end")
            if let length = element.shownSeconds {
                Stepper(value: Binding { length } set: { new in
                    model.change { $0.shownSeconds = new }
                }, in: OverlayElement.shownLengths, step: 0.5) {
                    LabeledContent("Seconds shown") {
                        Text(length, format: .number.precision(.fractionLength(1))).monospacedDigit()
                    }
                }
                .accessibilityIdentifier("timing-length")
            }
        } header: {
            Text("How long")
        }
    }

    /// In a comparison this is a place in the comparison, whichever run it is about.
    private var here: Double { playback.seconds }

    private func fromBeep(_ seconds: Double) -> Double? {
        if let comparison = (model.editor as? ComparisonModel)?.comparedRuns {
            return comparison.secondsFromBeep(of: element.side, atOutput: seconds)
        }
        return (model.editor as? EditorModel)?.run.secondsFromBeep(seconds)
    }

    /// Where the sign has come all the way in, so that the change can be seen. A short one is in its place half-way.
    private func shown(_ seconds: Double) -> Double {
        min(seconds + min(0.45, (element.shownSeconds ?? 1) / 2), model.editor.shownRange.upperBound)
    }

    private func start(at seconds: Double) {
        let range = model.editor.shownRange
        let seconds = max(range.lowerBound, min(seconds, range.upperBound - OverlayElement.leastSeconds))
        playback.pause()
        model.change { $0.startSeconds = seconds }
        playback.seek(to: shown(seconds))
    }
}

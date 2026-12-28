import ShotMetricsCore
import SwiftUI

/// How an element comes and goes, and when.
struct TimingPage: View {
    private enum Moment { case always, untilBeep, fromBeep, afterShot, afterLastShot }

    let model: DesignerModel
    let element: OverlayElement

    var body: some View {
        Section("Animation") {
            Picker("Animation", selection: model.binding(element, \.animation)) {
                ForEach(OverlayElement.Animation.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        // These have a time of their own.
        if element.isAtTheEnd { afterLastShot } else if element.kind != .countdown { when }
    }

    private var afterLastShot: some View {
        Section {
            Stepper(value: model.binding(element, \.endDelay), in: OverlayElement.endDelays, step: 0.5) {
                LabeledContent("Seconds after the last shot") {
                    Text(element.endDelay, format: .number.precision(.fractionLength(1))).monospacedDigit()
                }
            }
            .accessibilityIdentifier("end-delay")
        } header: {
            Text("When")
        } footer: {
            Text("It stays until the video ends. If the video ends before that, it isn't shown.")
        }
    }

    private var when: some View {
        Section {
            Picker("Show", selection: moment) {
                Text("Always").tag(Moment.always)
                Text("Until the beep").tag(Moment.untilBeep)
                Text("From the beep").tag(Moment.fromBeep)
                Text("Briefly after each shot").tag(Moment.afterShot)
                Text("After the last shot").tag(Moment.afterLastShot)
            }
            if case .afterShot(let seconds) = element.showing {
                VStack(alignment: .leading) {
                    LabeledContent("Seconds") {
                        Text(seconds, format: .number.precision(.fractionLength(1))).monospacedDigit()
                    }
                    Slider(value: Binding { seconds } set: { new in
                        model.change(isFinal: false) { $0.showing = .afterShot(seconds: new) }
                    }, in: 0.3...5, step: 0.1) { Text("Seconds") }
                }
            }
            if element.animation != .none {
                Toggle("Animate with every shot", isOn: model.binding(element, \.runsWithEveryShot))
            }
        } header: {
            Text("When")
        } footer: {
            if element.animation != .none, element.showing == .always, !element.runsWithEveryShot {
                Text("It is always there, so it only moves if it is animated with every shot.")
            }
        }
    }

    private var moment: Binding<Moment> {
        Binding {
            switch element.showing {
            case .always: .always
            case .untilBeep: .untilBeep
            case .fromBeep: .fromBeep
            case .afterShot: .afterShot
            case .afterLastShot: .afterLastShot
            }
        } set: { new in
            model.change { element in
                element.showing = switch new {
                case .always: .always
                case .untilBeep: .untilBeep
                case .fromBeep: .fromBeep
                case .afterShot: .afterShot(seconds: 1.5)
                case .afterLastShot: .afterLastShot
                }
            }
        }
    }
}

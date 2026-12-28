import ShotMetricsCore
import SwiftUI

/// Takes the times from a real shot timer, and shows what they would change before anything is changed.
struct TimerTimesView: View {
    let model: EditorModel
    @State private var text = ""
    /// What the times would change, and the text it was worked out for.
    @State private var answer: (text: String, result: Result<TimerMatch, TimerProblem>)?
    /// Such a text is never shown, because laying it out would stop the app for a while.
    @State private var wasTooLong = false
    @State private var needed: ProReason?
    @FocusState private var isWriting: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Never of an older text, which could be applied by mistake.
        let result = answer.flatMap { $0.text == text ? $0.result : nil }
        NavigationStack {
            Form {
                Group {
                    input
                    if wasTooLong { Section { warning(TimerProblem.text(.tooLong).text) } }
                    if !text.allSatisfy(\.isWhitespace) {
                        switch result {
                        case .success(let match): TimerMatchSummary(match: match)
                        case .failure(let problem): Section { warning(problem.text) }
                        case nil: Section { ProgressView().frame(maxWidth: .infinity) }
                        }
                    }
                }
                .card()
            }
            .compactList()
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("Times from a timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard case .success(let match) = result else { return }
                        needed = model.apply(match, with: .shared)
                        if needed == nil { dismiss() }
                    }
                    .disabled((try? result?.get()) == nil)
                    .accessibilityIdentifier("apply-timer-times")
                }
            }
            .onAppear { isWriting = true }
            .sheet(item: $needed) { ProView(reason: $0) }
            // Also pasted from the keyboard's own menu.
            .onChange(of: text) { _, new in
                if !new.isEmpty { take(new) }
            }
            .task(id: text) {
                // Until the user has stopped typing for a moment.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                let written = text, result = await model.match(timerText: written)
                if !Task.isCancelled { answer = (written, result) }
            }
        }
    }

    private func take(_ new: String) {
        wasTooLong = new.utf8.count > TimerTimes.mostBytes
        text = wasTooLong ? "" : new
    }

    private var input: some View {
        Section {
            TextEditor(text: $text)
                .focused($isWriting)
                // Digits first, and with a return key, which the plain number pad doesn't have.
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .font(.body.monospacedDigit())
                .frame(minHeight: 130)
                .scrollContentBackground(.hidden)
                .accessibilityLabel("Times")
                .accessibilityIdentifier("timer-times")
            PasteButton(payloadType: String.self) { texts in
                guard let pasted = texts.first else { return }
                Task { @MainActor in take(pasted) }
            }
            .foregroundStyle(Theme.onAccent)
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Write or paste each shot's time since the beep, one per line. For example \(Self.example).")
                if model.document.hasTimerTimes != true { FreeLeft(allowance: .timerRuns) }
            }
        }
    }

    /// Only spaces between them, since the comma can be the decimal sign.
    private static let example = [150, 175, 260].map { DisplayTime(hundredths: $0).localizedText }.joined(separator: "  ")

    private func warning(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            .accessibilityIdentifier("timer-problem")
    }
}

private struct TimerMatchSummary: View {
    let match: TimerMatch

    var body: some View {
        Section("What will change") {
            row("Match a shot", match.matched, "checkmark.circle")
            if match.added > 0 { row("New shots", match.added, "plus.circle") }
            if match.removed > 0 { row("Removed shots", match.removed, "minus.circle") }
            if match.ignoredSounds > 0 { row("Ignored uncertain sounds", match.ignoredSounds, "xmark.circle") }
            if match.movesBeep {
                Label("The beep moves to where the times fit.", systemImage: "bell")
            }
            if match.removedScored > 0 {
                Label {
                    Text("Scores that are removed with their shots: \(match.removedScored)")
                } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
        }
        if match.heard == 0 {
            Section { Text("None of the times fits a shot in the sound. Check that they are from this run.") }
        }
    }

    private func row(_ title: LocalizedStringKey, _ count: Int, _ image: String) -> some View {
        LabeledContent {
            Text(verbatim: "\(count)").monospacedDigit()
        } label: { Label(title, systemImage: image) }
            .accessibilityElement(children: .combine)
    }
}

/// Why the times can't be used.
enum TimerProblem: Error {
    case text(TimerTimes.Problem)
    case match(TimerMatch.Problem)

    var text: Text {
        switch self {
        case .text(let problem): Self.text(of: problem)
        case .match(.noPlace): Text("The app can't tell where these times start. Set the beep first.")
        case .match(.videoIsTooShort): Text("The last time is after the end of the video.")
        }
    }

    private static func text(of problem: TimerTimes.Problem) -> Text {
        switch problem {
        case .empty: Text("There are no times in the text.")
        case .tooLong: Text("The text is too long. Use only the times of one run.")
        case .tooMany: Text("There can be at most \(TimerTimes.mostTimes) times.")
        case .unreadable(let line, let word):
            Text("Line \(line): “\(word)” isn't a time. Write it with one or two decimals.")
        case .outOfRange(let line, let time):
            Text("Line \(line): \(time.localizedText) isn't between 0 and \(TimerTimes.longestTime.localizedText) seconds.")
        case .notRising(let line, let time):
            Text("Line \(line): \(time.localizedText) isn't later than the time before it.")
        }
    }
}

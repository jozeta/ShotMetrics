import Foundation
import ShotMetricsCore
import SwiftUI

/// Who shot and what. Shown in the overlay and the shot table.
struct RunNames: Equatable {
    /// Longer than any name, and short enough to draw.
    static let longest = 80

    var shooter = ""
    var drill = ""

    var trimmed: RunNames {
        func trim(_ text: String) -> String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longest)) }
        return RunNames(shooter: trim(shooter), drill: trim(drill))
    }
}

extension RunNames {
    @MainActor
    init(_ session: Session) {
        self.init(shooter: session.shooter, drill: session.drill)
    }
}

struct NameFields: View {
    @Binding var names: RunNames

    var body: some View {
        Section {
            field("Shooter", $names.shooter).textContentType(.name)
            field("Stage or drill", $names.drill)
        }
    }

    private func field(_ title: LocalizedStringKey, _ text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text(verbatim: "–"))
                .multilineTextAlignment(.trailing)
                .limited(text, to: RunNames.longest)
        }
        .frame(minHeight: 44)
    }
}

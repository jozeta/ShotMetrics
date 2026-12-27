import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Version") {
                        Text(verbatim: AppVersion.current)
                            .monospacedDigit()
                            .accessibilityIdentifier("version")
                    }
                }
                .listRowBackground(Theme.surface)
                Section("About the times") {
                    Text("Times are for training and are not certified match timing.")
                    Text("""
                    Sound takes about 3 ms per metre to reach the phone, so times can shift slightly when \
                    the shooter moves nearer or farther away.
                    """)
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

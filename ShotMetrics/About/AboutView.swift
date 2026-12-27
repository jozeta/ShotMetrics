import SwiftUI

struct AboutView: View {
    var body: some View {
        List {
            Section {
                Text(verbatim: "ShotMetrics").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                LabeledContent("Version") {
                    Text(verbatim: AppVersion.current)
                        .monospacedDigit()
                        .accessibilityIdentifier("version")
                }
            }
            .listRowBackground(Theme.surface)
            Section("Accuracy") {
                Text("Times are for training and are not certified match timing.")
                Text("""
                Sound takes about 3 ms per metre to reach the phone, so times can shift slightly when \
                the shooter moves nearer or farther away.
                """)
            }
            .listRowBackground(Theme.surface)
            Section("License") {
                Text(verbatim: "© 2026 Johan Zetterström")
                Text("""
                The source code of ShotMetrics is open under the GNU General Public License, version 3. The app comes without \
                any warranty.
                """)
                if let source = URL(string: "https://github.com/jozeta/ShotMetrics") {
                    Link("Source code on GitHub", destination: source).frame(minHeight: 44)
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("About ShotMetrics")
        .navigationBarTitleDisplayMode(.inline)
    }
}

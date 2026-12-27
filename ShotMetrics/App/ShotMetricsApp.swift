import SwiftUI

@main
struct ShotMetricsApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .tint(Theme.accent)
                // Dark by default, so that the video stands out.
                .preferredColorScheme(.dark)
        }
    }
}

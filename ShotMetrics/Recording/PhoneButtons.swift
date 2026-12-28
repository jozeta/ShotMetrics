import AVKit
import SwiftUI

/// Films with the volume buttons, the camera button and remotes that act as one, for gloves and tripods.
enum PhoneButtons {
    static let key = "filmsWithPhoneButtons"
}

extension RecorderModel {
    /// When it is false, the buttons do what they usually do. After a recording the camera closes, and a second press must not start
    /// another one.
    var takesPhoneButtons: Bool { (state == .ready || state == .recording) && notice == nil && finishedSession == nil }

    func startOrStop() async {
        if state == .recording { await stop() } else { await start() }
    }

    /// Acts when the button is let go, as the phone's own camera does.
    func phoneButton(_ phase: AVCaptureEventPhase) async {
        guard phase == .ended, takesPhoneButtons else { return }
        await startOrStop()
    }
}

extension View {
    /// - Parameter isCovered: something else is shown over the camera, where the buttons should change the volume.
    func filmsWithPhoneButtons(_ model: RecorderModel, isCovered: Bool) -> some View {
        modifier(FilmsWithPhoneButtons(model: model, isCovered: isCovered))
    }
}

private struct FilmsWithPhoneButtons: ViewModifier {
    let model: RecorderModel
    let isCovered: Bool
    @AppStorage(PhoneButtons.key) private var isOn = true

    func body(content: Content) -> some View {
        content.onCameraCaptureEvent(isEnabled: isOn && !isCovered && model.takesPhoneButtons) { event in
            let phase = event.phase
            Task { await model.phoneButton(phase) }
        }
    }
}

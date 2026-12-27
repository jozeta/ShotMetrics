import AVFoundation
import CoreMotion
import ShotMetricsCore
import SwiftUI

/// Films a run, with a provisional clock and shot count on top of the picture. They are not part of the video.
struct RecorderView: View {
    @State var model: RecorderModel
    /// Who is filmed, in a match.
    var title: String?
    /// Called with the session when a recording has been saved.
    let whenDone: (Session) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("showsGrid") private var showsGrid = true
    @State private var level = LevelModel()
    @State private var isSettingSignal = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
        }
        .task { await model.prepare() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: Task { await model.stopForBackground() }
            // The user may have changed a permission in Settings.
            case .active: if model.state != .ready { Task { await model.prepare() } }
            default: break
            }
        }
        // A phone on a tripod isn't touched, and locking would end the recording.
        .onChange(of: model.state) { _, state in
            UIApplication.shared.isIdleTimerDisabled = state == .recording
        }
        .onChange(of: model.finishedSession) { _, session in
            // With something to read, the session opens after the message.
            if let session, model.notice == nil { whenDone(session) }
        }
        .onAppear { level.start() }
        .onDisappear {
            level.stop()
            UIApplication.shared.isIdleTimerDisabled = false
            Task { await model.turnOff() }
        }
        .alert(
            "Recording", isPresented: Binding { model.notice != nil && model.state != .saving } set: { _ in },
            presenting: model.notice
        ) { _ in
            Button("OK") {
                model.notice = nil
                if let session = model.finishedSession { whenDone(session) }
            }
        } message: { Text($0) }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .preparing:
            ProgressView().tint(.white)
        case .noAccess(let access):
            unavailable(
                access == .cameraDenied ? "ShotMetrics can't use the camera" : "ShotMetrics can't use the microphone",
                access == .cameraDenied
                    ? "Allow the camera in Settings to film your runs."
                    : "The shots are found in the sound. Allow the microphone in Settings to film your runs."
            ) {
                Button("Open Settings") {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onAccent)
            }
        case .notAvailable:
            unavailable("The camera isn't available", "Close other apps that use the camera, then try again.") {
                Button("Try again") { Task { await model.prepare() } }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Theme.onAccent)
            }
        case .ready, .recording, .saving:
            camera
        }
    }

    private func unavailable(
        _ title: LocalizedStringKey, _ text: LocalizedStringKey, @ViewBuilder action: () -> some View
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "video.slash")
        } description: {
            Text(text)
        } actions: {
            action()
            Button("Close") { dismiss() }.frame(minHeight: 44)
        }
    }

    // MARK: Filming

    private var camera: some View {
        ZStack {
            if let session = model.previewSession {
                CameraPreview(session: session, settings: model.settings).ignoresSafeArea()
            }
            if showsGrid {
                GridLines().stroke(.white.opacity(0.35), lineWidth: 1).ignoresSafeArea().accessibilityHidden(true)
            }
            if model.state == .ready {
                LevelLine(level: level)
            }
            VStack {
                topBar
                Spacer()
                if let title, model.state == .ready {
                    Text(verbatim: title)
                        .font(.title2.weight(.bold))
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.6), in: .capsule)
                }
                if model.state == .ready { TimerChoice(signal: model.signal) { isSettingSignal = true } }
                recordButton
            }
            .padding()
        }
    }

    @ViewBuilder private var topBar: some View {
        if model.state == .recording {
            LiveNumbers(beepTime: model.beepTime, run: model.run, isSilent: model.isSilent, signal: model.signal.state)
        } else {
            HStack {
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .modifier(RoundControl())
                Spacer()
                settingsMenu
                Button(
                    model.isFocusLocked ? "Unlock focus and exposure" : "Lock focus and exposure",
                    systemImage: model.isFocusLocked ? "lock.fill" : "lock.open"
                ) { Task { await model.toggleFocusLock() } }
                    .labelStyle(.iconOnly)
                    .modifier(RoundControl())
            }
            .disabled(model.state == .saving)
            .sheet(isPresented: $isSettingSignal) { SignalSettings(model: model.signal) }
        }
    }

    private var settingsMenu: some View {
        Menu {
            Picker("Lens", selection: setting(\.lens)) {
                ForEach(model.capabilities.lenses, id: \.self) { Text($0.name).tag($0) }
            }
            Picker("Resolution", selection: setting(\.resolution)) {
                ForEach(model.capabilities.resolutions(for: model.settings.lens), id: \.self) {
                    Text(verbatim: $0.name).tag($0)
                }
            }
            Picker("Frames per second", selection: setting(\.framesPerSecond)) {
                ForEach(model.capabilities.frameRates(for: model.settings.lens, model.settings.resolution), id: \.self) {
                    Text(verbatim: "\($0)").tag($0)
                }
            }
            Toggle("Grid", isOn: $showsGrid)
            if let seconds = model.secondsLeft {
                Text("Room for about \(Int(seconds / 60)) minutes")
            }
        } label: {
            Text(verbatim: "\(model.settings.resolution.name) · \(model.settings.framesPerSecond)")
                .monospacedDigit()
                .modifier(RoundControl())
        }
        .accessibilityLabel("Camera settings")
        .accessibilityIdentifier("camera-settings")
    }

    private func setting<Value>(_ path: WritableKeyPath<CaptureSettings, Value>) -> Binding<Value> {
        Binding { model.settings[keyPath: path] } set: { value in
            var wanted = model.settings
            wanted[keyPath: path] = value
            Task { await model.change(to: wanted) }
        }
    }

    private var recordButton: some View {
        Button {
            Task { model.state == .recording ? await model.stop() : await model.start() }
        } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 4)
                if model.state == .saving {
                    ProgressView().tint(.white)
                } else {
                    // A square while filming, so that the state doesn't depend on colour.
                    RoundedRectangle(cornerRadius: model.state == .recording ? 6 : 32)
                        .fill(.red)
                        .padding(model.state == .recording ? 22 : 7)
                }
            }
            .frame(width: 76, height: 76)
            .contentShape(.circle)
        }
        .disabled(model.state == .saving)
        .accessibilityLabel(model.state == .recording ? "Stop recording" : "Start recording")
        .accessibilityIdentifier("record")
    }
}

// MARK: - Parts

/// Black behind the text keeps it readable against snow and sand.
private struct RoundControl: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minWidth: 48, minHeight: 48)
            .background(.black.opacity(0.6), in: .capsule)
    }
}

private struct LiveNumbers: View {
    let beepTime: Date?
    let run: LiveRun?
    let isSilent: Bool
    let signal: SignalModel.State

    var body: some View {
        VStack(spacing: 4) {
            if isSilent {
                Label("No sound from the microphone", systemImage: "mic.slash").font(.headline)
            }
            SignalStatus(state: signal)
            if let beepTime {
                TimelineView(.periodic(from: beepTime, by: 0.1)) { context in
                    // Tenths only: the clock is provisional, and hundredths would claim more than it knows.
                    let tenths = max(0, Int(context.date.timeIntervalSince(beepTime) * 10))
                    Text(verbatim: "\(tenths / 10)\(Locale.current.decimalSeparator ?? ".")\(tenths % 10)")
                        .font(.system(size: 56, weight: .bold))
                }
            } else if !isWaiting {
                Label("Listening for the beep", systemImage: "waveform")
                    .font(.title3.weight(.semibold))
                    .frame(minHeight: 60)
            }
            HStack(spacing: 18) {
                Text("Shots: \(run?.shots.count ?? 0)")
                if let time = run?.lastTime { Text("Time: \(time.localizedText)") }
                if let split = run?.lastSplit {
                    Text("Split: \(split.localizedText)").foregroundStyle(Theme.accent)
                }
            }
            .font(.title3.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .monospacedDigit()
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.black.opacity(0.6), in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("live-numbers")
    }

    private var isWaiting: Bool {
        if case .waiting = signal { true } else { false }
    }
}

private struct GridLines: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for part in [1.0 / 3, 2.0 / 3] {
                path.move(to: CGPoint(x: rect.minX + rect.width * part, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * part, y: rect.maxY))
                path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * part))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * part))
            }
        }
    }
}

private struct LevelLine: View {
    /// Read only here: it changes ten times a second, and the rest of the screen needn't be drawn again for it.
    let level: LevelModel

    var body: some View {
        if let tilt = level.tilt { line(tilt) }
    }

    /// - Parameter tilt: degrees away from level.
    private func line(_ tilt: Double) -> some View {
        let isLevel = abs(tilt) < 1
        return Capsule()
            .fill(isLevel ? Theme.accent : .white)
            // Thicker when level, so that the state doesn't depend on colour.
            .frame(width: 120, height: isLevel ? 5 : 2)
            .rotationEffect(.degrees(-tilt))
            .accessibilityElement()
            .accessibilityLabel(isLevel ? "The phone is level" : "The phone is tilted")
    }
}

/// How far the phone is from level, whichever way it is held.
@MainActor
@Observable
private final class LevelModel {
    private(set) var tilt: Double?
    private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let gravity = data?.gravity else { return }
            let degrees = atan2(gravity.x, -gravity.y) * 180 / .pi
            let isFlat = abs(gravity.z) > 0.9
            MainActor.assumeIsolated {
                // Lying flat, the phone has no horizon. Otherwise the nearest quarter turn counts as level.
                self?.tilt = isFlat ? nil : degrees - (degrees / 90).rounded() * 90
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// Another lens is another camera, which needs its rotation followed anew.
    let settings: CaptureSettings

    final class PreviewView: UIView {
        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var observation: NSKeyValueObservation?

        func followRotation() {
            let device = previewLayer?.session?.inputs
                .compactMap { ($0 as? AVCaptureDeviceInput)?.device }
                .first { $0.hasMediaType(.video) }
            guard let device, device != rotation?.device else { return }
            let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            self.rotation = rotation
            observation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
                // The system delivers this on the main queue.
                MainActor.assumeIsolated { self?.applyRotation() }
            }
        }

        private func applyRotation() {
            guard let angle = rotation?.videoRotationAngleForHorizonLevelPreview,
                  let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer?.session = session
        // The whole picture, so that nothing is filmed or lost that the user didn't see.
        view.previewLayer?.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.followRotation()
    }
}

extension CaptureSettings.Lens {
    var name: LocalizedStringKey {
        switch self {
        case .ultraWide: "Ultra wide"
        case .wide: "Wide"
        case .telephoto: "Telephoto"
        }
    }
}

extension CaptureSettings.Resolution {
    /// The same in every language.
    var name: String {
        self == .fullHD ? "1080p" : "4K"
    }
}

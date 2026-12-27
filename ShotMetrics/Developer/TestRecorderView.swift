#if DEBUG
import AVFoundation
import SwiftUI

/// A bare screen for recording test clips at the range. Not translated, and not part of the released app.
struct TestRecorderView: View {
    @State private var recorder = TestRecorder()
    @State private var usesMeasurementMode = true
    @State private var details = "Starting…"
    @State private var isReady = false
    @State private var isRecording = false
    @State private var isBusy = false
    @State private var recordings: [URL] = []

    var body: some View {
        VStack(spacing: 0) {
            CameraPreview(session: recorder.session)
                .frame(maxWidth: .infinity, minHeight: 200)
            Form {
                Toggle(isOn: $usesMeasurementMode) { Text(verbatim: "Measurement mode") }
                    .disabled(isRecording || isBusy)
                Text(verbatim: details).font(.footnote).foregroundStyle(.secondary)
                Button(role: isRecording ? .destructive : nil) {
                    Task { await toggleRecording() }
                } label: {
                    Text(verbatim: isRecording ? "Stop" : "Record").frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(!isReady || isBusy)
                ForEach(recordings, id: \.self) { recording in
                    ShareLink(item: recording) { Text(verbatim: recording.lastPathComponent) }
                }
            }
        }
        .navigationTitle(Text(verbatim: "Test recorder"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isRecording)
        .task(id: usesMeasurementMode) { await prepare() }
        // A phone on a tripod isn't touched, and locking would end the recording.
        .onChange(of: isRecording) { UIApplication.shared.isIdleTimerDisabled = isRecording }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            recorder.shutDown()
        }
    }

    private func prepare() async {
        listRecordings()
        isReady = false
        do {
            details = try await recorder.prepare(usesMeasurementMode: usesMeasurementMode)
            isReady = true
        } catch {
            details = "Can't record: \(error)"
        }
    }

    private func toggleRecording() async {
        isBusy = true
        defer {
            isBusy = false
            // Also after a failure, because the part that was written is kept.
            listRecordings()
        }
        do {
            if isRecording {
                isRecording = false
                let file = try await recorder.stop()
                details = "Saved \(file.lastPathComponent)"
            } else {
                let style = Date.VerbatimFormatStyle(
                    format: """
                    \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\
                    \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)
                    """,
                    timeZone: .current, calendar: Calendar(identifier: .gregorian)
                )
                try await recorder.start(
                    named: "\(Date.now.formatted(style))-\(usesMeasurementMode ? "measurement" : "standard")"
                ) { reason in
                    Task { @MainActor in details = "RECORDING HAS STOPPED WORKING: \(reason). Tap Stop." }
                }
                isRecording = true
            }
        } catch {
            details = "Failed: \(error)"
        }
    }

    private func listRecordings() {
        let files = try? FileManager.default.contentsOfDirectory(at: TestRecorder.folder, includingPropertiesForKeys: nil)
        recordings = (files ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        (view.layer as? AVCaptureVideoPreviewLayer)?.session = session
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}
#endif

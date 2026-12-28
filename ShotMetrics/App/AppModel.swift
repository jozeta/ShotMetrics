import Foundation
import Observation
import os
import ShotMetricsCore

/// Opens the library when the app starts and remembers how that went.
@MainActor
@Observable
final class AppModel {
    enum Library {
        case opening
        case ready(SessionStore)
        /// The library could not be opened. Nothing is deleted or replaced, so a later attempt can succeed.
        case failed(any Error)
    }

    private(set) var library = Library.opening
    /// Some leftovers from an interrupted recording or delete could not be repaired. Shown once per launch.
    var hasRecoveryProblem = false
    private let log = Logger(subsystem: "app.shotmetrics", category: "library")

    func openLibrary() {
        TemporaryFiles.removeLeftovers()
        do {
            let store = try Self.makeStore()
            // A recovery problem must not lock the user out of the sessions that are fine.
            do {
                let report = try store.recoverLeftovers()
                log.info("Recovered sessions: \(report.recoveredSessions)")
                for problem in report.problems {
                    log.error("A session could not be repaired: \(problem.localizedDescription)")
                }
                hasRecoveryProblem = !report.problems.isEmpty
            } catch {
                log.error("Recovery failed: \(error.localizedDescription)")
                hasRecoveryProblem = true
            }
            #if DEBUG
            try Self.addSampleIfAsked(to: store)
            #endif
            library = .ready(store)
        } catch {
            log.error("The library could not be opened: \(error.localizedDescription)")
            library = .failed(error)
        }
    }

    #if DEBUG
    /// UI tests can't operate the system's video pickers, so they name a video to start with.
    private static func addSampleIfAsked(to store: SessionStore) throws {
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--generated-sessions"), flag + 1 < arguments.count,
           let count = Int(arguments[flag + 1]) {
            try GeneratedSessions.add(count, to: store)
        }
        // Several can be named, for comparisons.
        for (flag, file) in zip(arguments, arguments.dropFirst()) where flag == "--sample-video" {
            let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mov")
            try FileManager.default.copyItem(at: URL(filePath: file), to: copy)
            _ = try store.addVideo(copy, filmedAt: nil)
        }
    }
    #endif

    private static func makeStore() throws -> SessionStore {
        #if DEBUG
        // UI tests start from an empty library that disappears afterwards.
        if ProcessInfo.processInfo.arguments.contains("--in-memory-library") {
            let folder = FileManager.default.temporaryDirectory.appending(path: "Sessions-\(UUID())")
            return try SessionStore(
                container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: folder)
            )
        }
        #endif
        let sessions = URL.applicationSupportDirectory.appending(path: "Sessions")
        return try SessionStore(container: SessionStore.makeContainer(), folders: SessionFolders(root: sessions))
    }
}

import Foundation
import Observation
import PhotosUI
import ShotMetricsCore
import ShotMetricsMedia
import SwiftUI

/// Runs one import at a time and explains what went wrong.
@MainActor
@Observable
final class ImportModel {
    private(set) var isImporting = false
    /// Set when an import has failed, until the user has read it.
    var failure: LocalizedStringResource?
    var isChoosingFromPhotos = false
    var isChoosingFromFiles = false

    private let importer: VideoImporter
    private var task: Task<Void, Never>?
    private var triedShared: Set<URL> = []

    init(importer: VideoImporter) {
        self.importer = importer
    }

    func importFromPhotos(_ item: PhotosPickerItem, whenDone: @escaping (Session) -> Void) {
        run(whenDone) {
            guard let video = try await item.loadTransferable(type: PickedVideo.self) else {
                throw VideoInspector.Problem.notAVideo
            }
            return video
        }
    }

    func importFromFiles(_ result: Result<URL, any Error>, whenDone: @escaping (Session) -> Void) {
        run(whenDone) { try await PickedVideo.copyFromFiles(result.get()) }
    }

    /// Imports what was sent from another app's share menu. The last one is opened.
    func importShared(from inbox: SharedInbox, whenDone: @escaping (Session) -> Void) {
        guard !isImporting, nextShared(in: inbox) != nil else { return }
        isImporting = true
        task = Task {
            defer { isImporting = false }
            var last: Session?
            // Asks again each time, because more can be shared meanwhile.
            while !Task.isCancelled, let video = nextShared(in: inbox) {
                triedShared.insert(video)
                do {
                    last = try await importer.importVideo(at: video)
                } catch where Task.isCancelled || error is CancellationError {
                    // The user changed their mind.
                } catch {
                    // The others may be fine.
                    failure = Self.explanation(of: error)
                }
            }
            if Task.isCancelled {
                // Copies only. Left here, they would be imported the next time the app is opened.
                for video in (try? inbox.waiting()) ?? [] { try? FileManager.default.removeItem(at: video) }
            }
            if let last { whenDone(last) }
        }
    }

    /// Skips what has been tried, so that a file that can't be removed isn't imported for ever.
    private func nextShared(in inbox: SharedInbox) -> URL? {
        (try? inbox.waiting())?.first { !triedShared.contains($0) }
    }

    func cancel() {
        task?.cancel()
    }

    private func run(_ whenDone: @escaping (Session) -> Void, load: @escaping () async throws -> PickedVideo) {
        guard !isImporting else { return }
        isImporting = true
        task = Task {
            defer { isImporting = false }
            do {
                whenDone(try await importer.importVideo(at: load().file))
            } catch where Task.isCancelled || error is CancellationError {
                // The user changed their mind.
            } catch {
                failure = Self.explanation(of: error)
            }
        }
    }

    static func explanation(of error: any Error) -> LocalizedStringResource {
        switch error {
        case VideoInspector.Problem.notAVideo:
            "This file isn't a video the app can read. It may be damaged or protected."
        case VideoInspector.Problem.noSound:
            "This video has no sound, so there are no shots to find."
        case VideoInspector.Problem.tooLong(let maximumSeconds):
            "This video is too long. Trim it to under \(Int(maximumSeconds / 60)) minutes and try again."
        case CocoaError.fileWriteOutOfSpace:
            "There isn't enough free storage on your phone. Free up some space and try again."
        default:
            "The video couldn't be imported. Try again. (\(error.localizedDescription))"
        }
    }
}

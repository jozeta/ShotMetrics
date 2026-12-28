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
    /// Which one of the videos that were chosen together. `nil` when there is only one.
    private(set) var progress: (number: Int, count: Int)?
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

    /// - Parameter whenDone: gets the video to open. Not called when several were chosen, since none of them is more wanted than another.
    func importFromPhotos(_ items: [PhotosPickerItem], whenDone: @escaping (Session) -> Void) {
        run(items, whenDone) { item in
            guard let video = try await item.loadTransferable(type: PickedVideo.self) else {
                throw VideoInspector.Problem.notAVideo
            }
            return video
        }
    }

    func importFromFiles(_ result: Result<[URL], any Error>, whenDone: @escaping (Session) -> Void) {
        do {
            run(try result.get(), whenDone) { try await PickedVideo.copyFromFiles($0) }
        } catch {
            failure = Self.explanation(of: error)
        }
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

    /// One at a time, so that a phone that is almost full never holds more than one extra copy.
    private func run<Choice: Sendable>(
        _ choices: [Choice], _ whenDone: @escaping (Session) -> Void, load: @escaping (Choice) async throws -> PickedVideo
    ) {
        guard !isImporting, !choices.isEmpty else { return }
        isImporting = true
        task = Task {
            defer {
                isImporting = false
                progress = nil
            }
            var problems: [LocalizedStringResource] = []
            for (index, choice) in choices.enumerated() where !Task.isCancelled {
                if choices.count > 1 { progress = (index + 1, choices.count) }
                do {
                    let session = try await importer.importVideo(at: load(choice).file)
                    if choices.count == 1 { whenDone(session) }
                } catch where Task.isCancelled || error is CancellationError {
                    // The user changed their mind. What is imported already stays.
                } catch {
                    // The others may be fine.
                    problems.append(Self.explanation(of: error))
                }
            }
            guard let first = problems.first else { return }
            failure = choices.count == 1
                ? first : "\(problems.count) of \(choices.count) videos couldn't be imported. The first problem: \(first)"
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

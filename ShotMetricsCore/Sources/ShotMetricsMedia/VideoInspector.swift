import AVFoundation
import ShotMetricsCore

/// Checks that a file is a video the app can work with, before it is added to the library.
///
/// The frame rate isn't checked. All times come from the sound, so an uneven frame rate changes nothing.
public struct VideoInspector: Sendable {
    public enum Problem: Error, Equatable {
        /// Something else than a video, or damaged, or protected against copying, or only a pointer to another file.
        case notAVideo
        /// Without sound there is nothing to find shots in.
        case noSound
        case tooLong(maximumSeconds: Double)
    }

    public struct Facts: Sendable {
        public let durationSeconds: Double
        /// When it was filmed, if the file says so.
        public let filmedAt: Date?
    }

    private let maximumSeconds: Double

    public init(maximumSeconds: Double = AudioFileReader.defaultMaximumSeconds) {
        self.maximumSeconds = maximumSeconds
    }

    /// Where a video was filmed, if the file says so. Throws only when the file can't be read.
    public static func position(of url: URL) async throws -> GeoPosition? {
        let all = try await AVURLAsset(url: url).load(.metadata)
        for identifier in [
            AVMetadataIdentifier.commonIdentifierLocation, .quickTimeMetadataLocationISO6709, .quickTimeUserDataLocationISO6709
        ] {
            for item in AVMetadataItem.metadataItems(from: all, filteredByIdentifier: identifier) {
                if let position = try await item.load(.stringValue).flatMap(GeoPosition.init(iso6709:)) { return position }
            }
        }
        return nil
    }

    public func inspect(_ url: URL) async throws -> Facts {
        let asset = AVURLAsset(url: url)
        let duration: Double
        let filmedAt: Date?
        let hasPicture: Bool, hasSound: Bool
        do {
            let (isPlayable, isProtected, length) = try await asset.load(.isPlayable, .hasProtectedContent, .duration)
            guard isPlayable, !isProtected, length.seconds.isFinite, length.seconds > 0 else { throw Problem.notAVideo }
            duration = length.seconds
            // A file can point to pictures and sound in another one, which may be gone tomorrow or none of its business.
            // `AVURLAssetReferenceRestrictionsKey` doesn't stop that for local files.
            for track in try await asset.load(.tracks) {
                guard try await track.load(.isSelfContained) else { throw Problem.notAVideo }
            }
            hasPicture = try await !asset.loadTracks(withMediaType: .video).isEmpty
            hasSound = try await !asset.loadTracks(withMediaType: .audio).isEmpty
            // The date is a nicety. A file with a strange one is still a good video.
            filmedAt = try? await asset.load(.creationDate)?.load(.dateValue)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Problem.notAVideo
        }
        guard hasPicture else { throw Problem.notAVideo }
        guard hasSound else { throw Problem.noSound }
        guard duration <= maximumSeconds else { throw Problem.tooLong(maximumSeconds: maximumSeconds) }
        return Facts(durationSeconds: duration, filmedAt: filmedAt)
    }
}

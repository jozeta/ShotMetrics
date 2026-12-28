import CoreLocation
import MapKit
import os
import ShotMetricsCore
import ShotMetricsMedia

/// Turns a position into the name of a town.
protocol PlaceLookup: Sendable {
    /// Empty when there is no town there. Throws when it couldn't be looked up now.
    @MainActor func town(at position: GeoPosition) async throws -> String
}

/// Apple's map service. The only thing in the app that uses the network, and only with the setting on.
struct ApplePlaceLookup: PlaceLookup {
    func town(at position: GeoPosition) async throws -> String {
        // No more exact than the name of a town needs.
        let rounded = position.rounded
        let location = CLLocation(latitude: rounded.latitude, longitude: rounded.longitude)
        if #available(iOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else { return "" }
            do {
                return try await request.mapItems.first?.addressRepresentations?.cityName ?? ""
            } catch MKError.placemarkNotFound {
                return ""
            }
        }
        return try await olderTown(at: location)
    }

    /// iOS 18 has nothing newer.
    @available(iOS, deprecated: 26)
    private func olderTown(at location: CLLocation) async throws -> String {
        do {
            let place = try await CLGeocoder().reverseGeocodeLocation(location).first
            return place?.locality ?? place?.subAdministrativeArea ?? ""
        } catch CLError.geocodeFoundNoResult {
            return ""
        }
    }
}

/// Gives runs the name of the town they were filmed in, when the video has a position.
@MainActor
final class PlaceFinder {
    nonisolated static let settingKey = "findsPlaces"
    /// On until the user turns it off.
    nonisolated static var isAllowed: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }

    /// Not before the welcome screen has told what is sent.
    nonisolated static func mayAsk(_ settings: UserDefaults = .standard) -> Bool {
        settings.bool(forKey: WelcomeView.key) && settings.object(forKey: settingKey) as? Bool ?? true
    }

    private let store: SessionStore
    private let lookup: any PlaceLookup
    private let isAllowed: () -> Bool
    private var isRunning = false
    /// A run may have been added since the list was made.
    private var shouldLookAgain = false
    private let log = Logger(subsystem: "app.shotmetrics", category: "place")

    init(store: SessionStore, lookup: any PlaceLookup = ApplePlaceLookup(), isAllowed: @escaping () -> Bool = { PlaceFinder.mayAsk() }) {
        self.store = store
        self.lookup = lookup
        self.isAllowed = isAllowed
    }

    /// Looks at each run once. What can't be looked up now, as without a connection, is tried again the next time.
    func findPlaces() async {
        guard isAllowed() else { return }
        guard !isRunning else { return shouldLookAgain = true }
        isRunning = true
        defer { isRunning = false }
        repeat {
            shouldLookAgain = false
            await lookThroughAll()
        } while shouldLookAgain
    }

    private func lookThroughAll() async {
        var failures = 0
        do {
            for id in try store.sessionsWithoutPlace() {
                guard isAllowed(), !Task.isCancelled else { return }
                guard let video = store.recordedFile(id: id) else { continue }
                let position: GeoPosition?
                do {
                    position = try await VideoInspector.position(of: video)
                } catch {
                    log.info("The position couldn't be read: \(error.localizedDescription)")
                    continue
                }
                // Reading takes a while, and the user may have turned it off in the meantime.
                guard isAllowed() else { return }
                do {
                    let town = if let position { try await lookup.town(at: position) } else { "" }
                    guard isAllowed() else { return }
                    try store.settlePlace(town, of: id)
                } catch {
                    log.info("No place yet: \(error.localizedDescription)")
                    failures += 1
                    // Most likely there is no connection.
                    if failures == 3 { return }
                }
            }
        } catch {
            log.error("Places couldn't be looked up: \(error.localizedDescription)")
        }
    }
}

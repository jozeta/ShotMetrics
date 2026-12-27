import Foundation

/// Where a video was filmed.
public struct GeoPosition: Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    /// `nil` when there is no such place on earth.
    public init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// As cameras write it in the file (ISO 6709 in degrees), such as "+59.8586+017.6389+012.3/".
    public init?(iso6709 text: String) {
        guard let match = text.prefixMatch(of: /([+-]\d{1,2}(?:\.\d+)?)([+-]\d{1,3}(?:\.\d+)?)(?:[+-].*|CRS.*)?\/?/),
              let latitude = Double(match.1), let longitude = Double(match.2),
              // Some cameras write zeros when they don't know.
              latitude != 0 || longitude != 0
        else { return nil }
        self.init(latitude: latitude, longitude: longitude)
    }

    /// To about a kilometre, which is enough to tell which town it is.
    public var rounded: GeoPosition {
        func round(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }
        return GeoPosition(latitude: round(latitude), longitude: round(longitude)) ?? self
    }
}

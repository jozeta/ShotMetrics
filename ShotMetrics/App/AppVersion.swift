import Foundation

enum AppVersion {
    /// Comes from `MARKETING_VERSION`, which a test compares with the VERSION file.
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

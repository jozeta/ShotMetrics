import Foundation
import os
import Security

/// How many of the free videos with an overlay have been made. In the Keychain, which stays when the app is deleted and installed again,
/// and can't be edited in a backup.
struct FreeExportCount: Sendable {
    let account: String
    private static let log = Logger(subsystem: "app.shotmetrics", category: "purchase")

    static func keychain(account: String = "overlay") -> FreeExportCount { FreeExportCount(account: account) }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.shotmetrics.free-exports", kSecAttrAccount: account]
    }

    /// Nobody is stopped from exporting because the Keychain can't be read.
    func read() -> Int {
        var query = item, found: CFTypeRef?
        query[kSecReturnData] = true
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        guard status == errSecSuccess, let data = found as? Data else {
            if status != errSecItemNotFound { Self.log.error("The free exports could not be read: \(status)") }
            return 0
        }
        return max(0, String(bytes: data, encoding: .utf8).flatMap(Int.init) ?? 0)
    }

    func save(_ count: Int) {
        let value: [CFString: Any] = [
            kSecValueData: Data(String(count).utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(item as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil)
        }
        if status != errSecSuccess { Self.log.error("The free exports could not be saved: \(status)") }
    }

    func forget() {
        SecItemDelete(item as CFDictionary)
    }
}

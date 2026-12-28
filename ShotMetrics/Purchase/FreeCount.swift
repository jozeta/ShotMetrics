import Foundation
import os
import Security
import ShotMetricsCore

/// How much of what is free a few times has been used. In the Keychain, which stays when the app is deleted and installed again,
/// and can't be edited in a backup.
struct FreeCount: Sendable {
    let account: String
    private static let log = Logger(subsystem: "app.shotmetrics", category: "purchase")

    static func keychain(account: String = "free") -> FreeCount { FreeCount(account: account) }

    /// Each kind is counted by itself.
    func of(_ allowance: FreeAllowance) -> FreeCount { FreeCount(account: "\(account).\(allowance.rawValue)") }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.shotmetrics.free-exports", kSecAttrAccount: account]
    }

    /// Nobody is stopped from exporting because the Keychain can't be read.
    func read() -> Int {
        var query = item, found: CFTypeRef?
        query[kSecReturnData] = true
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        guard status == errSecSuccess, let data = found as? Data else {
            if status != errSecItemNotFound { Self.log.error("What is left for free could not be read: \(status)") }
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
        if status != errSecSuccess { Self.log.error("What is left for free could not be saved: \(status)") }
    }

    func forget() {
        SecItemDelete(item as CFDictionary)
    }
}

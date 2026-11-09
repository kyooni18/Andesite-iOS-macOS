import Foundation
import Security

/// Sync access tokens, one per vault (and one for the server account), kept
/// in the user's Keychain rather than in preferences: a token grants full
/// read and write access to the server's copy of the notes.
///
/// Tokens live in the data-protection keychain, where access follows the
/// app's signing team, so rebuilt or updated copies of the app read them
/// without asking for the login keychain password. A token an earlier build
/// stored in the legacy keychain is moved over the first time it is read.
enum SyncCredentials {
    private static let service = "Andesite Sync"

    static func token(for vault: String) -> String? {
        if let token = read(vault, modern: true) { return token }
        #if !os(macOS)
        // iOS has only the data-protection keychain: no legacy copy.
        return nil
        #else
        // Stored by an earlier build: move it (this read may ask once).
        guard let legacy = read(vault, modern: false) else { return nil }
        if (try? write(legacy, for: vault, modern: true)) != nil { delete(vault, modern: false) }
        return legacy
        #endif
    }

    /// Stores the token, replacing any earlier one. Throws if the Keychain refuses.
    static func setToken(_ token: String, for vault: String) throws {
        #if !os(macOS)
        // One keychain on iOS: "deleting the legacy copy" would delete this one.
        try write(token, for: vault, modern: true)
        #else
        do {
            try write(token, for: vault, modern: true)
            delete(vault, modern: false)
        } catch let error as NSError where error.code == Int(errSecMissingEntitlement) {
            // A build without the keychain entitlement: keep the legacy store.
            try write(token, for: vault, modern: false)
        }
        #endif
    }

    static func removeToken(for vault: String) {
        delete(vault, modern: true)
        #if os(macOS)
        delete(vault, modern: false)
        #endif
    }

    // MARK: Keychain

    private static func read(_ vault: String, modern: Bool) -> String? {
        var query = baseQuery(vault, modern: modern)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func write(_ token: String, for vault: String, modern: Bool) throws {
        let data = Data(token.utf8)
        // Add first: an update that matches nothing can report success.
        var item = baseQuery(vault, modern: modern)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            try check(SecItemUpdate(baseQuery(vault, modern: modern) as CFDictionary,
                                    [kSecValueData as String: data] as CFDictionary))
        } else {
            try check(status)
        }
    }

    private static func delete(_ vault: String, modern: Bool) {
        SecItemDelete(baseQuery(vault, modern: modern) as CFDictionary)
    }

    private static func baseQuery(_ vault: String, modern: Bool) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: vault]
        // Always explicit: left out, a query can reach both keychains, and
        // removing the legacy copy would delete the new one too.
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = modern
        #endif
        return query
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
            ])
        }
    }
}

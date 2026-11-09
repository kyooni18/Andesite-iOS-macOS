import Foundation
import Security

/// Sync access tokens, one per vault, kept in the user's Keychain rather
/// than in preferences: a token grants full read and write access to the
/// server's copy of the notes.
enum SyncCredentials {
    private static let service = "Andesite Sync"

    static func token(for vault: String) -> String? {
        var query = baseQuery(vault)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Stores the token, replacing any earlier one. Throws if the Keychain refuses.
    static func setToken(_ token: String, for vault: String) throws {
        let data = Data(token.utf8)
        let status = SecItemUpdate(baseQuery(vault) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = baseQuery(vault)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func removeToken(for vault: String) {
        SecItemDelete(baseQuery(vault) as CFDictionary)
    }

    private static func baseQuery(_ vault: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: vault]
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
            ])
        }
    }
}

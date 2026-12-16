import Foundation
import Security

/// Minimal generic-password Keychain wrapper for small secrets such as optional API keys.
enum KeychainStore {
    private static let service = "com.datenight.apikeys"

    static func string(forKey key: String) -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves the value, or deletes the item when the value is empty.
    static func set(_ value: String, forKey key: String) {
        let query = baseQuery(for: key)
        guard !value.isEmpty, let data = value.data(using: .utf8) else {
            SecItemDelete(query as CFDictionary)
            return
        }
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    private static func baseQuery(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }
}

/// Observable holder for the optional third-party API keys, persisted in the Keychain.
/// On first launch, any value left in UserDefaults by older versions is migrated and removed.
@MainActor
@Observable
final class APIKeySettings {
    private static let placesKey = "googlePlacesAPIKey"
    private static let serpKey = "serpAPIKey"

    var googlePlacesAPIKey: String {
        didSet { KeychainStore.set(googlePlacesAPIKey, forKey: Self.placesKey) }
    }
    var serpAPIKey: String {
        didSet { KeychainStore.set(serpAPIKey, forKey: Self.serpKey) }
    }

    init() {
        let defaults = UserDefaults.standard
        googlePlacesAPIKey = Self.loadMigrating(Self.placesKey, defaults: defaults)
        serpAPIKey = Self.loadMigrating(Self.serpKey, defaults: defaults)
    }

    private static func loadMigrating(_ key: String, defaults: UserDefaults) -> String {
        if let legacy = defaults.string(forKey: key) {
            if !legacy.isEmpty, KeychainStore.string(forKey: key) == nil {
                KeychainStore.set(legacy, forKey: key)
            }
            defaults.removeObject(forKey: key)
        }
        return KeychainStore.string(forKey: key) ?? ""
    }
}

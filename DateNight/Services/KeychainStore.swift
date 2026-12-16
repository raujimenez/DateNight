import Foundation
import Security
import os

/// Minimal generic-password Keychain wrapper for small secrets such as optional API keys.
enum KeychainStore {
    private static let service = "com.datenight.apikeys"
    private static let log = Logger(subsystem: "com.datenight.app", category: "Keychain")

    static func string(forKey key: String) -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            if status != errSecItemNotFound { report("read", key: key, status: status) }
            return nil
        }
        guard let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves the value, or deletes the item when the value is empty. Returns false if the Keychain rejected it.
    @discardableResult
    static func set(_ value: String, forKey key: String) -> Bool {
        let query = baseQuery(for: key)
        guard !value.isEmpty, let data = value.data(using: .utf8) else {
            let status = SecItemDelete(query as CFDictionary)
            if status == errSecSuccess || status == errSecItemNotFound { return true }
            report("delete", key: key, status: status)
            return false
        }
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }
        if status == errSecSuccess { return true }
        report("write", key: key, status: status)
        return false
    }

    private static func report(_ action: String, key: String, status: OSStatus) {
        log.error("Keychain \(action, privacy: .public) failed for \(key, privacy: .public): OSStatus \(status)")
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
        didSet { persist(googlePlacesAPIKey, forKey: Self.placesKey) }
    }
    var serpAPIKey: String {
        didSet { persist(serpAPIKey, forKey: Self.serpKey) }
    }

    init() {
        let defaults = UserDefaults.standard
        googlePlacesAPIKey = Self.loadMigrating(Self.placesKey, defaults: defaults)
        serpAPIKey = Self.loadMigrating(Self.serpKey, defaults: defaults)
    }

    /// Saves to the Keychain; if that fails the value stays in memory for this session and the failure is logged by KeychainStore.
    private func persist(_ value: String, forKey key: String) {
        if KeychainStore.set(value, forKey: key) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// Reads the key from the Keychain, migrating a legacy UserDefaults value first.
    /// The legacy value is only removed after it has been read back from the Keychain intact;
    /// otherwise it is kept and used for this session.
    private static func loadMigrating(_ key: String, defaults: UserDefaults) -> String {
        if let legacy = defaults.string(forKey: key) {
            if legacy.isEmpty {
                defaults.removeObject(forKey: key)
            } else if let existing = KeychainStore.string(forKey: key), !existing.isEmpty {
                // Keychain already holds a value; drop the stale legacy copy.
                defaults.removeObject(forKey: key)
                return existing
            } else if KeychainStore.set(legacy, forKey: key), KeychainStore.string(forKey: key) == legacy {
                defaults.removeObject(forKey: key)
                return legacy
            } else {
                return legacy
            }
        }
        return KeychainStore.string(forKey: key) ?? ""
    }
}

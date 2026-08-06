// AlphaX — Keychain storage for credentials
// iOS 15+, iPadOS 15+, tvOS 15+

import Foundation
import Security

enum KeychainHelper {
    private static let service = "br.com.alphax.player"
    
    enum Key: String, CaseIterable {
        case baseURL = "base_url"
        case activationCode = "activation_code"
        
        // Credentials typed by the user (AlphaX API)
        case alphaXUsername = "alphax_username"
        case alphaXPassword = "alphax_password"
        case alphaXToken = "alphax_token"
        case parentalPinHash = "parental_pin_hash"
        
        // Server credentials returned by AlphaX API
        case serverUsername = "server_username"
        case serverPassword = "server_password"
        // Legacy keys for migration from older versions
        case xtreamUsername = "xtream_username"
        case xtreamPassword = "xtream_password"

        // Trial
        case trialStartDate = "trial_start_date"

        // Activation (IAP + paired panel)
        case deviceMACAddress = "device_mac_address"
        case deviceActivationKey = "device_activation_key"
        case entitlementSource = "entitlement_source"          // "iap" | "paired" | ""
        case iapTransactionID = "iap_transaction_id"
        case iapOriginalTransactionID = "iap_original_transaction_id"
        case pairToken = "pair_token"
        case panelFeaturesJSON = "panel_features_json"
        case panelPresetJSON = "panel_preset_json"
        case panelDisplayName = "panel_display_name"
        case panelExpiresAt = "panel_expires_at"

        // Legacy keys (kept for backward compatibility)
        case username = "username"
        case password = "password"
        case userInfoJSON = "user_info_json"
    }
    
    @discardableResult
    static func save(_ value: String, for key: Key) -> OSStatus {
        guard let data = value.data(using: .utf8) else {
            AppLogger.auth.error("Keychain save failed for key=\(key.rawValue, privacy: .public) status=\(errSecParam)")
            return errSecParam
        }
        let deleteStatus = delete(key)
        if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
            AppLogger.auth.error("Keychain delete-before-save failed for key=\(key.rawValue, privacy: .public) status=\(deleteStatus)")
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecValueData as String: data
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess && status != errSecDuplicateItem {
            AppLogger.auth.error("Keychain save failed for key=\(key.rawValue, privacy: .public) status=\(status)")
        }
        return status
    }
    
    static func load(_ key: Key) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    
    @discardableResult
    static func delete(_ key: Key) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        return SecItemDelete(query as CFDictionary)
    }
    
    /// Keys that must survive across reinstalls / logout. The trial timer must
    /// not reset when the user reinstalls; the device MAC must stay stable so
    /// the panel keeps recognizing the same device; entitlement metadata must
    /// persist so paid users don't lose access on logout.
    private static let protectedKeys: Set<Key> = [
        .trialStartDate,
        .deviceMACAddress,
        .deviceActivationKey,
        .entitlementSource,
        .iapTransactionID,
        .iapOriginalTransactionID,
        .pairToken,
        .panelFeaturesJSON,
        .panelPresetJSON,
        .panelDisplayName,
        .panelExpiresAt
    ]

    static func clearAll() {
        Key.allCases.filter { !protectedKeys.contains($0) }.forEach { delete($0) }
    }
    
    static func saveServerCredentials(username: String, password: String) {
        save(username, for: .serverUsername)
        save(password, for: .serverPassword)
        save(username, for: .username)
        save(password, for: .password)
    }

    /// Alias for backward compatibility
    static func saveXtreamCredentials(username: String, password: String) {
        saveServerCredentials(username: username, password: password)
    }

    static func loadServerUsername() -> String? {
        load(.serverUsername) ?? load(.xtreamUsername) ?? load(.username)
    }

    static func loadServerPassword() -> String? {
        load(.serverPassword) ?? load(.xtreamPassword) ?? load(.password)
    }

    /// Aliases for backward compatibility
    static func loadXtreamUsername() -> String? { loadServerUsername() }
    static func loadXtreamPassword() -> String? { loadServerPassword() }

    static var hasStoredCredentials: Bool {
        load(.baseURL) != nil && loadServerUsername() != nil && loadServerPassword() != nil
    }

    // MARK: - Fresh Install Detection

    private static let installMarkerKey = "br.com.alphax.player.installed"

    /// Returns `true` on the very first launch after a fresh install (or reinstall).
    /// iOS keeps Keychain items across uninstall/reinstall, but UserDefaults is wiped.
    /// We use a UserDefaults marker: if absent, this is a fresh install → clear stale Keychain.
    static func clearKeychainIfFreshInstall() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: installMarkerKey) { return }
        // Fresh install detected — wipe stale credentials from previous install
        AppLogger.auth.info("Fresh install detected — clearing stale Keychain data")
        clearAll()
        defaults.set(true, forKey: installMarkerKey)
    }
}

// AlphaX — Activation state persistence.
//
// Single source of truth for whether the device is unlocked and how. All
// values live in the Keychain (which survives reinstall on the same Apple ID)
// plus a mirror in NSUbiquitousKeyValueStore for the trial start date so the
// 7-day clock follows the user across iPhones in the same iCloud account.
//
// Read this file, not Keychain directly — every other file should go through
// `ActivationStore.shared`.

import Foundation

enum EntitlementSource: String, Codable {
    case none = ""
    case iap = "iap"
    case paired = "paired"
}

@MainActor
final class ActivationStore: ObservableObject {
    static let shared = ActivationStore()

    private let iCloudStore = NSUbiquitousKeyValueStore.default
    private let iCloudTrialKey = "br.com.alphax.player.trialStartDate"

    @Published private(set) var trialStartDate: Date?
    @Published private(set) var entitlementSource: EntitlementSource = .none
    @Published private(set) var iapTransactionID: String?
    @Published private(set) var iapOriginalTransactionID: String?
    @Published private(set) var pairToken: String?
    @Published private(set) var panelFeatures: PanelFeatures?
    @Published private(set) var panelPreset: PanelPreset?
    @Published private(set) var panelDisplayName: String?
    @Published private(set) var panelExpiresAt: String?

    private init() {
        reload()
        iCloudStore.synchronize()
        observeICloud()
    }

    /// Re-reads everything from Keychain. Call after external mutations
    /// (StoreKit transaction, panel pairing) if you bypass the helpers below.
    func reload() {
        trialStartDate = readTrialStart()
        entitlementSource = EntitlementSource(
            rawValue: KeychainHelper.load(.entitlementSource) ?? ""
        ) ?? .none
        iapTransactionID = KeychainHelper.load(.iapTransactionID)
        iapOriginalTransactionID = KeychainHelper.load(.iapOriginalTransactionID)
        pairToken = KeychainHelper.load(.pairToken)
        panelFeatures = decode(KeychainHelper.load(.panelFeaturesJSON))
        panelPreset = decode(KeychainHelper.load(.panelPresetJSON))
        panelDisplayName = KeychainHelper.load(.panelDisplayName)
        panelExpiresAt = KeychainHelper.load(.panelExpiresAt)
    }

    // MARK: - Trial

    /// Records the trial start (idempotent — earliest known date wins). Mirrors
    /// to iCloud KV so a new device sharing the same iCloud account inherits
    /// the trial clock instead of restarting it.
    func startTrialIfNeeded() {
        let now = Date()
        let earliest = [readKeychainTrialStart(), readICloudTrialStart(), now]
            .compactMap { $0 }
            .min() ?? now
        writeTrialStart(earliest)
        trialStartDate = earliest
    }

    /// Returns the trial start as recorded across both stores. Reads-only.
    func currentTrialStart() -> Date? { readTrialStart() }

    // MARK: - IAP

    func recordIAPUnlock(transactionID: String, originalTransactionID: String) {
        KeychainHelper.save(EntitlementSource.iap.rawValue, for: .entitlementSource)
        KeychainHelper.save(transactionID, for: .iapTransactionID)
        KeychainHelper.save(originalTransactionID, for: .iapOriginalTransactionID)
        // Clear pair-related keys — IAP supersedes panel.
        KeychainHelper.delete(.pairToken)
        KeychainHelper.delete(.panelFeaturesJSON)
        KeychainHelper.delete(.panelPresetJSON)
        reload()
    }

    func revokeIAP() {
        // Called when a refund/revoke is detected via Transaction.updates.
        guard entitlementSource == .iap else { return }
        clearEntitlement()
    }

    // MARK: - Panel pairing

    func recordPanelPairing(
        token: String,
        features: PanelFeatures,
        preset: PanelPreset?,
        displayName: String? = nil,
        expiresAt: String? = nil
    ) {
        KeychainHelper.save(EntitlementSource.paired.rawValue, for: .entitlementSource)
        KeychainHelper.save(token, for: .pairToken)
        if let json = encode(features) {
            KeychainHelper.save(json, for: .panelFeaturesJSON)
        }
        if let preset, let json = encode(preset) {
            KeychainHelper.save(json, for: .panelPresetJSON)
        } else {
            KeychainHelper.delete(.panelPresetJSON)
        }
        savePanelMetadata(displayName: displayName, expiresAt: expiresAt)
        // Clear IAP keys — paired supersedes (rare; usually one or the other).
        KeychainHelper.delete(.iapTransactionID)
        KeychainHelper.delete(.iapOriginalTransactionID)
        reload()
    }

    func updatePanelEntitlement(
        features: PanelFeatures,
        preset: PanelPreset?,
        displayName: String? = nil,
        expiresAt: String? = nil
    ) {
        guard entitlementSource == .paired else { return }
        if let json = encode(features) {
            KeychainHelper.save(json, for: .panelFeaturesJSON)
        }
        if let preset, let json = encode(preset) {
            KeychainHelper.save(json, for: .panelPresetJSON)
        } else {
            KeychainHelper.delete(.panelPresetJSON)
        }
        savePanelMetadata(displayName: displayName, expiresAt: expiresAt)
        reload()
    }

    private func savePanelMetadata(displayName: String?, expiresAt: String?) {
        if let displayName, !displayName.isEmpty {
            KeychainHelper.save(displayName, for: .panelDisplayName)
        }
        if let expiresAt, !expiresAt.isEmpty {
            KeychainHelper.save(expiresAt, for: .panelExpiresAt)
        }
    }

    func revokePairing() {
        guard entitlementSource == .paired else { return }
        clearEntitlement()
    }

    // MARK: - Private helpers

    private func clearEntitlement() {
        KeychainHelper.delete(.entitlementSource)
        KeychainHelper.delete(.iapTransactionID)
        KeychainHelper.delete(.iapOriginalTransactionID)
        KeychainHelper.delete(.pairToken)
        KeychainHelper.delete(.panelFeaturesJSON)
        KeychainHelper.delete(.panelPresetJSON)
        KeychainHelper.delete(.panelDisplayName)
        KeychainHelper.delete(.panelExpiresAt)
        reload()
    }

    private func encode<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func decode<T: Decodable>(_ json: String?) -> T? {
        guard let json, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Trial storage (Keychain + iCloud KV mirror)

    private func readKeychainTrialStart() -> Date? {
        guard let raw = KeychainHelper.load(.trialStartDate),
              let interval = TimeInterval(raw) else { return nil }
        return Date(timeIntervalSince1970: interval)
    }

    private func readICloudTrialStart() -> Date? {
        let value = iCloudStore.double(forKey: iCloudTrialKey)
        guard value > 0 else { return nil }
        return Date(timeIntervalSince1970: value)
    }

    private func readTrialStart() -> Date? {
        let dates = [readKeychainTrialStart(), readICloudTrialStart()].compactMap { $0 }
        return dates.min()
    }

    private func writeTrialStart(_ date: Date) {
        let interval = date.timeIntervalSince1970
        KeychainHelper.save(String(interval), for: .trialStartDate)
        iCloudStore.set(interval, forKey: iCloudTrialKey)
        iCloudStore.synchronize()
    }

    private func observeICloud() {
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: iCloudStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reload()
            }
        }
    }
}

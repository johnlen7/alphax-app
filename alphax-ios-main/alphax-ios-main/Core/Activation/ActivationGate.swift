// AlphaX — Activation gate.
//
// Pure function on top of `ActivationStore` that the root view consults to
// decide whether to show the app, the trial banner, or the paywall.
//
// `ActivationGate` is intentionally small and synchronous. The real state
// lives in `ActivationStore`; this file just translates raw values into a
// single enum the UI can pattern-match.

import Foundation
import Combine

enum ActivationStatus: Equatable {
    case loading
    case unlockedIAP                              // App Store purchase — full freedom
    case unlockedPanel(PanelFeatures, PanelPreset?) // Paired with admin panel
    case trial(daysLeft: Int)                     // Trial running, app fully usable
    case locked                                   // Trial expired, no entitlement → Paywall
}

@MainActor
final class ActivationGate: ObservableObject {
    static let shared = ActivationGate()

    /// Length of the free trial. Apple has no built-in mechanism for trials
    /// on non-consumables, so we enforce it client-side. The start date lives
    /// in Keychain (survives reinstall) and iCloud KV (survives device swap).
    static let trialLengthDays = 7

    @Published private(set) var status: ActivationStatus = .loading

    private let store: ActivationStore
    private var cancellables = Set<AnyCancellable>()

    private init(store: ActivationStore = .shared) {
        self.store = store
        recompute()

        // Recompute when any of the underlying values change.
        store.$entitlementSource
            .combineLatest(store.$trialStartDate, store.$panelFeatures, store.$panelPreset)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.recompute()
            }
            .store(in: &cancellables)
    }

    /// Recomputes status from the current store values. Cheap; safe to call
    /// from a `.task` on app launch and after every state mutation.
    func recompute() {
        switch store.entitlementSource {
        case .iap:
            status = .unlockedIAP
            return
        case .paired:
            let features = store.panelFeatures ?? .unlockedAll
            status = .unlockedPanel(features, store.panelPreset)
            return
        case .none:
            break
        }

        guard let start = store.trialStartDate else {
            // No trial yet — caller shows the welcome paywall with a "Start
            // free trial" button. We do NOT auto-start the trial here so the
            // user always sees what they're agreeing to.
            status = .locked
            return
        }

        let daysElapsed = Self.daysBetween(start, and: Date())
        let daysLeft = max(0, Self.trialLengthDays - daysElapsed)
        if daysLeft > 0 {
            status = .trial(daysLeft: daysLeft)
        } else {
            status = .locked
        }
    }

    /// Convenience for the trial banner: total trial days minus elapsed.
    var daysLeftInTrial: Int? {
        if case .trial(let days) = status { return days }
        return nil
    }

    /// Returns true when the app's main UI should be visible (any unlocked
    /// path, including an active trial).
    var isAppUsable: Bool {
        switch status {
        case .unlockedIAP, .unlockedPanel, .trial:
            return true
        case .loading, .locked:
            return false
        }
    }

    /// Effective set of input methods (M3U upload / URL / Xtream login) for
    /// the current activation. IAP users and trial users get everything.
    /// Panel users get whatever the admin allowed.
    var effectiveFeatures: PanelFeatures {
        switch status {
        case .unlockedPanel(let features, _):
            return features
        case .unlockedIAP, .trial, .loading, .locked:
            return .unlockedAll
        }
    }

    var activePreset: PanelPreset? {
        if case .unlockedPanel(_, let preset) = status { return preset }
        return nil
    }

    // MARK: - Panel re-sync
    //
    // When the app is paired but the customer adds/changes the playlist
    // configuration *later* in activate.php (Step 2 of the activation page),
    // the iOS app must re-fetch the entitlement to pick up the new preset.
    //
    // Called on scene-active and from the manual "Refresh activation"
    // button in Settings. Cheap (one HTTPS GET) so safe to run on every
    // foreground.

    private var refreshTask: Task<Void, Never>?

    /// Re-fetches features + preset from `entitlement.php` and updates
    /// `ActivationStore`. No-op if not currently `.unlockedPanel`. Returns the
    /// fresh PanelPreset (or `nil`) so callers can chain `applyPanelPreset`.
    @discardableResult
    func refreshPanelEntitlement() async -> PanelPreset? {
        guard case .unlockedPanel = status,
              let token = ActivationStore.shared.pairToken else {
            return nil
        }
        let mac = DeviceMAC.current
        do {
            let response = try await AlphaXPanelClient.shared.entitlement(
                token: token, mac: mac
            )
            switch response.status {
            case "active":
                if let features = response.features {
                    ActivationStore.shared.updatePanelEntitlement(
                        features: features,
                        preset: response.preset,
                        displayName: response.userDisplayName,
                        expiresAt: response.expiresAt
                    )
                    recompute() // status enum value changes when preset changes
                }
                return response.preset
            case "suspended", "expired":
                // Admin disabled the user. Drop the entitlement so the
                // user is sent back to the Paywall on next gate evaluation.
                ActivationStore.shared.revokePairing()
                recompute()
                return nil
            default:
                return nil
            }
        } catch {
            AppLogger.auth.warning("Entitlement refresh failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Convenience wrapper that schedules a refresh from non-async contexts
    /// (scenePhase handlers). Cancels any in-flight refresh first.
    func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refreshPanelEntitlement()
        }
    }

    // MARK: - Date math

    private static func daysBetween(_ start: Date, and end: Date) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        return calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0
    }
}

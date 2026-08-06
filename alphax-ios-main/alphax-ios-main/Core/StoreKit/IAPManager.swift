// AlphaX — StoreKit 2 in-app purchase manager.
//
// Single non-consumable product (`br.com.alphax.player.unlock`) priced at
// R$ 29,90. The trial of 7 days is enforced client-side by ActivationGate;
// StoreKit only handles the actual purchase + restore.
//
// This file is the only place that touches the StoreKit framework. Everything
// downstream (UI, gates) consumes published state from here.

import Foundation
import StoreKit

@MainActor
final class IAPManager: ObservableObject {
    static let shared = IAPManager()

    nonisolated static let unlockProductID = "br.com.alphax.player.unlock"

    enum PurchasePhase: Equatable {
        case idle
        case loadingProduct
        case purchasing
        case restoring
        case succeeded
        case cancelled
        case failed(String)
    }

    @Published private(set) var product: Product?
    @Published private(set) var phase: PurchasePhase = .idle
    @Published private(set) var isUnlocked: Bool = false

    private var transactionListener: Task<Void, Never>?

    private init() {}

    // MARK: - Lifecycle

    /// Call once at app launch. Loads the product, syncs current entitlements,
    /// and starts listening for transaction updates (refunds, family-sharing
    /// revokes, deferred purchases).
    func bootstrap() {
        Task { await loadProduct() }
        Task { await syncEntitlements() }
        startTransactionListener()
    }

    // MARK: - Product loading

    func loadProduct() async {
        phase = .loadingProduct
        do {
            let products = try await Product.products(for: [Self.unlockProductID])
            product = products.first
            phase = .idle
        } catch {
            AppLogger.auth.error("IAP product load failed: \(error.localizedDescription, privacy: .public)")
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Purchase

    func purchase() async {
        guard let product else {
            phase = .failed(String(localized: "iap.error_no_product"))
            return
        }
        phase = .purchasing
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try Self.checkVerified(verification)
                await applyEntitlement(from: transaction)
                await transaction.finish()
                phase = .succeeded
            case .userCancelled:
                phase = .cancelled
            case .pending:
                // Awaiting parental approval / SCA — user will be notified by
                // StoreKit when it resolves; transaction listener picks it up.
                phase = .idle
            @unknown default:
                phase = .idle
            }
        } catch {
            AppLogger.auth.error("IAP purchase failed: \(error.localizedDescription, privacy: .public)")
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Restore

    func restore() async {
        phase = .restoring
        do {
            try await AppStore.sync()
            await syncEntitlements()
            phase = isUnlocked ? .succeeded : .failed(String(localized: "iap.error_no_purchase_to_restore"))
        } catch {
            AppLogger.auth.error("IAP restore failed: \(error.localizedDescription, privacy: .public)")
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Entitlement sync

    /// Reads `Transaction.currentEntitlements` and updates ActivationStore.
    /// Called on launch, after restore, and from the transaction listener.
    func syncEntitlements() async {
        var found = false
        for await result in Transaction.currentEntitlements {
            guard let transaction = try? Self.checkVerified(result) else { continue }
            guard transaction.productID == Self.unlockProductID else { continue }
            if transaction.revocationDate == nil {
                await applyEntitlement(from: transaction)
                found = true
            }
        }
        if !found && isUnlocked {
            // Entitlement disappeared (refund) — revoke locally.
            ActivationStore.shared.revokeIAP()
            isUnlocked = false
        }
    }

    private func applyEntitlement(from transaction: Transaction) async {
        let txID = String(transaction.id)
        let originalID = String(transaction.originalID)
        ActivationStore.shared.recordIAPUnlock(
            transactionID: txID,
            originalTransactionID: originalID
        )
        isUnlocked = true
    }

    // MARK: - Transaction listener

    private func startTransactionListener() {
        transactionListener?.cancel()
        transactionListener = Task.detached { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                guard let transaction = try? Self.checkVerified(update) else { continue }
                guard transaction.productID == Self.unlockProductID else { continue }
                await self.handleTransactionUpdate(transaction)
            }
        }
    }

    private func handleTransactionUpdate(_ transaction: Transaction) async {
        if transaction.revocationDate != nil {
            ActivationStore.shared.revokeIAP()
            isUnlocked = false
        } else {
            await applyEntitlement(from: transaction)
        }
        await transaction.finish()
    }

    // MARK: - JWS verification

    enum VerificationError: Error {
        case unverified(String)
    }

    /// Pure function — no actor state touched. Marked `nonisolated` so the
    /// detached transaction-listener task can call it without hopping back to
    /// the main actor for every transaction.
    nonisolated private static func checkVerified<T: Sendable>(
        _ result: VerificationResult<T>
    ) throws -> T {
        switch result {
        case .unverified(_, let error):
            throw VerificationError.unverified(error.localizedDescription)
        case .verified(let value):
            return value
        }
    }

    deinit {
        transactionListener?.cancel()
    }
}

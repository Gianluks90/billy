//
//  PurchaseObserver.swift
//  billy
//
//  The bridge between StoreKit 2 and `EntitlementStore`. It never decides anything: it collects the verified
//  transactions and hands them to `PlusProducts`, then gives the answer to the entitlements.
//

import Foundation
import Observation
import StoreKit

/// Listens to StoreKit for the whole life of the app (like an event listener registered once at startup).
/// `Transaction.updates` is where purchases made elsewhere arrive: offer codes redeemed in the App Store,
/// "Ask to Buy" approvals, a purchase made on another device, renewals and refunds.
@MainActor
@Observable
final class PurchaseObserver {
    private let entitlements: EntitlementStore
    private var updatesTask: Task<Void, Never>?

    /// True while "Restore purchases" is talking to the App Store.
    private(set) var isRestoring = false
    /// What went wrong the last time, in words for the user (nil = nothing to say).
    private(set) var problem: String?

    init(entitlements: EntitlementStore) {
        self.entitlements = entitlements
    }

    /// Call once at launch: starts listening, and reads what the user already owns.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { await refresh() }
    }

    /// A transaction that just happened (from the store view, the redemption sheet or the listener).
    func handle(_ result: VerificationResult<Transaction>) async {
        // Unverified = the signature doesn't check out: it grants nothing and is not finished.
        guard case .verified(let transaction) = result else { return }
        await transaction.finish()
        await refresh()
    }

    /// Reads the current entitlements (verified ones only) and updates the plan.
    func refresh() async {
        var records: [PurchaseRecord] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            records.append(PurchaseRecord(
                productID: transaction.productID,
                revocationDate: transaction.revocationDate,
                expirationDate: transaction.expirationDate
            ))
        }
        entitlements.applyPurchases(PlusProducts.plan(from: records))
    }

    /// "Restore purchases": asks the App Store to send the purchases again (new device, reinstall).
    func restore() async {
        isRestoring = true
        defer { isRestoring = false }
        do {
            try await AppStore.sync()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
        await refresh()
    }

    func clearProblem() { problem = nil }
}

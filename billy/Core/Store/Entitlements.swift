//
//  Entitlements.swift
//  billy
//

import Foundation
import Observation

/// What the user has: the free app, or Billy Plus (monthly "Supportami" or one-time purchase, same rights).
nonisolated enum Plan: String, Sendable {
    case free
    case plus
}

/// The things that need Plus. Everything else is free.
nonisolated enum PlusFeature: CaseIterable, Sendable {
    case iCloudSync
    case sharedAccount
}

/// The ONE place that knows what is unlocked: features ask `isUnlocked(_:)` and never look at purchases.
///
/// The plan comes from the verified StoreKit purchases (`PurchaseObserver` calls `applyPurchases`): a monthly
/// subscription, a one-time purchase or an Apple offer code all end up here as the same `.plus`.
/// The last known answer is kept in `UserDefaults` only so the app knows at launch, offline and before StoreKit
/// has answered, whether to switch iCloud on (the storage mode is read once, at launch). It is a cache, not
/// a source of truth: StoreKit overwrites it at every launch and on every change.
@Observable
final class EntitlementStore {
    /// Same key the old debug switch used: it keeps meaning "forced by hand" (see `setDebugPlan`).
    private static let debugKey = "plan"
    private static let purchasedKey = "plan.purchased"

    /// What the verified purchases say (or what they said the last time we heard from StoreKit).
    private(set) var purchasedPlan: Plan
    /// Forced by hand to try the Plus features: only honored in DEBUG builds.
    private(set) var debugPlan: Plan
    private let defaults: UserDefaults?

    /// With `defaults` the answers are saved; without, they live only in memory (tests, previews).
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        purchasedPlan = defaults?.string(forKey: Self.purchasedKey).flatMap(Plan.init(rawValue:)) ?? .free
        debugPlan = defaults?.string(forKey: Self.debugKey).flatMap(Plan.init(rawValue:)) ?? .free
    }

    var plan: Plan {
        #if DEBUG
        if debugPlan == .plus { return .plus }
        #endif
        return purchasedPlan
    }

    func isUnlocked(_ feature: PlusFeature) -> Bool {
        plan == .plus
    }

    /// The verdict of the verified StoreKit transactions (see `PlusProducts.plan(from:now:)`).
    func applyPurchases(_ newPlan: Plan) {
        purchasedPlan = newPlan
        defaults?.set(newPlan.rawValue, forKey: Self.purchasedKey)
    }

    /// The switch in the settings to try the Plus features without buying. Ignored in Release builds.
    func setDebugPlan(_ newPlan: Plan) {
        debugPlan = newPlan
        defaults?.set(newPlan.rawValue, forKey: Self.debugKey)
    }
}

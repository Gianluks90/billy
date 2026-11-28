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
/// TODO(StoreKit): `plan` is stored in `UserDefaults` for now; it will come from the verified StoreKit 2
/// transactions (purchase, subscription and Apple offer codes) and must not be editable by the user.
@Observable
final class EntitlementStore {
    private static let planKey = "plan"

    private(set) var plan: Plan
    private let defaults: UserDefaults?

    /// With `defaults` the plan is saved; without, it lives only in memory (tests, previews).
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        plan = defaults?.string(forKey: Self.planKey).flatMap(Plan.init(rawValue:)) ?? .free
    }

    func isUnlocked(_ feature: PlusFeature) -> Bool {
        plan == .plus
    }

    /// Placeholder for the purchase flow (and the debug switch in the settings).
    func setPlan(_ newPlan: Plan) {
        plan = newPlan
        defaults?.set(newPlan.rawValue, forKey: Self.planKey)
    }
}

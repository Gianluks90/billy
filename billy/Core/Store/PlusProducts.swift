//
//  PlusProducts.swift
//  billy
//
//  Which purchases mean "Billy Plus". Pure logic, no StoreKit import: `PurchaseObserver` turns the verified
//  StoreKit transactions into `PurchaseRecord`s, and this decides what they are worth. That keeps the rule
//  testable without the App Store.
//

import Foundation

/// The few facts about a verified transaction that decide whether it still counts.
nonisolated struct PurchaseRecord: Equatable, Sendable {
    var productID: String
    /// Set when the App Store refunded or revoked the purchase.
    var revocationDate: Date?
    /// Set for subscriptions: when the paid period ends.
    var expirationDate: Date?
}

nonisolated enum PlusProducts {
    /// "Supportami": the auto-renewable subscription (a month).
    static let monthly = "com.gianlucamarino.billy.plus.monthly"
    /// The one-time purchase. It gives the same rights as the subscription, forever.
    static let lifetime = "com.gianlucamarino.billy.plus.lifetime"

    /// In the order the store shows them.
    static let all = [monthly, lifetime]

    /// Plus if at least one record is a known product that is neither revoked nor expired.
    /// A product we don't know (a future one, a typo) grants nothing: better to ask than to give away.
    static func plan(from records: [PurchaseRecord], now: Date = .now) -> Plan {
        records.contains { isActive($0, now: now) } ? .plus : .free
    }

    private static func isActive(_ record: PurchaseRecord, now: Date) -> Bool {
        guard all.contains(record.productID) else { return false }
        if record.revocationDate != nil { return false }
        if let expirationDate = record.expirationDate, expirationDate <= now { return false }
        return true
    }
}

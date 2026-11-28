//
//  ModelTypes.swift
//  billy
//
//  Swift enums for values stored as plain strings in Core Data ("kindRaw", "categoryCode", ...).
//  Strings (not Core Data enums) keep the CloudKit schema stable: adding a case never needs a migration.
//

import Foundation

/// Fixed spending categories. Stored as a string code, never as an entity or relationship,
/// so data and analysis stay stable (and shares stay self-contained).
nonisolated enum CategoryCode: String, CaseIterable, Sendable {
    case casa
    case cibo
    case trasporti
    case salute
    case svago
    case shopping
    case abbonamenti
    case altro
    case entrate

    /// Essential categories: Billy never lectures about them.
    var isEssential: Bool { self == .casa || self == .salute }
}

nonisolated enum AccountKind: String, CaseIterable, Sendable {
    case card, bank, savings, cash
}

nonisolated enum TransactionKind: String, CaseIterable, Sendable {
    case expense, income
    /// Money moved between two accounts: not counted as spending.
    case transfer
}

nonisolated enum RecurrenceFrequency: String, CaseIterable, Sendable {
    case weekly, monthly, yearly
}

nonisolated enum WishlistStatus: String, CaseIterable, Sendable {
    case wanted, bought, dropped
}

nonisolated enum ExaggerationPeriod: String, CaseIterable, Sendable {
    case week, month
}

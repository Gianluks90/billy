//
//  ModelTypes.swift
//  billy
//
//  Swift enums for values stored as plain strings in Core Data ("kindRaw", "categoryCode", ...).
//  Strings (not Core Data enums) keep the CloudKit schema stable: adding a case never needs a migration.
//

import Foundation

/// What a household is for. Everybody has ONE personal household (their own money, never shared). The shared
/// account lives in a SECOND household of kind `common`: it is the only graph that is shared through CloudKit.
nonisolated enum HouseholdKind: String, CaseIterable, Sendable {
    case personal
    case common
}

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
    case finanziamenti
    case altro
    case entrate

    /// Essential categories: Billy never lectures about them (installments are a commitment, not a whim).
    var isEssential: Bool { self == .casa || self == .salute || self == .finanziamenti }

    /// Categories a movement of this kind can have: expenses use every category except `entrate`,
    /// income uses only `entrate`, and transfers have no category.
    static func categories(for kind: MovementKind) -> [CategoryCode] {
        switch kind {
        case .expense: allCases.filter { $0 != .entrate }
        case .income: [.entrate]
        case .transfer: []
        }
    }

    /// The category a new movement of this kind starts with.
    static func defaultCategory(for kind: MovementKind) -> CategoryCode {
        switch kind {
        case .expense: .cibo
        case .income: .entrate
        case .transfer: .altro
        }
    }
}

nonisolated enum AccountKind: String, CaseIterable, Sendable {
    case card, bank, savings, cash
}

nonisolated enum MovementKind: String, CaseIterable, Sendable {
    case expense, income
    /// Money moved between two accounts: not counted as spending.
    case transfer

    /// Effect on the overall balance: spending lowers it, income raises it, transfers are neutral.
    var sign: Int64 {
        switch self {
        case .expense: -1
        case .income: 1
        case .transfer: 0
        }
    }
}

nonisolated enum RecurrenceFrequency: String, CaseIterable, Sendable {
    case weekly, monthly, yearly
}

nonisolated enum WishlistStatus: String, CaseIterable, Sendable {
    case wanted, bought, dropped
}

/// How a planned purchase is paid: all at once, or in installments.
nonisolated enum PlanPayment: String, CaseIterable, Sendable {
    case once, installments
}

nonisolated enum ExaggerationPeriod: String, CaseIterable, Sendable {
    case week, month
}

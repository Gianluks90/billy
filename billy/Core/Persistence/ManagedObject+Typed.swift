//
//  ManagedObject+Typed.swift
//  billy
//
//  Typed accessors on top of the generated Core Data classes: enums over the raw strings,
//  and Money over the raw cents. Amounts are always stored as positive magnitudes:
//  the sign comes from the transaction kind (expense / income / transfer).
//

import CoreData

extension Account {
    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw ?? "") ?? .bank }
        set { kindRaw = newValue.rawValue }
    }

    var initialBalance: Money {
        get { Money(cents: initialBalanceCents, currencyCode: currencyCode ?? Money.defaultCurrencyCode) }
        set { initialBalanceCents = newValue.cents; currencyCode = newValue.currencyCode }
    }
}

extension Transaction {
    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw ?? "") ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var category: CategoryCode {
        get { CategoryCode(rawValue: categoryCode ?? "") ?? .altro }
        set { categoryCode = newValue.rawValue }
    }

    /// Positive amount in the currency of the source account.
    var amount: Money {
        Money(cents: amountCents, currencyCode: account?.currencyCode ?? Money.defaultCurrencyCode)
    }
}

extension Subcategory {
    var parentCategory: CategoryCode {
        get { CategoryCode(rawValue: parentCategoryCode ?? "") ?? .altro }
        set { parentCategoryCode = newValue.rawValue }
    }
}

extension RecurringRule {
    var frequency: RecurrenceFrequency {
        get { RecurrenceFrequency(rawValue: frequencyRaw ?? "") ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw ?? "") ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var category: CategoryCode {
        get { CategoryCode(rawValue: categoryCode ?? "") ?? .altro }
        set { categoryCode = newValue.rawValue }
    }
}

extension WishlistItem {
    var status: WishlistStatus {
        get { WishlistStatus(rawValue: statusRaw ?? "") ?? .wanted }
        set { statusRaw = newValue.rawValue }
    }
}

extension ExaggerationRule {
    var period: ExaggerationPeriod {
        get { ExaggerationPeriod(rawValue: periodRaw ?? "") ?? .week }
        set { periodRaw = newValue.rawValue }
    }

    var category: CategoryCode {
        get { CategoryCode(rawValue: categoryCode ?? "") ?? .altro }
        set { categoryCode = newValue.rawValue }
    }
}

//
//  ManagedObject+Typed.swift
//  billy
//
//  Typed accessors on top of the generated Core Data classes: enums over the raw strings,
//  and Money over the raw cents. Amounts are always stored as positive magnitudes:
//  the sign comes from the movement kind (expense / income / transfer).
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

    /// Initial balance plus everything that moved through this account: expenses go out, income comes in,
    /// transfers leave the source account (`account`) and arrive in the destination one.
    var balance: Money {
        var cents = initialBalanceCents
        for movement in (outgoingMovements as? Set<Movement>) ?? [] {
            switch movement.kind {
            case .expense: cents -= movement.amountCents
            case .income: cents += movement.amountCents
            case .transfer: cents -= movement.amountCents
            }
        }
        for movement in (incomingMovements as? Set<Movement>) ?? [] where movement.kind == .transfer {
            cents += movement.amountCents
        }
        return Money(cents: cents, currencyCode: currencyCode ?? Money.defaultCurrencyCode)
    }
}

extension Movement {
    var kind: MovementKind {
        get { MovementKind(rawValue: kindRaw ?? "") ?? .expense }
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

    /// Effect on the overall balance: negative for expenses, positive for income, zero for transfers.
    /// The stored amount stays positive; use this wherever a sum or a displayed sign is needed.
    var signedAmount: Money {
        Money(cents: amountCents * kind.sign, currencyCode: amount.currencyCode)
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

    var kind: MovementKind {
        get { MovementKind(rawValue: kindRaw ?? "") ?? .expense }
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

//
//  ManagedObject+Typed.swift
//  billy
//
//  Typed accessors on top of the generated Core Data classes: enums over the raw strings,
//  and Money over the raw cents. Amounts are always stored as positive magnitudes:
//  the sign comes from the movement kind (expense / income / transfer).
//

import CoreData

extension Household {
    var kind: HouseholdKind {
        get { HouseholdKind(rawValue: kindRaw ?? "") ?? .personal }
        set { kindRaw = newValue.rawValue }
    }

    var isCommon: Bool { kind == .common }
}

extension Account {
    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw ?? "") ?? .bank }
        set { kindRaw = newValue.rawValue }
    }

    var initialBalance: Money {
        get { Money(cents: initialBalanceCents, currencyCode: currencyCode ?? Money.defaultCurrencyCode) }
        set { initialBalanceCents = newValue.cents; currencyCode = newValue.currencyCode }
    }

    /// The balance today: see `balance(asOf:calendar:)`.
    var balance: Money { balance(asOf: .now) }

    /// Initial balance plus everything that has moved through this account up to `now`: expenses go out, income comes
    /// in, transfers leave the source account (`account`) and arrive in the destination one.
    /// A movement dated after today is only planned: it doesn't count until its day (see `ChartData.isFuture`).
    /// A movement with no date counts, as it always did.
    func balance(asOf now: Date, calendar: Calendar = .current) -> Money {
        func happened(_ movement: Movement) -> Bool {
            movement.date.map { !ChartData.isFuture($0, now: now, calendar: calendar) } ?? true
        }

        var cents = initialBalanceCents
        for movement in (outgoingMovements as? Set<Movement>) ?? [] where happened(movement) {
            switch movement.kind {
            case .expense: cents -= movement.amountCents
            case .income: cents += movement.amountCents
            case .transfer: cents -= movement.amountCents
            }
        }
        for movement in (incomingMovements as? Set<Movement>) ?? [] where movement.kind == .transfer && happened(movement) {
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

    /// Dated after today: planned, not happened yet, so it counts for nothing (see `ChartData.isFuture`).
    /// A movement with no date is not planned.
    func isPlanned(asOf now: Date = .now, calendar: Calendar = .current) -> Bool {
        date.map { ChartData.isFuture($0, now: now, calendar: calendar) } ?? false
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

extension Goal {
    /// The deposits, oldest first (the same order everywhere, so the same data always gives the same backup).
    var sortedDeposits: [GoalDeposit] {
        ((deposits as? Set<GoalDeposit>) ?? []).sorted {
            ($0.date ?? .distantPast, $0.amountCents) < ($1.date ?? .distantPast, $1.amountCents)
        }
    }

    /// Put aside so far: what the goal started with plus every deposit (taken-back money counts negative), never
    /// below zero.
    var totalSavedCents: Int64 {
        let deposited = ((deposits as? Set<GoalDeposit>) ?? []).reduce(Int64(0)) { $0 + $1.amountCents }
        return max(0, savedCents + deposited)
    }
}

extension PlannedPurchase {
    var payment: PlanPayment {
        get { PlanPayment(rawValue: paymentRaw ?? "") ?? .once }
        set { paymentRaw = newValue.rawValue }
    }

    /// Everything that will go out: the whole price at once, or the down payment plus every installment.
    var totalCents: Int64 {
        switch payment {
        case .once: priceCents
        case .installments: downPaymentCents + Int64(installmentCount) * installmentCents
        }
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

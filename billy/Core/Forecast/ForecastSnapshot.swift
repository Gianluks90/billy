//
//  ForecastSnapshot.swift
//  billy
//
//  From the household (Core Data) to the plain values the forecast works on.
//

import CoreData
import Foundation

enum ForecastSnapshot {
    /// What the forecast needs to know about the household today.
    ///
    /// "Liquid" accounts are the ones in the base currency that are not savings: their sum is the starting balance,
    /// and only what goes through them matters. A transfer between liquid accounts changes nothing; one to or from a
    /// savings account moves liquid money out or in.
    static func input(for household: Household, now: Date = .now, calendar: Calendar = .current) -> ForecastInput {
        let baseCurrency = household.baseCurrencyCode
        func isLiquid(_ account: Account?) -> Bool {
            guard let account else { return false }
            return !account.isSavings && (account.currencyCode ?? Money.defaultCurrencyCode) == baseCurrency
        }

        let movements = Array((household.movements as? Set<Movement>) ?? [])

        // Starting balance: the liquid accounts today (planned movements are not in it yet).
        let start = household.sortedAccounts
            .filter(isLiquid)
            .reduce(Int64(0)) { $0 + $1.balance(asOf: now, calendar: calendar).cents }

        // Recurring payments. An income counts for the lowest of its last registered amounts.
        let recurring = ((household.recurringRules as? Set<RecurringRule>) ?? [])
            .compactMap { rule -> ForecastRecurring? in
                guard rule.kind != .transfer, isLiquid(rule.account) else { return nil }
                let cents: Int64
                if rule.kind == .income {
                    let registered = ((rule.movements as? Set<Movement>) ?? [])
                        .filter { !$0.isPlanned(asOf: now, calendar: calendar) }
                        .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
                        .map(\.amountCents)
                    cents = ForecastEstimates.expectedIncome(usualCents: rule.amountCents, registeredCents: registered)
                } else {
                    cents = rule.amountCents
                }
                return ForecastRecurring(
                    name: rule.name ?? "", cents: cents, isIncome: rule.kind == .income,
                    nextDue: rule.nextDueDate, endDate: rule.endDate, schedule: rule.schedule
                )
            }
            .sorted { ($0.name, $0.cents) < ($1.name, $1.cents) }

        // Planned (future) movements: they count from their day.
        let planned = movements
            .filter { $0.isPlanned(asOf: now, calendar: calendar) }
            .compactMap { movement -> ForecastPlanned? in
                guard let date = movement.date else { return nil }
                let cents: Int64
                switch movement.kind {
                case .expense: cents = isLiquid(movement.account) ? -movement.amountCents : 0
                case .income: cents = isLiquid(movement.account) ? movement.amountCents : 0
                case .transfer:
                    let from = isLiquid(movement.account)
                    let to = isLiquid(movement.destinationAccount)
                    cents = from && !to ? -movement.amountCents : (!from && to ? movement.amountCents : 0)
                }
                return cents == 0 ? nil : ForecastPlanned(date: date, cents: cents)
            }
            .sorted { ($0.date, $0.cents) < ($1.date, $1.cents) }

        // What is spent on everything that is not a recurring payment.
        let samples = movements.compactMap { movement -> SpendingSample? in
            guard
                movement.kind == .expense, isLiquid(movement.account),
                let date = movement.date, !movement.isPlanned(asOf: now, calendar: calendar)
            else { return nil }
            return SpendingSample(date: date, cents: movement.amountCents, isRecurringPayment: movement.recurringRule != nil)
        }
        let variable = ForecastEstimates.variableMonthlyCents(
            samples, historyStart: movements.compactMap(\.date).min(), now: now, calendar: calendar
        )

        return ForecastInput(
            startBalanceCents: start, recurring: recurring, planned: planned, variableMonthlyCents: variable ?? 0
        )
    }

    /// The forecast of the household, from today, for the next `months`.
    static func run(
        for household: Household, months: Int, now: Date = .now, calendar: Calendar = .current
    ) -> ForecastResult {
        Forecast.run(input(for: household, now: now, calendar: calendar), from: now, months: months, calendar: calendar)
    }
}

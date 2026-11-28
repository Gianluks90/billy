//
//  ChartsSnapshot.swift
//  billy
//

import CoreData
import Foundation

/// What the Charts tab needs, as plain values read once from the household.
/// Only accounts in the household's base currency are counted, like the total on the Home.
struct ChartsSnapshot: Equatable {
    let currencyCode: String
    /// Sum of the initial balances of the accounts: the balance before any movement.
    let initialCents: Int64
    let movements: [ChartMovement]

    /// Spending or income to draw. Transfers alone are not worth a chart.
    var hasHistory: Bool {
        movements.contains { $0.kind != .transfer && $0.currencyCode == currencyCode }
    }

    init(household: Household) {
        let defaultCurrency = Money.defaultCurrencyCode
        let base = household.baseCurrencyCode
        currencyCode = base
        initialCents = household.sortedAccounts
            .filter { ($0.currencyCode ?? defaultCurrency) == base }
            .reduce(Int64(0)) { $0 + $1.initialBalanceCents }
        movements = ((household.movements as? Set<Movement>) ?? []).compactMap { movement in
            guard let date = movement.date, let account = movement.account else { return nil }
            return ChartMovement(
                date: date,
                kind: movement.kind,
                cents: movement.amountCents,
                currencyCode: account.currencyCode ?? defaultCurrency,
                category: movement.category
            )
        }
    }
}

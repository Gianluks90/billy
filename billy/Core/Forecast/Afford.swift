//
//  Afford.swift
//  billy
//
//  "Posso permettermelo?": the same forecast as always, with one more expense, and a verdict on how low the
//  balance goes. Pure logic on top of the forecast engine.
//
//  The verdict looks at the LOWEST point of the next 12 months, not at where the balance ends: a purchase that
//  is fine in December but leaves the account empty in March is not fine.
//    - no:    the lowest point is below the cushion (or below zero, with no cushion)
//    - tight: it stays above the cushion, but by less than a fifth of the price
//    - go:    it stays above the cushion with room to spare
//

import Foundation

nonisolated enum AffordVerdict: Equatable, Sendable {
    case go
    case tight
    case no
}

/// The lowest point of the balance from today up to a number of months ahead.
nonisolated struct AffordHorizon: Equatable, Sendable {
    let months: Int
    let lowest: ForecastDay
}

nonisolated struct AffordAnswer: Equatable, Sendable {
    let verdict: AffordVerdict
    let priceCents: Int64
    let cushionCents: Int64
    /// The lowest point at 3, 6 and 12 months WITH the purchase, in this order.
    let horizons: [AffordHorizon]
    /// The lowest point of the whole year with the purchase (what the verdict is about).
    let lowest: ForecastDay
    /// The lowest point of the year WITHOUT the purchase.
    let lowestWithoutPurchase: ForecastDay

    /// The coming months were already below the cushion before this purchase: the answer would be "no" anyway,
    /// and it is better to say so than to blame the purchase.
    var wasAlreadyShort: Bool { lowestWithoutPurchase.balanceCents < cushionCents }
}

nonisolated enum Afford {
    /// The months the answer shows, and the last one is the one the verdict looks at.
    static let horizonMonths = [3, 6, 12]

    /// A purchase leaves "room to spare" when the lowest point is above the cushion by at least this share of its price.
    static let comfortPercent: Int64 = 20

    /// - Parameters:
    ///   - input: the forecast of the household WITHOUT the purchase (`ForecastSnapshot.input`).
    ///   - date: when the purchase would happen. Before today counts as today; after the end of the year counts
    ///     at the end of the year (it can't be simulated further).
    /// - Returns: nil if the price is not a positive amount.
    static func evaluate(
        _ input: ForecastInput, priceCents: Int64, on date: Date, cushionCents: Int64,
        now: Date, calendar: Calendar = .current
    ) -> AffordAnswer? {
        guard priceCents > 0 else { return nil }

        let today = calendar.startOfDay(for: now)
        let yearEnd = calendar.date(byAdding: .month, value: horizonMonths.last ?? 12, to: today) ?? today
        let purchaseDay = min(max(calendar.startOfDay(for: date), today), yearEnd)

        let year = horizonMonths.last ?? 12
        let without = Forecast.run(input, from: today, months: year, calendar: calendar)
        let with = Forecast.run(input.adding(spendingCents: priceCents, on: purchaseDay), from: today, months: year, calendar: calendar)

        // A forecast always has at least today; the fallback only keeps the code free of force unwraps.
        let fallback = ForecastDay(date: today, balanceCents: input.startBalanceCents)
        let horizons = horizonMonths.map { months in
            let end = calendar.date(byAdding: .month, value: months, to: today) ?? today
            return AffordHorizon(months: months, lowest: with.lowest(through: end, calendar: calendar) ?? fallback)
        }
        let lowest = with.lowest(calendar: calendar) ?? fallback

        let cushion = max(0, cushionCents)
        let margin = priceCents * comfortPercent / 100
        let verdict: AffordVerdict = if lowest.balanceCents < cushion {
            .no
        } else if lowest.balanceCents < cushion + margin {
            .tight
        } else {
            .go
        }

        return AffordAnswer(
            verdict: verdict, priceCents: priceCents, cushionCents: cushion, horizons: horizons,
            lowest: lowest, lowestWithoutPurchase: without.lowest(calendar: calendar) ?? fallback
        )
    }
}

//
//  AffordTests.swift
//  billyTests
//

import Foundation
import Testing
@testable import billy

private let rome: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .gmt
    calendar.locale = Locale(identifier: "it_IT")
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
    rome.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
}

/// Sunday, November 15, 2026.
private let now = date(2026, 11, 15, hour: 10)

private func monthly(_ name: String, _ cents: Int64, income: Bool = false, due: Date, day: Int) -> ForecastRecurring {
    ForecastRecurring(
        name: name, cents: cents, isIncome: income, nextDue: due, endDate: nil,
        schedule: RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: day)
    )
}

private func ask(
    _ input: ForecastInput, price: Int64, on day: Date = now, cushion: Int64 = 0
) -> AffordAnswer? {
    Afford.evaluate(input, priceCents: price, on: day, cushionCents: cushion, now: now, calendar: rome)
}

struct AffordTests {

    @Test func aSmallPurchaseWithNothingElseHappeningIsGreen() throws {
        let answer = try #require(ask(ForecastInput(startBalanceCents: 100_000), price: 30_000))
        #expect(answer.verdict == .go)
        #expect(answer.lowest.balanceCents == 70_000)
        #expect(answer.horizons.map(\.months) == [3, 6, 12])
        #expect(answer.horizons.allSatisfy { $0.lowest.balanceCents == 70_000 })
        #expect(!answer.wasAlreadyShort)
    }

    @Test func leavingAlmostNothingIsTight() throws {
        // 5.000 left of 100.000: less than a fifth of the price (19.000) above zero.
        #expect(try #require(ask(ForecastInput(startBalanceCents: 100_000), price: 95_000)).verdict == .tight)
    }

    @Test func goingBelowZeroIsRed() throws {
        let answer = try #require(ask(ForecastInput(startBalanceCents: 100_000), price: 120_000))
        #expect(answer.verdict == .no)
        #expect(answer.lowest.balanceCents == -20_000)
    }

    @Test func theCushionMovesTheLine() throws {
        let input = ForecastInput(startBalanceCents: 100_000)
        // 40.000 are left after a 60.000 purchase.
        #expect(try #require(ask(input, price: 60_000, cushion: 50_000)).verdict == .no) // under the cushion
        #expect(try #require(ask(input, price: 60_000, cushion: 30_000)).verdict == .tight) // above it, but by 10.000 (< 12.000)
        #expect(try #require(ask(input, price: 60_000, cushion: 20_000)).verdict == .go) // room to spare
    }

    @Test func aNegativeCushionIsNoCushion() throws {
        let answer = try #require(ask(ForecastInput(startBalanceCents: 100_000), price: 30_000, cushion: -5_000))
        #expect(answer.cushionCents == 0)
    }

    @Test func theVerdictLooksAtTheLowestPointOfTheYearNotAtToday() throws {
        // Fine today, but the rent takes it down month after month.
        let rent = monthly("Affitto", 78_000, due: date(2026, 12, 20), day: 20)
        let answer = try #require(ask(ForecastInput(startBalanceCents: 100_000, recurring: [rent]), price: 10_000))

        #expect(answer.verdict == .no)
        // Up to three months: Dec 20 and Jan 20 (Feb 20 is after Feb 15).
        #expect(answer.horizons[0].lowest.balanceCents == 100_000 - 10_000 - 2 * 78_000)
        // Up to twelve months: Dec 20 ... Oct 20, eleven payments.
        #expect(answer.horizons[2].lowest.balanceCents == 100_000 - 10_000 - 11 * 78_000)
        #expect(answer.lowest == answer.horizons[2].lowest)
        // The horizons only go down as they get longer.
        #expect(answer.horizons[0].lowest.balanceCents >= answer.horizons[1].lowest.balanceCents)
        #expect(answer.horizons[1].lowest.balanceCents >= answer.horizons[2].lowest.balanceCents)
    }

    @Test func whenTheYearIsAlreadyShortTheAnswerSaysSo() throws {
        let rent = monthly("Affitto", 78_000, due: date(2026, 12, 20), day: 20)
        let short = try #require(ask(ForecastInput(startBalanceCents: 10_000, recurring: [rent]), price: 1_000))
        #expect(short.verdict == .no)
        #expect(short.wasAlreadyShort)
        #expect(short.lowestWithoutPurchase.balanceCents == short.lowest.balanceCents + 1_000) // without it, the price higher

        let fine = try #require(ask(ForecastInput(startBalanceCents: 500_000), price: 1_000))
        #expect(!fine.wasAlreadyShort)
    }

    @Test func whenYouBuyDecidesTheAnswer() throws {
        // 50.000 now, a salary of 1.500 on the 27th: a 1.000 purchase is a problem today and not after the salary.
        let salary = monthly("Stipendio", 150_000, income: true, due: date(2026, 11, 27), day: 27)
        let input = ForecastInput(startBalanceCents: 50_000, recurring: [salary])

        #expect(try #require(ask(input, price: 100_000, on: now)).verdict == .no)
        #expect(try #require(ask(input, price: 100_000, on: date(2026, 12, 1))).verdict == .go)
    }

    @Test func aDateInThePastCountsAsToday() throws {
        let input = ForecastInput(startBalanceCents: 100_000)
        let past = try #require(ask(input, price: 30_000, on: date(2026, 1, 1)))
        #expect(past == ask(input, price: 30_000, on: now))
    }

    @Test func aDateBeyondTheYearCountsAtTheEndOfTheYear() throws {
        let answer = try #require(ask(ForecastInput(startBalanceCents: 100_000), price: 10_000, on: date(2030, 1, 1)))
        #expect(answer.horizons[0].lowest.balanceCents == 100_000) // not yet bought at three months
        #expect(answer.horizons[2].lowest.balanceCents == 90_000) // bought on the last day it can be seen
    }

    @Test func aPriceThatIsNotPositiveHasNoAnswer() {
        #expect(ask(ForecastInput(startBalanceCents: 100_000), price: 0) == nil)
        #expect(ask(ForecastInput(startBalanceCents: 100_000), price: -500) == nil)
    }

    @Test func theUsualSpendingIsPartOfTheForecast() throws {
        // 100.000 now and 300 a month of habits: a 700 purchase doesn't fit in a year (300 x 12 = 3.600).
        let input = ForecastInput(startBalanceCents: 100_000, variableMonthlyCents: 30_000)
        let answer = try #require(ask(input, price: 70_000))
        #expect(answer.verdict == .no)
        #expect(answer.lowest.balanceCents == 100_000 - 70_000 - 360_000)
    }
}

struct CushionSettingsTests {

    @Test func theStoredCushionIsNeverNegative() {
        #expect(CushionSettings.cents(fromStored: 50_000) == 50_000)
        #expect(CushionSettings.cents(fromStored: 0) == 0)
        #expect(CushionSettings.cents(fromStored: -10) == 0)
    }

    @Test func theCushionIsReadFromTheDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "billy.test.cushion"))
        defaults.removePersistentDomain(forName: "billy.test.cushion")
        #expect(CushionSettings.cents(defaults) == 0)
        defaults.set(25_000, forKey: CushionSettings.key)
        #expect(CushionSettings.cents(defaults) == 25_000)
        defaults.removePersistentDomain(forName: "billy.test.cushion")
    }

}

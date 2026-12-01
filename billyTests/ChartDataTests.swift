//
//  ChartDataTests.swift
//  billyTests
//

import CoreData
import Foundation
import Testing
@testable import billy

/// A fixed calendar, so the results don't depend on where the tests run.
private let rome: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .gmt
    calendar.locale = Locale(identifier: "it_IT")
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
    rome.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
}

private func movement(
    _ kind: MovementKind, _ cents: Int64, _ date: Date, currency: String = "EUR", category: CategoryCode = .altro
) -> ChartMovement {
    ChartMovement(date: date, kind: kind, cents: cents, currencyCode: currency, category: category)
}

private let now = date(2026, 11, 28, hour: 15)

/// A year of simple life, easy to follow by hand (amounts in cents).
private let movements: [ChartMovement] = [
    movement(.expense, 10_000, date(2026, 7, 10)),
    movement(.expense, 20_000, date(2026, 8, 5)),
    movement(.income, 100_000, date(2026, 8, 25)),
    movement(.expense, 30_000, date(2026, 9, 12)),
    movement(.expense, 40_000, date(2026, 10, 3)),
    movement(.transfer, 500_000, date(2026, 10, 20)),
    movement(.expense, 5_000, date(2026, 11, 2)),
    movement(.expense, 7_000, date(2026, 11, 20)),
    movement(.expense, 9_000, date(2026, 12, 1)), // in the future: not part of today
    movement(.expense, 99_900, date(2026, 11, 15), currency: "USD") // another currency: never mixed in
]

struct MonthlyTotalsTests {

    @Test func eachMonthHasItsTotalAndTheLastOneIsTheCurrent() {
        let totals = ChartData.monthlyTotals(movements, kind: .expense, currencyCode: "EUR", months: 6, now: now, calendar: rome)

        #expect(totals.map(\.month) == [
            date(2026, 6, 1), date(2026, 7, 1), date(2026, 8, 1), date(2026, 9, 1), date(2026, 10, 1), date(2026, 11, 1)
        ])
        // The transfer is not spending, the December expense is not November, the dollars are not euros.
        #expect(totals.map(\.cents) == [0, 10_000, 20_000, 30_000, 40_000, 12_000])
        #expect(totals.map(\.isCurrent) == [false, false, false, false, false, true])
    }

    @Test func incomeIsTotalledOnItsOwn() {
        let totals = ChartData.monthlyTotals(movements, kind: .income, currencyCode: "EUR", months: 6, now: now, calendar: rome)
        #expect(totals.map(\.cents) == [0, 0, 100_000, 0, 0, 0])
    }

    @Test func theRangeIsTheNumberOfMonthsAsked() {
        #expect(ChartData.monthlyTotals(movements, kind: .expense, currencyCode: "EUR", months: 12, now: now, calendar: rome).count == 12)
        let one = ChartData.monthlyTotals(movements, kind: .expense, currencyCode: "EUR", months: 1, now: now, calendar: rome)
        #expect(one.count == 1)
        #expect(one.first?.isCurrent == true)
        #expect(ChartData.monthlyTotals(movements, kind: .expense, currencyCode: "EUR", months: 0, now: now, calendar: rome).count == 1)
    }

    @Test func monthsAcrossTheNewYearAreInOrder() {
        let totals = ChartData.monthlyTotals([], kind: .expense, currencyCode: "EUR", months: 4, now: date(2027, 2, 10), calendar: rome)
        #expect(totals.map(\.month) == [date(2026, 11, 1), date(2026, 12, 1), date(2027, 1, 1), date(2027, 2, 1)])
    }

    @Test func aMovementOnTheFirstSecondOfTheMonthBelongsToThatMonth() {
        let edge = [movement(.expense, 100, date(2026, 11, 1))]
        let totals = ChartData.monthlyTotals(edge, kind: .expense, currencyCode: "EUR", months: 2, now: now, calendar: rome)
        #expect(totals.map(\.cents) == [0, 100])
    }
}

struct AverageTests {
    private func totals(_ cents: [Int64], currentLast: Bool = true) -> [ChartData.MonthlyTotal] {
        cents.enumerated().map { index, value in
            ChartData.MonthlyTotal(
                month: date(2026, 1 + index, 1),
                cents: value,
                isCurrent: currentLast && index == cents.count - 1
            )
        }
    }

    @Test func theCurrentMonthIsLeftOut() {
        let all = ChartData.monthlyTotals(movements, kind: .expense, currencyCode: "EUR", months: 6, now: now, calendar: rome)
        // Jul..Oct: (10 + 20 + 30 + 40) / 4 = 25 euros. The 120 euros of November so far do not count.
        #expect(ChartData.averageOfCompletedMonths(all) == 25_000)
    }

    @Test func monthsBeforeTheFirstOneWithDataAreNotZerosInTheAverage() {
        #expect(ChartData.averageOfCompletedMonths(totals([0, 0, 600, 800, 999])) == 700)
    }

    @Test func aZeroInTheMiddleIsARealZero() {
        #expect(ChartData.averageOfCompletedMonths(totals([300, 0, 300, 999])) == 200)
    }

    @Test func thereIsNoAverageWithoutACompletedMonth() {
        #expect(ChartData.averageOfCompletedMonths(totals([0, 0, 500])) == nil)
        #expect(ChartData.averageOfCompletedMonths(totals([500])) == nil)
        #expect(ChartData.averageOfCompletedMonths([]) == nil)
    }

    @Test func theAverageIsRoundedToTheNearestCent() {
        #expect(ChartData.averageOfCompletedMonths(totals([100, 101, 999])) == 101) // 100.5 rounds up
        #expect(ChartData.averageOfCompletedMonths(totals([100, 100, 101, 999])) == 100) // 100.33 rounds down
    }
}

struct BalanceHistoryTests {

    @Test func theBalanceIsTrackedMonthByMonthFromTheFirstMovement() {
        let history = ChartData.balanceHistory(movements, initialCents: 500_000, currencyCode: "EUR", months: 6, now: now, calendar: rome)

        // June has no history behind it, so it is skipped. The transfer changes nothing.
        #expect(history.map(\.date) == [date(2026, 7, 31), date(2026, 8, 31), date(2026, 9, 30), date(2026, 10, 31), now])
        #expect(history.map(\.cents) == [490_000, 570_000, 540_000, 500_000, 488_000])
    }

    @Test func todayDoesNotCountTheFuture() {
        let history = ChartData.balanceHistory(movements, initialCents: 500_000, currencyCode: "EUR", months: 6, now: now, calendar: rome)
        // 500.000 - 10.000 - 20.000 + 100.000 - 30.000 - 40.000 - 5.000 - 7.000 = 488.000, without the 9.000 of December.
        #expect(history.last?.cents == 488_000)
    }

    @Test func noMovementsMeansNoHistory() {
        #expect(ChartData.balanceHistory([], initialCents: 500_000, currencyCode: "EUR", months: 6, now: now, calendar: rome).isEmpty)
        // Only transfers: nothing to draw either.
        let onlyTransfers = [movement(.transfer, 1_000, date(2026, 10, 1))]
        #expect(ChartData.balanceHistory(onlyTransfers, initialCents: 500_000, currencyCode: "EUR", months: 6, now: now, calendar: rome).isEmpty)
    }

    @Test func aRecentStartGivesAShortHistory() {
        let recent = [movement(.expense, 1_000, date(2026, 11, 3))]
        let history = ChartData.balanceHistory(recent, initialCents: 10_000, currencyCode: "EUR", months: 12, now: now, calendar: rome)
        #expect(history.map(\.cents) == [9_000])
    }

    @Test func theHistoryEndsAtTheCurrentBalance() {
        // The last point is what the Home shows as the total: initial balance plus everything up to today.
        let history = ChartData.balanceHistory(movements, initialCents: 500_000, currencyCode: "EUR", months: 12, now: now, calendar: rome)
        let signed = movements
            .filter { $0.currencyCode == "EUR" && $0.kind != .transfer && $0.date <= now }
            .reduce(Int64(500_000)) { $0 + $1.kind.sign * $1.cents }
        #expect(history.last?.cents == signed)
    }
}

struct TrendTests {
    private func point(_ month: Int, _ cents: Int64) -> ChartData.BalancePoint {
        ChartData.BalancePoint(date: date(2026, month, 28), cents: cents)
    }

    @Test func theAverageChangeLooksAtCompletedMonthsOnly() {
        let history = ChartData.balanceHistory(movements, initialCents: 500_000, currencyCode: "EUR", months: 6, now: now, calendar: rome)
        // Jul..Oct: +80.000, -30.000, -40.000 -> +10.000 / 3 = 3.333 cents a month.
        #expect(ChartData.averageMonthlyChange(history) == 3_333)
    }

    @Test func halvesRoundAwayFromZero() {
        // Changes of -10 and -11: -10.5 rounds to -11.
        #expect(ChartData.averageMonthlyChange([point(8, 1_000), point(9, 990), point(10, 979), point(11, 5)]) == -11)
        #expect(ChartData.averageMonthlyChange([point(8, 1_000), point(9, 1_010), point(10, 1_021), point(11, 5)]) == 11)
    }

    @Test func itNeedsAtLeastTwoCompletedMonths() {
        #expect(ChartData.averageMonthlyChange([]) == nil)
        #expect(ChartData.averageMonthlyChange([point(11, 100)]) == nil)
        #expect(ChartData.averageMonthlyChange([point(10, 100), point(11, 90)]) == nil) // one completed + today
        #expect(ChartData.averageMonthlyChange([point(9, 100), point(10, 90), point(11, 80)]) != nil)
    }

    @Test func theTrendStartsTodayAndContinuesMonthByMonth() {
        let history = ChartData.balanceHistory(movements, initialCents: 500_000, currencyCode: "EUR", months: 6, now: now, calendar: rome)
        let trend = ChartData.trend(from: history, monthsAhead: 3, calendar: rome)

        #expect(trend.first == history.last) // the dashed line starts where the real one ends
        #expect(trend.map(\.date) == [now, date(2026, 12, 31), date(2027, 1, 31), date(2027, 2, 28)])
        #expect(trend.map(\.cents) == [488_000, 491_333, 494_666, 497_999])
    }

    @Test func aFallingBalanceKeepsFalling() {
        let history = [point(7, 1_000_00), point(8, 900_00), point(9, 800_00), point(10, 700_00), point(11, 650_00)]
        let trend = ChartData.trend(from: history, monthsAhead: 2, calendar: rome)
        #expect(trend.map(\.cents) == [650_00, 550_00, 450_00])
    }

    @Test func thereIsNoTrendWithoutEnoughHistory() {
        #expect(ChartData.trend(from: [], calendar: rome).isEmpty)
        #expect(ChartData.trend(from: [point(10, 100), point(11, 90)], calendar: rome).isEmpty)
    }
}

struct MonthlyFlowTests {

    @Test func eachMonthHasItsIncomeAndItsSpending() {
        let flows = ChartData.monthlyFlows(movements, currencyCode: "EUR", months: 4, now: now, calendar: rome)

        #expect(flows.map(\.month) == [date(2026, 8, 1), date(2026, 9, 1), date(2026, 10, 1), date(2026, 11, 1)])
        #expect(flows.map(\.incomeCents) == [100_000, 0, 0, 0])
        #expect(flows.map(\.expenseCents) == [20_000, 30_000, 40_000, 12_000])
        #expect(flows.map(\.isCurrent) == [false, false, false, true])
    }

    @Test func theNetIsIncomeMinusSpending() {
        let flows = ChartData.monthlyFlows(movements, currencyCode: "EUR", months: 4, now: now, calendar: rome)
        // The transfer of October is not part of it.
        #expect(flows.map(\.netCents) == [80_000, -30_000, -40_000, -12_000])
    }
}

struct CategoryBreakdownTests {
    private func spend(_ cents: Int64, _ category: CategoryCode, _ day: Int = 10, month: Int = 11) -> ChartMovement {
        movement(.expense, cents, date(2026, month, day), category: category)
    }

    /// The fixture runs to the end of November, so "today" is after all of it (planned spending is covered by
    /// `PlannedMovementsTests`).
    private let endOfNovember = date(2026, 11, 30, hour: 23)

    private let november: [ChartMovement] = [
        movement(.expense, 78_000, date(2026, 11, 1), category: .casa),
        movement(.expense, 20_000, date(2026, 11, 8), category: .cibo),
        movement(.expense, 5_000, date(2026, 11, 20), category: .cibo),
        movement(.expense, 3_000, date(2026, 11, 3), category: .trasporti),
        movement(.expense, 2_000, date(2026, 11, 4), category: .svago),
        movement(.expense, 1_500, date(2026, 11, 5), category: .shopping),
        movement(.expense, 1_000, date(2026, 11, 6), category: .salute),
        movement(.expense, 500, date(2026, 11, 7), category: .altro),
        movement(.expense, 400, date(2026, 11, 30, hour: 23), category: .abbonamenti),
        // None of these belong in the ring:
        movement(.expense, 99_999, date(2026, 10, 31, hour: 23), category: .cibo), // another month
        movement(.expense, 99_999, date(2026, 12, 1), category: .cibo), // another month
        movement(.income, 190_000, date(2026, 11, 27), category: .entrate), // not spending
        movement(.transfer, 20_000, date(2026, 11, 5)), // not spending
        movement(.expense, 99_999, date(2026, 11, 9), currency: "USD", category: .casa) // another currency
    ]

    @Test func spendingIsGroupedByCategoryBiggestFirst() {
        let slices = ChartData.categoryBreakdown(november, month: date(2026, 11, 15), now: endOfNovember, currencyCode: "EUR", maxSlices: 10, calendar: rome)

        #expect(slices.map(\.category) == [.casa, .cibo, .trasporti, .svago, .shopping, .salute, .altro, .abbonamenti])
        #expect(slices.map(\.cents) == [78_000, 25_000, 3_000, 2_000, 1_500, 1_000, 500, 400])
    }

    @Test func theSmallestCategoriesAreFoldedIntoOther() {
        let slices = ChartData.categoryBreakdown(november, month: date(2026, 11, 15), now: endOfNovember, currencyCode: "EUR", maxSlices: 6, calendar: rome)

        // Salute (1.000) + Altro (500) + Abbonamenti (400) become one "Altro" of 1.900.
        #expect(slices.map(\.category) == [.casa, .cibo, .trasporti, .svago, .altro, .shopping])
        #expect(slices.map(\.cents) == [78_000, 25_000, 3_000, 2_000, 1_900, 1_500])
    }

    @Test func foldingNeverLosesMoneyNorMakesTwoOthers() {
        let spread = [
            spend(50_000, .altro), spend(40_000, .cibo), spend(30_000, .casa), spend(1_000, .svago), spend(500, .salute)
        ]
        let slices = ChartData.categoryBreakdown(spread, month: date(2026, 11, 1), now: endOfNovember, currencyCode: "EUR", maxSlices: 3, calendar: rome)

        #expect(slices.filter { $0.category == .altro }.count == 1)
        #expect(slices.reduce(Int64(0)) { $0 + $1.cents } == 121_500)
    }

    @Test func aMonthWithoutSpendingHasNoSlices() {
        #expect(ChartData.categoryBreakdown(november, month: date(2026, 9, 1), now: endOfNovember, currencyCode: "EUR", calendar: rome).isEmpty)
        #expect(ChartData.categoryBreakdown([], month: date(2026, 11, 1), now: endOfNovember, currencyCode: "EUR", calendar: rome).isEmpty)
    }

    @Test func percentsAreRoundedWholeNumbers() {
        #expect(ChartData.percent(1, of: 3) == 33)
        #expect(ChartData.percent(2, of: 3) == 67)
        #expect(ChartData.percent(5, of: 5) == 100)
        #expect(ChartData.percent(5, of: 0) == 0)
    }
}

/// The charts fed by the sample household: the pieces fit together with the rest of the app.
@MainActor
struct ChartsSnapshotTests {
    private func household() throws -> Household {
        try #require(try PersistenceController.preview.viewContext.currentHousehold())
    }

    @Test func theSnapshotReadsTheHousehold() throws {
        let snapshot = ChartsSnapshot(household: try household())
        #expect(snapshot.currencyCode == "EUR")
        #expect(snapshot.hasHistory)
        #expect(!snapshot.movements.isEmpty)
    }

    @Test func theBalanceHistoryEndsAtTheTotalShownOnTheHome() throws {
        let household = try household()
        let snapshot = ChartsSnapshot(household: household)
        let history = ChartData.balanceHistory(
            snapshot.movements, initialCents: snapshot.initialCents, currencyCode: snapshot.currencyCode, months: 12, now: .now
        )
        // Two different roads (the charts add up movements, the Home reads each account) to the same number.
        #expect(history.last?.cents == HomeSnapshot(household: household).total.cents)
    }

    @Test func theSampleHistoryFillsTheLastMonths() throws {
        let snapshot = ChartsSnapshot(household: try household())
        let totals = ChartData.monthlyTotals(snapshot.movements, kind: .expense, currencyCode: "EUR", months: 6, now: .now)

        #expect(totals.count == 6)
        #expect(totals.last?.isCurrent == true)
        // Five earlier months of sample life, each with spending in it.
        #expect(totals.dropLast().allSatisfy { $0.cents > 0 })
        let average = try #require(ChartData.averageOfCompletedMonths(totals))
        #expect(average > 0)
    }

    @Test func theSampleIncomeIsTheSalary() throws {
        // A FIXED day in the middle of the month, with a sample of its own. The sample has a salary "7 days ago"
        // besides the monthly ones of the 27th: in the first week of a month that one lands in the PREVIOUS month,
        // which then has two salaries. With the real date this test failed on the 1st of December.
        let now = Date(timeIntervalSince1970: 1_800_000_000) // January 15, 2027
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let sample = PreviewData.populate(context, now: now)
        try context.save()

        let snapshot = ChartsSnapshot(household: sample)
        let totals = ChartData.monthlyTotals(snapshot.movements, kind: .income, currencyCode: "EUR", months: 6, now: now)
        // The salary of the five earlier months is the same every time.
        let earlier = totals.dropLast().map(\.cents)
        #expect(earlier.dropFirst().allSatisfy { $0 == 190_000 })
    }

    @Test func theSampleHasATrend() throws {
        let snapshot = ChartsSnapshot(household: try household())
        let history = ChartData.balanceHistory(
            snapshot.movements, initialCents: snapshot.initialCents, currencyCode: "EUR", months: 12, now: .now
        )
        #expect(history.count >= 4)
        #expect(ChartData.averageMonthlyChange(history) != nil)
        #expect(!ChartData.trend(from: history).isEmpty)
    }

    @Test func theHomeShowsTheSameMonthAsTheCharts() throws {
        let household = try household()
        let snapshot = ChartsSnapshot(household: household)
        let flow = try #require(
            ChartData.monthlyFlows(snapshot.movements, currencyCode: "EUR", months: 1, now: .now).last
        )
        let home = HomeSnapshot(household: household)

        #expect(home.monthIncome.cents == flow.incomeCents)
        #expect(home.monthExpenses.cents == flow.expenseCents)
        #expect(home.monthNet.cents == flow.incomeCents - flow.expenseCents)
    }
}

/// A movement dated after today is only planned: it counts for nothing until its day comes, and all of today counts.
struct PlannedMovementsTests {

    @Test func onlyDaysAfterTodayAreFuture() {
        #expect(!ChartData.isFuture(date(2026, 11, 28, hour: 23), now: now, calendar: rome)) // later today
        #expect(!ChartData.isFuture(date(2026, 11, 28), now: now, calendar: rome)) // earlier today
        #expect(!ChartData.isFuture(date(2026, 11, 27, hour: 23), now: now, calendar: rome)) // yesterday
        #expect(ChartData.isFuture(date(2026, 11, 29), now: now, calendar: rome)) // tomorrow
    }

    @Test func aPlannedMovementDoesNotCountInTheMonthYet() {
        let withPlanned = movements + [
            movement(.expense, 8_000, date(2026, 11, 29)), // tomorrow: waits
            movement(.expense, 1_000, date(2026, 11, 28, hour: 23)) // later today: counts
        ]
        let totals = ChartData.monthlyTotals(withPlanned, kind: .expense, currencyCode: "EUR", months: 1, now: now, calendar: rome)
        // 5.000 + 7.000 already, plus today's 1.000.
        #expect(totals.last?.cents == 13_000)
    }

    @Test func theBalanceHistoryEndsAtTodayAndNotAfter() {
        let withPlanned = movements + [
            movement(.expense, 8_000, date(2026, 11, 29)),
            movement(.expense, 1_000, date(2026, 11, 28, hour: 23))
        ]
        let history = ChartData.balanceHistory(withPlanned, initialCents: 500_000, currencyCode: "EUR", months: 6, now: now, calendar: rome)
        // 488.000 as before, minus today's 1.000; tomorrow's 8.000 is not taken yet.
        #expect(history.last?.cents == 487_000)
    }

    @Test func thePlannedSpendingDoesNotShowInTheRingYet() {
        let november = [
            movement(.expense, 3_000, date(2026, 11, 10), category: .cibo),
            movement(.expense, 9_000, date(2026, 11, 29), category: .casa)
        ]
        let slices = ChartData.categoryBreakdown(november, month: date(2026, 11, 15), now: now, currencyCode: "EUR", calendar: rome)
        #expect(slices.map(\.category) == [.cibo])
        #expect(slices.map(\.cents) == [3_000])
    }

    @Test func whenItsDayComesItCounts() {
        let planned = [movement(.expense, 8_000, date(2026, 11, 29))]
        let tomorrow = date(2026, 11, 29, hour: 9)
        let totals = ChartData.monthlyTotals(planned, kind: .expense, currencyCode: "EUR", months: 1, now: tomorrow, calendar: rome)
        #expect(totals.last?.cents == 8_000)
    }
}

//
//  ForecastTests.swift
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

/// Sunday, November 15, 2026.
private let now = date(2026, 11, 15, hour: 10)

private func monthly(_ day: Int) -> RecurrenceSchedule {
    RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: day)
}

private func payment(
    _ name: String, _ cents: Int64, income: Bool = false, due: Date?, day: Int, end: Date? = nil,
    schedule: RecurrenceSchedule? = nil
) -> ForecastRecurring {
    ForecastRecurring(
        name: name, cents: cents, isIncome: income, nextDue: due, endDate: end, schedule: schedule ?? monthly(day)
    )
}

private func run(_ input: ForecastInput, months: Int = 1, from start: Date = now) -> ForecastResult {
    Forecast.run(input, from: start, months: months, calendar: rome)
}

// MARK: The engine

struct ForecastEngineTests {
    private let rent = payment("Affitto", 78_000, due: date(2026, 11, 20), day: 20)
    private let salary = payment("Stipendio", 150_000, income: true, due: date(2026, 11, 27), day: 27)

    @Test func nothingHappeningKeepsTheBalanceFlat() {
        let result = run(ForecastInput(startBalanceCents: 100_000))
        // Nov 15 to Dec 15: thirty days, so thirty-one points with today.
        #expect(result.days.count == 31)
        #expect(result.days.first?.date == date(2026, 11, 15))
        #expect(result.days.last?.date == date(2026, 12, 15))
        #expect(result.days.allSatisfy { $0.balanceCents == 100_000 })
    }

    @Test func aYearIsThreeHundredSixtyFiveDaysAndToday() {
        #expect(run(ForecastInput(startBalanceCents: 0), months: 12).days.count == 366)
    }

    @Test func anExpenseWeighsOnItsDueDate() {
        let result = run(ForecastInput(startBalanceCents: 100_000, recurring: [rent]))
        #expect(result.balance(on: date(2026, 11, 19), calendar: rome) == 100_000)
        #expect(result.balance(on: date(2026, 11, 20), calendar: rome) == 22_000)
        #expect(result.days.last?.balanceCents == 22_000) // next one is Dec 20: beyond the month

        let two = run(ForecastInput(startBalanceCents: 100_000, recurring: [rent]), months: 2)
        #expect(two.balance(on: date(2026, 12, 19), calendar: rome) == 22_000)
        #expect(two.balance(on: date(2026, 12, 20), calendar: rome) == -56_000)
    }

    @Test func anIncomeRaisesTheBalanceOnItsDueDate() {
        let result = run(ForecastInput(startBalanceCents: 100_000, recurring: [salary]))
        #expect(result.balance(on: date(2026, 11, 26), calendar: rome) == 100_000)
        #expect(result.balance(on: date(2026, 11, 27), calendar: rome) == 250_000)
    }

    @Test func aLateExpenseCountsTodayButALateIncomeWaitsUntilItIsWrittenDown() {
        // Both were due on the 10th and nobody has written them down.
        let lateRent = payment("Affitto", 78_000, due: date(2026, 11, 10), day: 10)
        let lateSalary = payment("Stipendio", 150_000, income: true, due: date(2026, 11, 10), day: 10)
        let result = run(ForecastInput(startBalanceCents: 100_000, recurring: [lateRent, lateSalary]))

        // The expense will be paid: it is already in today. The income has not arrived: it doesn't count.
        #expect(result.days.first?.balanceCents == 22_000)
        // The ones of next month (Dec 10) count as always.
        #expect(result.balance(on: date(2026, 12, 9), calendar: rome) == 22_000)
        #expect(result.balance(on: date(2026, 12, 10), calendar: rome) == Int64(22_000 - 78_000 + 150_000))
    }

    @Test func dueTodayIsLikeLate() {
        let todayRent = payment("Affitto", 78_000, due: date(2026, 11, 15), day: 15)
        let todaySalary = payment("Stipendio", 150_000, income: true, due: date(2026, 11, 15), day: 15)
        let result = run(ForecastInput(startBalanceCents: 100_000, recurring: [todayRent, todaySalary]))
        #expect(result.days.first?.balanceCents == 22_000)
        #expect(result.days.last?.balanceCents == Int64(22_000 - 78_000 + 150_000)) // Dec 15: the next ones, on the last day
    }

    @Test func aRuleLeftLateForYearsCountsAtMostThreePaymentsToday() {
        // Weekly, on Mondays, late since 2010: a forgotten rule, not thousands of unpaid payments.
        let forgotten = payment(
            "Vecchia", 1_000, due: date(2010, 1, 4), day: 1,
            schedule: RecurrenceSchedule(frequency: .weekly, interval: 1, dayOfMonth: 1)
        )
        let result = run(ForecastInput(startBalanceCents: 100_000, recurring: [forgotten]))

        #expect(result.days.first?.balanceCents == Int64(100_000 - 3 * 1_000))
        // And from then on it weighs every Monday: 16, 23, 30 Nov, 7 and 14 Dec.
        #expect(result.days.last?.balanceCents == Int64(100_000 - 3 * 1_000 - 5 * 1_000))
    }

    @Test func theEndDateStopsARecurrence() {
        let ending = payment("Rata", 20_000, due: date(2026, 11, 20), day: 20, end: date(2026, 11, 20))
        let result = run(ForecastInput(startBalanceCents: 100_000, recurring: [ending]), months: 3)
        #expect(result.days.last?.balanceCents == 80_000) // only the one of Nov 20
    }

    @Test func aRuleWithoutADueDateOrAmountDoesNothing() {
        let finished = payment("Finita", 5_000, due: nil, day: 1)
        let free = payment("Gratis", 0, due: date(2026, 11, 20), day: 20)
        #expect(run(ForecastInput(startBalanceCents: 100_000, recurring: [finished, free])).days.allSatisfy { $0.balanceCents == 100_000 })
    }

    @Test func theLastDayOfTheHorizonCountsAndTheNextDoesNot() {
        let onTheLastDay = payment("A", 1_000, due: date(2026, 12, 15), day: 15)
        let theDayAfter = payment("B", 1_000, due: date(2026, 12, 16), day: 16)
        #expect(run(ForecastInput(startBalanceCents: 100_000, recurring: [onTheLastDay])).days.last?.balanceCents == 99_000)
        #expect(run(ForecastInput(startBalanceCents: 100_000, recurring: [theDayAfter])).days.last?.balanceCents == 100_000)
    }

    // MARK: Planned movements

    @Test func plannedMovementsWeighOnTheirDay() {
        let input = ForecastInput(startBalanceCents: 100_000, planned: [
            ForecastPlanned(date: date(2026, 11, 25), cents: -4_500),
            ForecastPlanned(date: date(2026, 12, 1), cents: 2_000),
        ])
        let result = run(input)
        #expect(result.balance(on: date(2026, 11, 24), calendar: rome) == 100_000)
        #expect(result.balance(on: date(2026, 11, 25), calendar: rome) == 95_500)
        #expect(result.balance(on: date(2026, 12, 1), calendar: rome) == 97_500)
    }

    @Test func plannedMovementsOutsideTheForecastAreLeftOut() {
        let input = ForecastInput(startBalanceCents: 100_000, planned: [
            ForecastPlanned(date: date(2026, 11, 10), cents: -9_000), // already past: it is in the balance already
            ForecastPlanned(date: date(2027, 3, 1), cents: -9_000), // beyond the horizon
        ])
        #expect(run(input).days.allSatisfy { $0.balanceCents == 100_000 })
    }

    @Test func aPurchaseTodayIsCountedFromTheFirstDay() {
        let base = ForecastInput(startBalanceCents: 100_000, recurring: [rent])
        let withPurchase = base.adding(spendingCents: 50_000, on: now)

        let before = run(base), after = run(withPurchase)
        #expect(after.days.first?.balanceCents == 50_000)
        // The same line, 50.000 lower, every single day.
        #expect(zip(before.days, after.days).allSatisfy { $0.balanceCents - $1.balanceCents == 50_000 })
    }

    @Test func aPurchaseIsAlwaysMoneyGoingOutWhateverTheSign() {
        let negative = ForecastInput(startBalanceCents: 100_000).adding(spendingCents: -30_000, on: now)
        #expect(run(negative).days.first?.balanceCents == 70_000)
    }

    // MARK: Variable spending

    @Test func variableSpendingIsSpreadOverTheDaysAndNeverTouchesToday() {
        let result = run(ForecastInput(startBalanceCents: 100_000, variableMonthlyCents: 30_000))
        #expect(result.days.first?.balanceCents == 100_000)

        let daily = zip(result.days, result.days.dropFirst()).map { $0.balanceCents - $1.balanceCents }
        #expect(daily.allSatisfy { (986...987).contains($0) }) // 30.000 x 12 / 365 = 986,3 a day, whole cents
        // Thirty days: 30 x 360.000 / 365, rounded down.
        #expect(result.days.last?.balanceCents == Int64(100_000 - 29_589))
    }

    @Test func aYearOfVariableSpendingAddsUpToExactlyTwelveMonths() {
        let result = run(ForecastInput(startBalanceCents: 1_000_000, variableMonthlyCents: 30_000), months: 12)
        #expect(result.days.count == 366)
        #expect(result.days.last?.balanceCents == Int64(1_000_000 - 12 * 30_000)) // nothing lost to rounding
    }

    @Test func aNegativeAverageIsIgnored() {
        #expect(run(ForecastInput(startBalanceCents: 100_000, variableMonthlyCents: -5_000)).days.last?.balanceCents == 100_000)
    }

    // MARK: Reading the result

    @Test func theLowestPointIsFoundAndTheEarliestDayWinsATie() {
        let result = run(ForecastInput(startBalanceCents: 100_000, recurring: [rent, salary]))

        #expect(result.lowest()?.balanceCents == 22_000)
        #expect(result.lowest()?.date == date(2026, 11, 20))
        // Up to the 19th nothing moved: all days are equal and the first one is the answer.
        #expect(result.lowest(through: date(2026, 11, 19), calendar: rome)?.date == date(2026, 11, 15))
        #expect(result.lowest(through: date(2026, 11, 20), calendar: rome)?.balanceCents == 22_000)
    }

    @Test func aDayOutsideTheForecastHasNoBalance() {
        let result = run(ForecastInput(startBalanceCents: 100_000))
        #expect(result.balance(on: date(2026, 11, 14), calendar: rome) == nil)
        #expect(result.balance(on: date(2026, 12, 16), calendar: rome) == nil)
    }

    @Test func aBalanceCanGoBelowZeroAndTheForecastSaysSo() {
        let result = run(ForecastInput(startBalanceCents: 10_000, recurring: [rent]))
        #expect(result.lowest()?.balanceCents == -68_000)
    }

    // MARK: The line itself

    @Test func monthsBelowOneCountAsOne() {
        let input = ForecastInput(startBalanceCents: 100_000, recurring: [rent, salary], variableMonthlyCents: 20_000)
        #expect(run(input, months: 0) == run(input, months: 1))
        #expect(run(input, months: -4) == run(input, months: 1))
    }

    @Test func theSameInputAlwaysGivesTheSameLineWhateverTheOrder() {
        let input = ForecastInput(startBalanceCents: 100_000, recurring: [rent, salary], variableMonthlyCents: 20_000)
        let shuffled = ForecastInput(startBalanceCents: 100_000, recurring: [salary, rent], variableMonthlyCents: 20_000)
        #expect(run(input, months: 6) == run(input, months: 6))
        #expect(run(input, months: 6) == run(shuffled, months: 6))
    }

    @Test func everythingTogether() {
        // 100.000 now; rent -780 on the 20th; salary +1.500 on the 27th; a planned -45 on the 25th; variable 300/month.
        let input = ForecastInput(
            startBalanceCents: 100_000, recurring: [rent, salary],
            planned: [ForecastPlanned(date: date(2026, 11, 25), cents: -4_500)], variableMonthlyCents: 30_000
        )
        let result = run(input)
        let spent = { (days: Int) in Int64(days) * 30_000 * 12 / 365 } // variable total up to day `days`
        // Nov 27 is day 12 of the forecast.
        #expect(result.balance(on: date(2026, 11, 27), calendar: rome) == 100_000 - 78_000 - 4_500 + 150_000 - spent(12))
        #expect(result.days.last?.balanceCents == 100_000 - 78_000 - 4_500 + 150_000 - spent(30))
    }
}

// MARK: The two guesses

struct ForecastEstimatesTests {

    @Test func anIncomeCountsForTheLowestOfTheLastThreePays() {
        // Most recent first.
        #expect(ForecastEstimates.expectedIncome(usualCents: 200_000, registeredCents: [165_000, 150_000, 180_000]) == 150_000)
    }

    @Test func onlyTheLastThreeAreLookedAt() {
        // The fourth, oldest one (a bad month long ago) is not what the pay is today.
        #expect(ForecastEstimates.expectedIncome(usualCents: 200_000, registeredCents: [165_000, 150_000, 180_000, 90_000]) == 150_000)
    }

    @Test func withFewerThanThreeTheLowestOfThose() {
        #expect(ForecastEstimates.expectedIncome(usualCents: 200_000, registeredCents: [170_000]) == 170_000)
        #expect(ForecastEstimates.expectedIncome(usualCents: 200_000, registeredCents: [170_000, 160_000]) == 160_000)
    }

    @Test func untilSomethingIsWrittenDownTheUsualAmountCounts() {
        #expect(ForecastEstimates.expectedIncome(usualCents: 200_000, registeredCents: []) == 200_000)
        #expect(ForecastEstimates.expectedIncome(usualCents: 200_000, registeredCents: [0, 0]) == 200_000)
    }

    @Test func aRegisteredPayLowerOrHigherThanUsualWinsOverIt() {
        // The usual figure was a guess typed at the start: what really arrived is better, even if it is more.
        #expect(ForecastEstimates.expectedIncome(usualCents: 100_000, registeredCents: [150_000]) == 150_000)
    }

    // MARK: Variable spending

    private let thisNow = date(2026, 11, 20, hour: 10)

    private func spend(_ cents: Int64, _ day: Date, recurring: Bool = false) -> SpendingSample {
        SpendingSample(date: day, cents: cents, isRecurringPayment: recurring)
    }

    @Test func itIsTheAverageOfTheLastThreeCompletedMonths() {
        let samples = [
            spend(30_000, date(2026, 8, 10)), spend(60_000, date(2026, 9, 5)), spend(90_000, date(2026, 10, 20)),
            spend(500_000, date(2026, 7, 10)), // before the three months: out
            spend(999_999, date(2026, 11, 3)), // the month in progress: out (it is partial)
        ]
        #expect(ForecastEstimates.variableMonthlyCents(samples, historyStart: date(2026, 6, 1), now: thisNow, calendar: rome) == 60_000)
    }

    @Test func recurringPaymentsDoNotCountBecauseTheForecastHasThemOneByOne() {
        let samples = [
            spend(30_000, date(2026, 10, 20)), spend(78_000, date(2026, 10, 1), recurring: true),
            spend(78_000, date(2026, 9, 1), recurring: true), spend(78_000, date(2026, 8, 1), recurring: true),
        ]
        // Only the 300 euro of October, over three months.
        #expect(ForecastEstimates.variableMonthlyCents(samples, historyStart: date(2026, 8, 1), now: thisNow, calendar: rome) == 10_000)
    }

    @Test func monthsBeforeTheFirstMovementAreNotZeros() {
        let samples = [spend(30_000, date(2026, 8, 10)), spend(60_000, date(2026, 9, 15)), spend(90_000, date(2026, 10, 20))]
        // Started on September 10: August doesn't exist for this person, so it is September and October only.
        #expect(ForecastEstimates.variableMonthlyCents(samples, historyStart: date(2026, 9, 10), now: thisNow, calendar: rome) == 75_000)
    }

    @Test func aMonthWithNothingSpentInTheMiddleIsARealZero() {
        let samples = [spend(30_000, date(2026, 8, 10)), spend(60_000, date(2026, 10, 20))]
        #expect(ForecastEstimates.variableMonthlyCents(samples, historyStart: date(2026, 8, 1), now: thisNow, calendar: rome) == 30_000)
    }

    @Test func itIsRoundedToTheNearestCent() {
        let samples = [spend(100_001, date(2026, 8, 10))]
        // 100.001 over three months = 33.333,67
        #expect(ForecastEstimates.variableMonthlyCents(samples, historyStart: date(2026, 8, 1), now: thisNow, calendar: rome) == 33_334)
    }

    @Test func tooEarlyToSayIsNilButSpendingNothingIsZero() {
        // No history, or the first movement is this month: no completed month to look at.
        #expect(ForecastEstimates.variableMonthlyCents([], historyStart: nil, now: thisNow, calendar: rome) == nil)
        #expect(ForecastEstimates.variableMonthlyCents([], historyStart: date(2026, 11, 2), now: thisNow, calendar: rome) == nil)
        // Months to look at and nothing spent in them: that is an answer (zero).
        #expect(ForecastEstimates.variableMonthlyCents([], historyStart: date(2026, 8, 1), now: thisNow, calendar: rome) == 0)
    }
}

// MARK: From Core Data

/// The household, as plain values. In a store of its own (the shared sample store is rolled back by tests running
/// at the same time).
@MainActor
struct ForecastSnapshotTests {
    private let italian = Locale(identifier: "it_IT")

    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private struct Setup {
        let context: NSManagedObjectContext
        let household: Household
        let main: Account
        let savings: Account
    }

    /// A household with a main account at € 1.000 and a savings account at € 5.000.
    private func setUp() throws -> Setup {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let main = Account(context: context)
        main.name = "Conto"
        main.initialBalanceCents = 100_000
        main.household = household
        let savings = Account(context: context)
        savings.name = "Risparmi"
        savings.kind = .savings
        savings.isSavings = true
        savings.initialBalanceCents = 500_000
        savings.household = household
        try context.save()
        return Setup(context: context, household: household, main: main, savings: savings)
    }

    private func expense(_ cents: Int64, on day: Date, from account: Account, in setup: Setup, rule: RecurringRule? = nil) {
        let movement = Movement(context: setup.context)
        movement.kind = .expense
        movement.amountCents = cents
        movement.date = day
        movement.account = account
        movement.recurringRule = rule
        movement.household = setup.household
    }

    @Test func itStartsFromTheLiquidBalanceOnly() throws {
        let setup = try setUp()
        let other = Account(context: setup.context)
        other.name = "Zeta"
        other.currencyCode = "USD"
        other.initialBalanceCents = 9_999
        other.household = setup.household

        let input = ForecastSnapshot.input(for: setup.household, now: now, calendar: rome)
        // Savings and another currency are out: only the main account.
        #expect(input.startBalanceCents == 100_000)
    }

    @Test func aMovementOfTodayIsAlreadyInTheBalanceAndNotPlannedAgain() throws {
        let setup = try setUp()
        expense(2_500, on: date(2026, 11, 15, hour: 20), from: setup.main, in: setup) // later today: it counts today

        let input = ForecastSnapshot.input(for: setup.household, now: now, calendar: rome)
        #expect(input.startBalanceCents == 97_500)
        #expect(input.planned.isEmpty)
    }

    @Test func anIncomeCountsForTheLowestOfItsLastThreeRegisteredPays() throws {
        let setup = try setUp()
        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "2.000", payDay: 10, alreadyArrivedThisMonth: false,
            account: setup.main, in: setup.household, context: setup.context, locale: italian,
            now: date(2026, 11, 15, hour: 10), calendar: rome
        )
        // Before anything is written down, the usual amount counts.
        let before = ForecastSnapshot.input(for: setup.household, now: now, calendar: rome)
        #expect(before.recurring.first?.cents == 200_000)

        // Four pays (Nov 10, Dec 10, Jan 10, Feb 10): the oldest, a bad month, is out of memory.
        for cents in [100_000, 180_000, 150_000, 165_000] as [Int64] {
            try RecurrenceBooking.book(rule, in: setup.context, amountCents: cents, calendar: rome)
        }
        let after = ForecastSnapshot.input(for: setup.household, now: date(2027, 3, 1, hour: 10), calendar: rome)
        #expect(after.recurring.first?.cents == 150_000)
        #expect(after.recurring.first?.isIncome == true)
    }

    @Test func recurringExpensesKeepTheirOwnAmountAndSavingsRulesAreOut() throws {
        let setup = try setUp()
        var rent = MovementDraft(household: setup.household, now: now, calendar: rome)
        rent.note = "Affitto"
        rent.amountText = "780"
        rent.category = .casa
        rent.account = setup.main
        rent.repeatFrequency = .monthly
        rent.date = date(2026, 12, 1)
        try rent.commit(.newItem, in: setup.household, context: setup.context, locale: italian, now: now, calendar: rome)

        var fromSavings = rent
        fromSavings.note = "Dal risparmio"
        fromSavings.account = setup.savings
        try fromSavings.commit(.newItem, in: setup.household, context: setup.context, locale: italian, now: now, calendar: rome)

        let input = ForecastSnapshot.input(for: setup.household, now: now, calendar: rome)
        #expect(input.recurring.map(\.name) == ["Affitto"])
        #expect(input.recurring.first?.cents == 78_000)
        #expect(input.recurring.first?.isIncome == false)
    }

    @Test func plannedMovementsAndTransfersOutOfLiquidMoneyCountAndTheRestDoesNot() throws {
        let setup = try setUp()
        expense(4_500, on: date(2026, 12, 5), from: setup.main, in: setup) // a planned expense

        func transfer(_ cents: Int64, from: Account, to: Account, on day: Date) {
            let movement = Movement(context: setup.context)
            movement.kind = .transfer
            movement.amountCents = cents
            movement.date = day
            movement.account = from
            movement.destinationAccount = to
            movement.household = setup.household
        }
        transfer(20_000, from: setup.main, to: setup.savings, on: date(2026, 12, 6)) // liquid money leaves
        transfer(7_000, from: setup.savings, to: setup.main, on: date(2026, 12, 7)) // liquid money arrives
        expense(9_999, on: date(2026, 12, 8), from: setup.savings, in: setup) // out of a savings account: not liquid

        let input = ForecastSnapshot.input(for: setup.household, now: now, calendar: rome)
        #expect(input.planned == [
            ForecastPlanned(date: date(2026, 12, 5), cents: -4_500),
            ForecastPlanned(date: date(2026, 12, 6), cents: -20_000),
            ForecastPlanned(date: date(2026, 12, 7), cents: 7_000),
        ])
        #expect(input.startBalanceCents == 100_000) // none of them is in the balance yet
    }

    @Test func variableSpendingLeavesOutTheRecurringPaymentsThatWereWrittenDown() throws {
        let setup = try setUp()
        let rule = RecurringRule(context: setup.context)
        rule.name = "Affitto"
        rule.account = setup.main
        rule.household = setup.household
        for month in [8, 9, 10] { expense(78_000, on: date(2026, month, 1), from: setup.main, in: setup, rule: rule) }
        expense(10_000, on: date(2026, 8, 12), from: setup.main, in: setup)
        expense(20_000, on: date(2026, 10, 12), from: setup.main, in: setup)
        expense(7_777, on: date(2026, 11, 3), from: setup.main, in: setup) // this month: partial, out
        try setup.context.save()

        let input = ForecastSnapshot.input(for: setup.household, now: now, calendar: rome)
        // August 100, September 0, October 200: 100 a month, and the rent is not in it.
        #expect(input.variableMonthlyCents == 10_000)
    }

    @Test func aNewHouseholdHasNoGuessAboutSpendingYet() throws {
        let setup = try setUp()
        let input = ForecastSnapshot.input(for: setup.household, now: now, calendar: rome)
        #expect(input.variableMonthlyCents == 0)
        #expect(input.recurring.isEmpty && input.planned.isEmpty)
    }

    @Test func theSampleHouseholdProducesAWholeYear() throws {
        let context = try makeContext()
        let household = PreviewData.populate(context, now: now)
        try context.save()

        let result = ForecastSnapshot.run(for: household, months: 12, now: now, calendar: rome)
        #expect(result.days.count == 366)
        #expect(result.days.first?.date == date(2026, 11, 15))
        #expect(zip(result.days, result.days.dropFirst()).allSatisfy { $0.date < $1.date })

        let input = ForecastSnapshot.input(for: household, now: now, calendar: rome)
        #expect(input.recurring.contains { $0.name == "Affitto" && !$0.isIncome })
        #expect(input.recurring.contains { $0.name == "Stipendio" && $0.isIncome })
        #expect(input.variableMonthlyCents > 0) // the sample has months of history
    }
}

// MARK: The Home sentence

struct MonthBudgetTests {
    private func budget(_ input: ForecastInput, on day: Date = now, cushion: Int64 = 0) -> MonthBudget {
        MonthBudget.make(from: input, now: day, cushionCents: cushion, calendar: rome)
    }

    @Test func withNothingPlannedTheBalanceIsSpreadOverTheDaysLeftTodayIncluded() {
        // Nov 15 to Nov 30 is sixteen days.
        let result = budget(ForecastInput(startBalanceCents: 100_000))
        #expect(result.spendTodayCents == 6_250)
        #expect(result.leftThisMonthCents == 100_000)
    }

    @Test func theBudgetStartsFromTheLowestPointNotFromTheEnd() {
        // Rent on the 20th, salary on the 27th: the money of the 27th cannot be spent on the 16th.
        let input = ForecastInput(
            startBalanceCents: 100_000,
            recurring: [
                payment("Affitto", 78_000, due: date(2026, 11, 20), day: 20),
                payment("Stipendio", 150_000, income: true, due: date(2026, 11, 27), day: 27),
            ]
        )
        let result = budget(input)
        #expect(result.spendTodayCents == 22_000 / 16)
        #expect(result.leftThisMonthCents == 100_000 - 78_000 + 150_000)
    }

    @Test func whatIsSpentOnAverageIsNotCountedTwice() {
        let plain = ForecastInput(startBalanceCents: 100_000)
        let withAverage = ForecastInput(startBalanceCents: 100_000, variableMonthlyCents: 50_000)
        #expect(budget(plain) == budget(withAverage))
    }

    @Test func aLateRentIsAlreadyTakenOutButALateSalaryIsNot() {
        let input = ForecastInput(
            startBalanceCents: 100_000,
            recurring: [
                payment("Affitto", 78_000, due: date(2026, 11, 10), day: 10),
                payment("Stipendio", 150_000, income: true, due: date(2026, 11, 10), day: 10),
            ]
        )
        #expect(budget(input).leftThisMonthCents == 22_000)
    }

    @Test func theCushionIsKeptAside() {
        let result = budget(ForecastInput(startBalanceCents: 100_000), cushion: 20_000)
        #expect(result.spendTodayCents == 5_000)
        #expect(result.leftThisMonthCents == 80_000)
    }

    @Test func aMonthThatDoesNotAddUpSpendsNothingAndSaysHowMuchIsMissing() {
        let input = ForecastInput(
            startBalanceCents: 10_000, recurring: [payment("Affitto", 78_000, due: date(2026, 11, 20), day: 20)]
        )
        let result = budget(input)
        #expect(result.spendTodayCents == 0)
        #expect(result.leftThisMonthCents == -68_000)
        #expect(result.isShort)
    }

    @Test func onTheLastDayOfTheMonthThereIsOneDayLeft() {
        #expect(budget(ForecastInput(startBalanceCents: 9_000), on: date(2026, 11, 30, hour: 20)).spendTodayCents == 9_000)
        #expect(budget(ForecastInput(startBalanceCents: 9_000), on: date(2026, 12, 31, hour: 8)).spendTodayCents == 9_000)
    }

    @Test func theNextMonthsPaymentsDoNotWeighOnThisOne() {
        let input = ForecastInput(
            startBalanceCents: 100_000, recurring: [payment("Affitto", 78_000, due: date(2026, 12, 1), day: 1)]
        )
        #expect(budget(input).leftThisMonthCents == 100_000)
    }
}

@MainActor
struct HomeSentenceTests {
    private func makeHousehold() throws -> (NSManagedObjectContext, Household, Account) {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let account = Account(context: context)
        account.name = "Conto"
        account.initialBalanceCents = 100_000
        account.household = household
        return (context, household, account)
    }

    private func plan(_ cents: Int64, on day: Date, in context: NSManagedObjectContext, _ household: Household, _ account: Account) {
        let movement = Movement(context: context)
        movement.kind = .expense
        movement.amountCents = cents
        movement.date = day
        movement.note = "Dentista"
        movement.account = account
        movement.household = household
    }

    @Test func theSentenceHasRealFigures() throws {
        let (_, household, _) = try makeHousehold()
        let snapshot = HomeSnapshot(household: household, now: now, calendar: rome)
        #expect(snapshot.spendToday == Money(cents: 6_250))
        #expect(snapshot.leftInPeriod == Money(cents: 100_000))
    }

    @Test func aPlannedExpenseShowsUpInComingUpAndLowersTheBudget() throws {
        let (context, household, account) = try makeHousehold()
        plan(40_000, on: date(2026, 11, 20), in: context, household, account)

        let snapshot = HomeSnapshot(household: household, now: now, calendar: rome)
        let next = try #require(snapshot.nextDue)
        #expect(next.source == .planned)
        #expect(next.name == "Dentista")
        #expect(next.amount == Money(cents: 40_000))
        #expect(next.daysUntil == 5)
        #expect(snapshot.leftInPeriod == Money(cents: 60_000))
    }

    @Test func theNearestOneWinsBetweenARuleAndAPlannedMovement() throws {
        let (context, household, account) = try makeHousehold()
        let rule = RecurringRule(context: context)
        rule.name = "Affitto"
        rule.amountCents = 78_000
        rule.nextDueDate = date(2026, 11, 18)
        rule.account = account
        rule.household = household
        plan(40_000, on: date(2026, 11, 20), in: context, household, account)
        #expect(HomeSnapshot(household: household, now: now, calendar: rome).nextDue?.source == .recurrence)

        rule.nextDueDate = date(2026, 11, 25)
        let next = HomeSnapshot(household: household, now: now, calendar: rome).nextDue
        #expect(next?.source == .planned)
        #expect(next?.name == "Dentista")
    }

    @Test func aPlannedIncomeOrAPastMovementIsNotComingUp() throws {
        let (context, household, account) = try makeHousehold()
        plan(40_000, on: date(2026, 11, 10), in: context, household, account) // already happened
        let income = Movement(context: context)
        income.kind = .income
        income.amountCents = 5_000
        income.date = date(2026, 11, 20)
        income.account = account
        income.household = household
        #expect(HomeSnapshot(household: household, now: now, calendar: rome).nextDue == nil)
    }
}

// MARK: The pay cycle

struct PayCycleTests {
    /// Pay on the 10th: the pay of Nov 10 is written down, the next one is Dec 10. Today is Sunday, Nov 29.
    private let today = date(2026, 11, 29, hour: 10)

    private func input(
        usual: Int64 = 171_800,
        next: Date? = date(2026, 12, 10),
        pays: [PayRecord] = [PayRecord(date: date(2026, 11, 10), cents: 172_500)],
        spending: [SpendingSample] = [],
        upcoming: ForecastInput = ForecastInput(startBalanceCents: 999_999)
    ) -> PayCycleInput {
        PayCycleInput(
            usualPayCents: usual, nextPayDate: next, schedule: monthly(10), registeredPays: pays,
            spending: spending, upcoming: upcoming
        )
    }

    private func spend(_ cents: Int64, _ day: Date) -> SpendingSample {
        SpendingSample(date: day, cents: cents, isRecurringPayment: false)
    }

    private func cycle(_ input: PayCycleInput, cushion: Int64 = 0, on day: Date? = nil) -> PayCycle? {
        PayCycle.make(input, now: day ?? today, cushionCents: cushion, calendar: rome)
    }

    @Test func whatIsLeftOfThePayIsPayMinusSpentMinusStillDue() throws {
        let rent = payment("Affitto", 78_000, due: date(2026, 12, 1), day: 1)
        let result = try #require(cycle(input(
            spending: [spend(20_000, date(2026, 11, 11)), spend(30_000, date(2026, 11, 20))],
            upcoming: ForecastInput(startBalanceCents: 999_999, recurring: [rent])
        )))
        #expect(result.start == date(2026, 11, 10))
        #expect(result.end == date(2026, 12, 10))
        #expect(result.payCents == 172_500)
        #expect(result.spentCents == 50_000)
        #expect(result.stillDueCents == 78_000)
        #expect(result.leftCents == 44_500)
        // Nov 29 to Dec 10: eleven days, today included (the 29th, the 30th, and December 1 to 9).
        #expect(result.daysLeft == 11)
        #expect(result.spendTodayCents == 44_500 / 11)
    }

    @Test func theBalanceOfTheAccountsPlaysNoPart() throws {
        let rich = try #require(cycle(input(upcoming: ForecastInput(startBalanceCents: 600_000))))
        let poor = try #require(cycle(input(upcoming: ForecastInput(startBalanceCents: 1_000))))
        #expect(rich == poor)
        #expect(rich.leftCents == 172_500)
    }

    @Test func onlyWhatWasSpentSinceThePayDayCounts() throws {
        let result = try #require(cycle(input(spending: [
            spend(10_000, date(2026, 11, 9)), // before the pay: the previous cycle
            spend(5_000, date(2026, 11, 10)), // on the pay day itself: this one
            spend(7_000, date(2026, 11, 29, hour: 20)), // later today: it counts
            spend(9_000, date(2026, 11, 30)), // tomorrow: not happened yet
        ])))
        #expect(result.spentCents == 12_000)
    }

    @Test func withoutAWrittenPayThePreviousPayDayAndTheUsualAmountAreAssumed() throws {
        let result = try #require(cycle(input(pays: [])))
        #expect(result.start == date(2026, 11, 10))
        #expect(result.payCents == 171_800)
    }

    @Test func aPayFromAnOlderCycleIsNotThisCyclesPay() throws {
        let old = [PayRecord(date: date(2026, 10, 10), cents: 160_000)]
        let result = try #require(cycle(input(pays: old)))
        #expect(result.payCents == 171_800)
        #expect(result.start == date(2026, 11, 10))
    }

    @Test func aPayThatCameEarlyOpensTheCycleOnItsOwnDay() throws {
        let early = [PayRecord(date: date(2026, 11, 8), cents: 172_500)]
        #expect(try #require(cycle(input(pays: early))).start == date(2026, 11, 8))
    }

    @Test func theLatestPayOfTheCycleWins() throws {
        let pays = [PayRecord(date: date(2026, 11, 10), cents: 172_500), PayRecord(date: date(2026, 11, 12), cents: 5_000)]
        #expect(try #require(cycle(input(pays: pays))).payCents == 5_000)
    }

    @Test func thereIsNoCycleWhenThePayIsDueOrLateOrOver() {
        #expect(cycle(input(next: date(2026, 11, 29))) == nil) // due today: asked on the Home
        #expect(cycle(input(next: date(2026, 11, 10))) == nil) // late
        #expect(cycle(input(next: nil)) == nil) // a finished rule
    }

    @Test func plannedExpensesBeforeThePayDayCountAndTheRestDoesNot() throws {
        let upcoming = ForecastInput(startBalanceCents: 0, planned: [
            ForecastPlanned(date: date(2026, 12, 3), cents: -40_000), // inside
            ForecastPlanned(date: date(2026, 12, 10), cents: -9_999), // on the pay day: the next cycle
            ForecastPlanned(date: date(2026, 12, 4), cents: 7_000), // a planned income: not counted
        ])
        #expect(try #require(cycle(input(upcoming: upcoming))).stillDueCents == 40_000)
    }

    @Test func aLateExpenseIsStillDueAndOtherIncomesAreIgnored() throws {
        let upcoming = ForecastInput(startBalanceCents: 0, recurring: [
            payment("Affitto", 78_000, due: date(2026, 11, 25), day: 25), // late and not written down
            payment("Regalo", 50_000, income: true, due: date(2026, 12, 2), day: 2),
        ])
        let result = try #require(cycle(input(upcoming: upcoming)))
        // The rent is late (counts), the next one (Dec 25) is in the next cycle; the extra income adds nothing.
        #expect(result.stillDueCents == 78_000)
        #expect(result.leftCents == 172_500 - 78_000)
    }

    @Test func theCushionIsKeptAside() throws {
        let result = try #require(cycle(input(), cushion: 11_000))
        #expect(result.leftCents == 161_500)
        #expect(result.spendTodayCents == 161_500 / 11)
    }

    @Test func aPayThatDoesNotLastSpendsNothingAndIsShort() throws {
        let result = try #require(cycle(input(spending: [spend(200_000, date(2026, 11, 20))])))
        #expect(result.leftCents == -27_500)
        #expect(result.spendTodayCents == 0)
        #expect(result.isShort)
    }

    @Test func theDayBeforePayDayThereIsOneDayLeft() throws {
        let result = try #require(cycle(input(), on: date(2026, 12, 9, hour: 22)))
        #expect(result.daysLeft == 1)
        #expect(result.spendTodayCents == 172_500)
    }

    @Test func theCycleFollowsTheScheduleBackwards() throws {
        let weekly = PayCycleInput(
            usualPayCents: 40_000, nextPayDate: date(2026, 12, 4), schedule: RecurrenceSchedule(frequency: .weekly, interval: 1, dayOfMonth: 1),
            registeredPays: [], spending: [], upcoming: ForecastInput(startBalanceCents: 0)
        )
        #expect(PayCycle.make(weekly, now: date(2026, 11, 29), calendar: rome)?.start == date(2026, 11, 27))
    }
}

@MainActor
struct PayCycleHomeTests {
    private func makeHousehold() throws -> (NSManagedObjectContext, Household, Account) {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let account = Account(context: context)
        account.name = "Conto"
        account.initialBalanceCents = 600_000
        account.household = household
        return (context, household, account)
    }

    private func income(
        arrived: Bool, in context: NSManagedObjectContext, _ household: Household, _ account: Account
    ) throws {
        _ = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.718", payDay: 10, alreadyArrivedThisMonth: arrived,
            account: account, in: household, context: context, locale: Locale(identifier: "it_IT"),
            now: date(2026, 11, 15, hour: 10), calendar: rome
        )
    }

    private func expense(_ cents: Int64, on day: Date, in context: NSManagedObjectContext, _ household: Household, _ account: Account) {
        let movement = Movement(context: context)
        movement.kind = .expense
        movement.amountCents = cents
        movement.date = day
        movement.account = account
        movement.household = household
    }

    @Test func theSentenceIsAboutThePayNotAboutTheAccount() throws {
        let (context, household, account) = try makeHousehold()
        try income(arrived: true, in: context, household, account)
        expense(30_000, on: date(2026, 11, 12), in: context, household, account)

        let snapshot = HomeSnapshot(household: household, now: date(2026, 11, 29, hour: 10), calendar: rome)
        #expect(snapshot.period == .untilPayDay(date(2026, 12, 10)))
        // 1.718 - 300 spent: 1.418 left, whatever the 6.000 of the account say. Eleven days to go.
        #expect(snapshot.leftInPeriod == Money(cents: 141_800))
        #expect(snapshot.spendToday == Money(cents: 141_800 / 11))
    }

    @Test func aPayNotWrittenDownWaitsInsteadOfInventingFigures() throws {
        let (context, household, account) = try makeHousehold()
        try income(arrived: false, in: context, household, account)
        let snapshot = HomeSnapshot(household: household, now: date(2026, 11, 15, hour: 10), calendar: rome)
        #expect(snapshot.period == .waitingForPay)
    }

    @Test func withoutAMainIncomeItFallsBackToTheMonth() throws {
        let (_, household, _) = try makeHousehold()
        #expect(HomeSnapshot(household: household, now: date(2026, 11, 15, hour: 10), calendar: rome).period == .untilEndOfMonth)
    }

    @Test func theBiggestIncomeIsTheMainOne() throws {
        let (context, household, account) = try makeHousehold()
        try income(arrived: true, in: context, household, account)
        let small = RecurringRule(context: context)
        small.name = "Affitto che incasso"
        small.kind = .income
        small.amountCents = 20_000
        small.nextDueDate = date(2026, 12, 20)
        small.account = account
        small.household = household
        #expect(PayCycleSnapshot.mainIncome(of: household)?.name == "Stipendio")
    }
}

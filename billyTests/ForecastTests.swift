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

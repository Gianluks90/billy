//
//  GoalTests.swift
//  billyTests
//

import CoreData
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
private let italian = Locale(identifier: "it_IT")

// MARK: Pure logic

struct GoalMathTests {
    private func status(
        target: Int64, saved: Int64, deadline: Date? = nil
    ) -> GoalStatus {
        GoalMath.status(targetCents: target, savedCents: saved, deadline: deadline, now: now, calendar: rome)
    }

    @Test func progressIsASharOfTheTarget() {
        let result = status(target: 300_000, saved: 186_000)
        #expect(result.remainingCents == 114_000)
        #expect(result.percent == 62)
        #expect(abs(result.fraction - 0.62) < 0.0001)
        #expect(!result.isReached)
        #expect(!result.isLate)
        #expect(result.monthlyNeededCents == nil) // no deadline, nothing to compute
    }

    @Test func aReachedGoalHasNothingLeft() {
        let result = status(target: 100_000, saved: 130_000, deadline: date(2027, 2, 15))
        #expect(result.isReached)
        #expect(result.remainingCents == 0)
        #expect(result.fraction == 1) // never past the end of the bar
        #expect(result.monthlyNeededCents == nil)
    }

    @Test func theMonthlyAmountIsWhatIsMissingOverTheMonthsLeftRoundedUp() {
        // Nov 15 to Feb 15: exactly three months. 100.000 / 3 = 33.333,33: up.
        #expect(status(target: 100_000, saved: 0, deadline: date(2027, 2, 15)).monthlyNeededCents == 33_334)
    }

    @Test func aStartedMonthCountsAsAWholeOne() {
        // Nov 15 to Feb 20: three months and five days, so four.
        #expect(status(target: 100_000, saved: 0, deadline: date(2027, 2, 20)).monthlyNeededCents == 25_000)
        #expect(GoalMath.monthsUntil(date(2027, 2, 20), from: date(2026, 11, 15), calendar: rome) == 4)
    }

    @Test func aDeadlineTodayMeansEverythingNow() {
        let result = status(target: 100_000, saved: 40_000, deadline: date(2026, 11, 15, hour: 18))
        #expect(result.monthlyNeededCents == 60_000)
        #expect(!result.isLate)
    }

    @Test func aDeadlineThatHasPassedIsLateAndHasNoMonthlyAmount() {
        let result = status(target: 100_000, saved: 40_000, deadline: date(2026, 11, 1))
        #expect(result.isLate)
        #expect(result.monthlyNeededCents == nil)
    }

    @Test func nothingBreaksWithOddValues() {
        #expect(status(target: 100_000, saved: -5_000).savedCents == 0)
        let noTarget = status(target: 0, saved: 0)
        #expect(noTarget.fraction == 0)
        #expect(!noTarget.isReached)
    }
}

struct SetAsideInTheCycleTests {
    /// Pay on the 10th: the pay of Nov 10 is written down, the next one is Dec 10. Today is Nov 29.
    private let today = date(2026, 11, 29, hour: 10)

    private func cycle(_ deposits: [DepositSample]) throws -> PayCycle {
        let input = PayCycleInput(
            usualPayCents: 171_800, nextPayDate: date(2026, 12, 10),
            schedule: RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 10),
            registeredPays: [PayRecord(date: date(2026, 11, 10), cents: 172_500)], spending: [],
            upcoming: ForecastInput(startBalanceCents: 0), setAside: deposits
        )
        return try #require(PayCycle.make(input, now: today, calendar: rome))
    }

    @Test func withoutDepositsNothingIsSetAside() throws {
        let result = try cycle([])
        #expect(result.setAsideCents == 0)
        #expect(result.leftCents == 172_500)
    }

    @Test func whatYouPutAsideThisCycleIsTakenOutOfWhatIsLeft() throws {
        let result = try cycle([DepositSample(date: date(2026, 11, 20), cents: 30_000)])
        #expect(result.setAsideCents == 30_000)
        #expect(result.leftCents == 142_500)
    }

    @Test func whatWasPutAsideInEarlierCyclesIsNotCountedAgain() throws {
        let result = try cycle([
            DepositSample(date: date(2026, 11, 9), cents: 80_000), // the day before the pay: the previous cycle
            DepositSample(date: date(2026, 11, 10), cents: 5_000), // the pay day itself: this cycle
            DepositSample(date: date(2026, 11, 30), cents: 9_000), // not happened yet
        ])
        #expect(result.setAsideCents == 5_000)
    }

    @Test func moneyTakenBackGivesBackWhatWasSetAside() throws {
        let result = try cycle([
            DepositSample(date: date(2026, 11, 12), cents: 30_000),
            DepositSample(date: date(2026, 11, 20), cents: -10_000),
        ])
        #expect(result.setAsideCents == 20_000)
        #expect(result.leftCents == 152_500)
    }
}

// MARK: With Core Data

@MainActor
struct GoalDataTests {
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
        let account: Account
    }

    private func setUp() throws -> Setup {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let account = Account(context: context)
        account.name = "Conto"
        account.initialBalanceCents = 600_000
        account.household = household
        return Setup(context: context, household: household, account: account)
    }

    private func makeGoal(_ setup: Setup, target: Int64, saved: Int64 = 0) -> Goal {
        let goal = Goal(context: setup.context)
        goal.name = "Vacanza"
        goal.targetCents = target
        goal.savedCents = saved
        goal.household = setup.household
        return goal
    }

    private func deposit(_ cents: Int64, on day: Date, to goal: Goal, in setup: Setup) {
        let deposit = GoalDeposit(context: setup.context)
        deposit.amountCents = cents
        deposit.date = day
        deposit.goal = goal
    }

    // MARK: Totals

    @Test func theTotalIsWhatTheGoalStartedWithPlusEveryDeposit() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000, saved: 10_000)
        deposit(5_000, on: date(2026, 11, 1), to: goal, in: setup)
        deposit(-2_000, on: date(2026, 11, 5), to: goal, in: setup)
        #expect(goal.totalSavedCents == 13_000)
    }

    @Test func theTotalIsNeverBelowZero() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000)
        deposit(-50_000, on: date(2026, 11, 1), to: goal, in: setup)
        #expect(goal.totalSavedCents == 0)
    }

    @Test func deletingAGoalDeletesItsDeposits() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000)
        deposit(5_000, on: date(2026, 11, 1), to: goal, in: setup)
        try setup.context.save()

        setup.context.delete(goal)
        try setup.context.save()
        #expect(try setup.context.count(for: NSFetchRequest<NSManagedObject>(entityName: "GoalDeposit")) == 0)
    }

    // MARK: The drafts

    @Test func aGoalNeedsANameAndATarget() throws {
        var draft = GoalDraft(now: now, calendar: rome)
        #expect(draft.problem(locale: italian) == .missingName)
        draft.name = "   "
        #expect(draft.problem(locale: italian) == .missingName)
        draft.name = "Vacanza"
        #expect(draft.problem(locale: italian) == .invalidTarget)
        draft.targetText = "0"
        #expect(draft.problem(locale: italian) == .invalidTarget)
        draft.targetText = "3.000"
        #expect(draft.problem(locale: italian) == nil)
    }

    @Test func aNewGoalStartsFromZero() throws {
        let setup = try setUp()
        var draft = GoalDraft(now: now, calendar: rome)
        draft.name = "  Vacanza "
        draft.targetText = "3.000"
        draft.hasDeadline = true
        draft.deadline = date(2027, 6, 30, hour: 15)

        let goal = try draft.commit(in: setup.household, context: setup.context, locale: italian, calendar: rome)
        #expect(goal.name == "Vacanza")
        #expect(goal.targetCents == 300_000)
        #expect(goal.savedCents == 0)
        #expect(goal.totalSavedCents == 0)
        #expect(goal.deadline == date(2027, 6, 30)) // the start of the day
        #expect(goal.household == setup.household)
    }

    @Test func aDraftWithoutADeadlineClearsIt() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000)
        goal.deadline = date(2027, 1, 1)

        var draft = GoalDraft(goal: goal, locale: italian, now: now, calendar: rome)
        #expect(draft.hasDeadline)
        draft.hasDeadline = false
        try draft.commit(editing: goal, in: setup.household, context: setup.context, locale: italian, calendar: rome)
        #expect(goal.deadline == nil)
    }

    @Test func editingAGoalKeepsWhatWasPutAside() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000)
        deposit(30_000, on: date(2026, 11, 1), to: goal, in: setup)

        var draft = GoalDraft(goal: goal, locale: italian, now: now, calendar: rome)
        #expect(draft.targetText == "1000")
        draft.targetText = "2.000"
        try draft.commit(editing: goal, in: setup.household, context: setup.context, locale: italian, calendar: rome)
        #expect(goal.targetCents == 200_000)
        #expect(goal.totalSavedCents == 30_000)
    }

    @Test func aDepositAddsAndAWithdrawalTakesBack() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000)

        var put = DepositDraft(now: now, calendar: rome)
        put.amountText = "50"
        put.date = date(2026, 11, 14, hour: 17)
        let added = try put.commit(to: goal, context: setup.context, locale: italian, calendar: rome)
        #expect(added.amountCents == 5_000)
        #expect(added.date == date(2026, 11, 14))
        #expect(goal.totalSavedCents == 5_000)

        var take = DepositDraft(now: now, calendar: rome)
        take.amountText = "20"
        take.isWithdrawal = true
        let taken = try take.commit(to: goal, context: setup.context, locale: italian, calendar: rome)
        #expect(taken.amountCents == -2_000)
        #expect(goal.totalSavedCents == 3_000)
    }

    @Test func youCantTakeOutMoreThanWasPutAside() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000)
        deposit(3_000, on: date(2026, 11, 1), to: goal, in: setup)

        var take = DepositDraft(now: now, calendar: rome)
        take.amountText = "31"
        take.isWithdrawal = true
        #expect(throws: DepositDraft.Problem.moreThanSaved) {
            try take.commit(to: goal, context: setup.context, locale: italian, calendar: rome)
        }
        #expect(goal.totalSavedCents == 3_000)
    }

    @Test func aDepositNeedsARealAmount() throws {
        let setup = try setUp()
        let goal = makeGoal(setup, target: 100_000)
        for text in ["", "0", "abc", "-5"] {
            var draft = DepositDraft(now: now, calendar: rome)
            draft.amountText = text
            #expect(throws: DepositDraft.Problem.invalidAmount) {
                try draft.commit(to: goal, context: setup.context, locale: italian, calendar: rome)
            }
        }
    }

    // MARK: On the Home

    @Test func whatYouPutAsideThisCycleLowersWhatTheHomeSaysIsLeft() throws {
        let setup = try setUp()
        _ = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.718", payDay: 10, alreadyArrivedThisMonth: true,
            account: setup.account, in: setup.household, context: setup.context, locale: italian,
            now: now, calendar: rome
        )
        let goal = makeGoal(setup, target: 300_000)
        let today = date(2026, 11, 29, hour: 10)

        let before = HomeSnapshot(household: setup.household, now: today, calendar: rome)
        #expect(before.leftInPeriod == Money(cents: 171_800))

        deposit(30_000, on: date(2026, 11, 20), to: goal, in: setup)
        deposit(70_000, on: date(2026, 10, 20), to: goal, in: setup) // an earlier cycle: already counted then
        let after = HomeSnapshot(household: setup.household, now: today, calendar: rome)
        #expect(after.leftInPeriod == Money(cents: 141_800))
    }

    @Test func withoutAMainIncomeEverythingSetAsideIsOutOfTheWay() throws {
        let setup = try setUp()
        let free = HomeSnapshot(household: setup.household, now: now, calendar: rome)
        #expect(free.period == .untilEndOfMonth)
        #expect(free.leftInPeriod == Money(cents: 600_000))

        _ = makeGoal(setup, target: 300_000, saved: 100_000)
        let goal = makeGoal(setup, target: 300_000)
        deposit(20_000, on: date(2026, 9, 1), to: goal, in: setup)
        let kept = HomeSnapshot(household: setup.household, now: now, calendar: rome)
        #expect(kept.leftInPeriod == Money(cents: 600_000 - 100_000 - 20_000))
    }

    @Test func theHomeShowsTheNextGoalStillToReachWithEverythingSavedSoFar() throws {
        let setup = try setUp()
        let reached = makeGoal(setup, target: 100_000)
        deposit(100_000, on: date(2026, 11, 1), to: reached, in: setup)
        let open = makeGoal(setup, target: 200_000)
        open.name = "Bici"
        deposit(50_000, on: date(2026, 11, 2), to: open, in: setup)

        let snapshot = HomeSnapshot(household: setup.household, now: now, calendar: rome)
        let shown = try #require(snapshot.goal)
        #expect(shown.name == "Bici")
        #expect(shown.saved == Money(cents: 50_000))
        #expect(shown.percent == 25)
    }

    // MARK: Backup

    @Test func depositsSurviveExportAndImport() throws {
        let source = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: source)
        let account = Account(context: source)
        account.name = "Conto"
        account.household = household
        let goal = Goal(context: source)
        goal.name = "Vacanza"
        goal.targetCents = 300_000
        goal.savedCents = 10_000
        goal.household = household
        for (cents, day) in [(5_000, date(2026, 11, 1)), (-2_000, date(2026, 11, 5))] as [(Int64, Date)] {
            let deposit = GoalDeposit(context: source)
            deposit.amountCents = cents
            deposit.date = day
            deposit.goal = goal
        }
        try source.save()

        let json = try DataBackup.exportJSON(from: source, now: now)
        let target = try makeContext()
        try DataBackup.importJSON(json, into: target)

        let imported = try #require(try target.fetch(Goal.fetchRequest()).first)
        #expect(imported.totalSavedCents == 13_000)
        #expect(imported.sortedDeposits.map(\.amountCents) == [5_000, -2_000])
        #expect(try DataBackup.exportJSON(from: target, now: now) == json)
    }

    @Test func aBackupFromBeforeDepositsStillReads() throws {
        let old = Data(#"""
        {"formatVersion": 1, "exportedAt": "2026-11-15T10:00:00Z", "householdName": "Casa", "people": [], "accounts": [], "subcategories": [],
         "recurringRules": [], "movements": [], "wishlistItems": [], "exaggerationRules": [],
         "goals": [{"name": "Vacanza", "targetCents": 300000, "savedCents": 186000}]}
        """#.utf8)
        let target = try makeContext()
        try DataBackup.importJSON(old, into: target)
        let goal = try #require(try target.fetch(Goal.fetchRequest()).first)
        #expect(goal.totalSavedCents == 186_000)
        #expect(goal.sortedDeposits.isEmpty)
    }
}

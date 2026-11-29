//
//  RecurrenceTests.swift
//  billyTests
//

import CoreData
import Foundation
import Testing
import UserNotifications
@testable import billy

/// A fixed calendar, so the results don't depend on where the tests run.
private let rome: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .gmt
    calendar.locale = Locale(identifier: "it_IT")
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) -> Date {
    rome.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
}

struct RecurrenceScheduleTests {

    @Test func monthlyOnThe31stClampsToShortMonthsAndComesBack() {
        let schedule = RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 31)
        var current = date(2027, 1, 31)
        var seen: [Date] = []
        for _ in 0..<4 {
            current = schedule.next(after: current, calendar: rome)
            seen.append(current)
        }
        // Feb 28, then back to Mar 31 (not Mar 28), then Apr 30, then May 31.
        #expect(seen == [date(2027, 2, 28), date(2027, 3, 31), date(2027, 4, 30), date(2027, 5, 31)])
    }

    @Test func leapYearsKeepFebruary29() {
        let monthly = RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 31)
        #expect(monthly.next(after: date(2028, 1, 31), calendar: rome) == date(2028, 2, 29))

        let yearly = RecurrenceSchedule(frequency: .yearly, interval: 1, dayOfMonth: 29)
        var current = date(2028, 2, 29)
        var seen: [Date] = []
        for _ in 0..<4 {
            current = yearly.next(after: current, calendar: rome)
            seen.append(current)
        }
        #expect(seen == [date(2029, 2, 28), date(2030, 2, 28), date(2031, 2, 28), date(2032, 2, 29)])
    }

    @Test func intervalsMultiplyTheStep() {
        let quarterly = RecurrenceSchedule(frequency: .monthly, interval: 3, dayOfMonth: 15)
        #expect(quarterly.next(after: date(2026, 11, 15), calendar: rome) == date(2027, 2, 15))

        let everyOtherWeek = RecurrenceSchedule(frequency: .weekly, interval: 2, dayOfMonth: 1)
        #expect(everyOtherWeek.next(after: date(2026, 11, 28), calendar: rome) == date(2026, 12, 12))

        let everyTwoYears = RecurrenceSchedule(frequency: .yearly, interval: 2, dayOfMonth: 10)
        #expect(everyTwoYears.next(after: date(2026, 3, 10), calendar: rome) == date(2028, 3, 10))
    }

    @Test func weeklyIsNotFooledByDaylightSavingTime() {
        // In Italy the clocks go back on Oct 25, 2026: a week later is still midnight.
        let weekly = RecurrenceSchedule(frequency: .weekly, interval: 1, dayOfMonth: 1)
        #expect(weekly.next(after: date(2026, 10, 20), calendar: rome) == date(2026, 10, 27))
    }

    @Test func nextAlwaysStartsTheDay() {
        let monthly = RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 5)
        #expect(monthly.next(after: date(2026, 11, 5, hour: 17, minute: 42), calendar: rome) == date(2026, 12, 5))
    }

    @Test func invalidValuesAreClamped() {
        let schedule = RecurrenceSchedule(frequency: .monthly, interval: 0, dayOfMonth: 99)
        #expect(schedule.interval == 1)
        #expect(schedule.dayOfMonth == 31)
        #expect(RecurrenceSchedule(frequency: .monthly, interval: -4, dayOfMonth: 0).dayOfMonth == 1)
    }

    @Test func occurrencesStopAtTheEndOrTheLimit() {
        let schedule = RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 1)
        let all = schedule.occurrences(from: date(2026, 12, 1), through: date(2027, 3, 1), limit: 99, calendar: rome)
        #expect(all == [date(2026, 12, 1), date(2027, 1, 1), date(2027, 2, 1), date(2027, 3, 1)])

        let limited = schedule.occurrences(from: date(2026, 12, 1), through: date(2030, 1, 1), limit: 2, calendar: rome)
        #expect(limited.count == 2)
    }
}

struct ReminderPlannerTests {
    private let rent = ReminderInput(
        key: "rent",
        name: "Affitto",
        amount: Money(cents: 78_000),
        nextDue: date(2026, 12, 1),
        endDate: nil,
        schedule: RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 1),
        isExpense: true
    )

    private func plan(_ inputs: [ReminderInput], lead: Int = 3, now: Date = date(2026, 11, 20, hour: 12), limit: Int = 3) -> [PlannedReminder] {
        ReminderPlanner.plan(inputs, leadDays: lead, now: now, calendar: rome, perRuleLimit: limit)
    }

    @Test func remindsAtNineInTheMorningTheChosenDaysBefore() {
        let reminders = plan([rent])
        #expect(reminders.map(\.fireDate) == [
            date(2026, 11, 28, hour: 9), date(2026, 12, 29, hour: 9), date(2027, 1, 29, hour: 9)
        ])
        #expect(reminders.map(\.dueDate) == [date(2026, 12, 1), date(2027, 1, 1), date(2027, 2, 1)])
        #expect(reminders.allSatisfy { $0.daysBefore == 3 && $0.name == "Affitto" && $0.amount == Money(cents: 78_000) })
    }

    @Test func zeroDaysMeansTheDueDayItself() {
        let reminders = plan([rent], lead: 0)
        #expect(reminders.first?.fireDate == date(2026, 12, 1, hour: 9))
    }

    @Test func remindersAlreadyInThePastAreSkipped() {
        // Now is Nov 28 at noon: the 9:00 reminder for Dec 1 (3 days before) has already passed.
        let reminders = plan([rent], now: date(2026, 11, 28, hour: 12))
        #expect(reminders.first?.fireDate == date(2026, 12, 29, hour: 9))
        #expect(reminders.allSatisfy { $0.fireDate > date(2026, 11, 28, hour: 12) })
    }

    @Test func identifiersAreStableAndStartWithThePrefix() {
        let first = plan([rent])
        let again = plan([rent])
        #expect(first.map(\.identifier) == again.map(\.identifier))
        #expect(first.first?.identifier == "billy.reminder.rent.20261201")
        #expect(first.allSatisfy { $0.identifier.hasPrefix(ReminderPlanner.identifierPrefix) })
        #expect(Set(first.map(\.identifier)).count == first.count)
    }

    @Test func onlyExpensesWithADueDateGetReminders() {
        let income = ReminderInput(key: "salary", name: "Stipendio", amount: Money(cents: 190_000), nextDue: rent.nextDue,
                                   endDate: nil, schedule: rent.schedule, isExpense: false)
        let finished = ReminderInput(key: "done", name: "Finito", amount: Money(cents: 100), nextDue: nil,
                                     endDate: nil, schedule: rent.schedule, isExpense: true)
        #expect(plan([income, finished]).isEmpty)
    }

    // MARK: Pay day (incomes that wait for the user)

    private let salary = ReminderInput(
        key: "salary", name: "Stipendio", amount: Money(cents: 150_000), nextDue: date(2026, 12, 27), endDate: nil,
        schedule: RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 27),
        isExpense: false, isIncome: true, autoBook: false, ruleID: "rule-1"
    )

    @Test func anIncomeGetsTheNotificationOfTheDayAndTheOneOfTheDayAfter() {
        let reminders = plan([salary], limit: 1)

        #expect(reminders.map(\.kind) == [.payDay, .payDayFollowUp])
        #expect(reminders.map(\.fireDate) == [date(2026, 12, 27, hour: 9), date(2026, 12, 28, hour: 9)])
        #expect(reminders.allSatisfy { $0.dueDate == date(2026, 12, 27) && $0.ruleID == "rule-1" && $0.name == "Stipendio" })
        #expect(reminders.map(\.identifier) == ["billy.reminder.salary.20261227.payday", "billy.reminder.salary.20261227.followup"])
    }

    @Test func thePayDayLimitCountsPaysNotNotifications() {
        // Three pays ahead, two notifications each.
        let reminders = plan([salary], limit: 3)
        #expect(reminders.count == 6)
        #expect(Set(reminders.map(\.dueDate)).count == 3)
        #expect(Set(reminders.map(\.identifier)).count == 6)
    }

    @Test func theLeadDaysAreForExpensesOnly() {
        // "3 days before" makes no sense for a pay: it is always the day itself.
        #expect(plan([salary], lead: 0) == plan([salary], lead: 7))
    }

    @Test func anIncomeThatBooksItselfNeedsNoQuestion() {
        let automatic = ReminderInput(
            key: "auto", name: "Affitto attivo", amount: Money(cents: 50_000), nextDue: date(2026, 12, 1), endDate: nil,
            schedule: salary.schedule, isExpense: false, isIncome: true, autoBook: true, ruleID: "rule-2"
        )
        #expect(plan([automatic]).isEmpty)
    }

    @Test func ifTheDayHasPassedOnlyTheFollowUpIsLeft() {
        // Pay day is today at noon: the 9:00 of today is gone, the 9:00 of tomorrow is still to come.
        let reminders = plan([salary], now: date(2026, 12, 27, hour: 12), limit: 1)
        #expect(reminders.map(\.kind) == [.payDayFollowUp])
        #expect(reminders.first?.fireDate == date(2026, 12, 28, hour: 9))
    }

    @Test func anOverduePayWalksForwardToTheNextPayDay() {
        let overdue = ReminderInput(
            key: "late", name: "Stipendio", amount: Money(cents: 150_000), nextDue: date(2026, 11, 5), endDate: nil,
            schedule: RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 5),
            isExpense: false, isIncome: true, autoBook: false, ruleID: "rule-3"
        )
        // Nov 5 and 6 are gone: the next one to warn about is December's.
        let reminders = plan([overdue], now: date(2026, 11, 20, hour: 12), limit: 1)
        #expect(reminders.first?.fireDate == date(2026, 12, 5, hour: 9))
    }

    @Test func anIncomeWithoutADueDateOrPastItsEndGetsNothing() {
        let finished = ReminderInput(
            key: "end", name: "Fine", amount: Money(cents: 100), nextDue: nil, endDate: nil,
            schedule: salary.schedule, isExpense: false, isIncome: true, autoBook: false, ruleID: "r"
        )
        let ended = ReminderInput(
            key: "ended", name: "Finito", amount: Money(cents: 100), nextDue: date(2026, 12, 27), endDate: date(2026, 11, 1),
            schedule: salary.schedule, isExpense: false, isIncome: true, autoBook: false, ruleID: "r"
        )
        #expect(plan([finished, ended]).isEmpty)
    }

    @Test func expensesAndIncomesTogetherAreSortedByTime() {
        let reminders = plan([salary, rent], limit: 1)
        #expect(reminders.map(\.fireDate) == reminders.map(\.fireDate).sorted())
        #expect(Set(reminders.map(\.kind)) == [.expense, .payDay, .payDayFollowUp])
    }

    @Test func theTimeIsTheUsersAndNotAlwaysNine() {
        let reminders = ReminderPlanner.plan(
            [rent], leadDays: 3, now: date(2026, 11, 20, hour: 12), calendar: rome, minuteOfDay: 18 * 60 + 45, perRuleLimit: 1
        )
        #expect(reminders.first?.fireDate == date(2026, 11, 28, hour: 18, minute: 45))
    }

    @Test func payDayNotificationsFollowTheSameTime() {
        let reminders = ReminderPlanner.plan(
            [salary], leadDays: 3, now: date(2026, 11, 20, hour: 12), calendar: rome, minuteOfDay: 7 * 60 + 30, perRuleLimit: 1
        )
        #expect(reminders.map(\.fireDate) == [date(2026, 12, 27, hour: 7, minute: 30), date(2026, 12, 28, hour: 7, minute: 30)])
    }

    @Test func aTimeAlreadyGoneTodayIsSkippedLikeAnyOtherReminder() {
        // Pay day is today, and the user chose 8:00: at noon it is gone, and only tomorrow's is left.
        let reminders = ReminderPlanner.plan(
            [salary], leadDays: 3, now: date(2026, 12, 27, hour: 12), calendar: rome, minuteOfDay: 8 * 60, perRuleLimit: 1
        )
        #expect(reminders.map(\.kind) == [.payDayFollowUp])
    }

    @Test func theEndDateStopsTheReminders() {
        let ending = ReminderInput(key: "loan", name: "Rata", amount: Money(cents: 20_000), nextDue: date(2026, 12, 1),
                                   endDate: date(2027, 1, 1), schedule: rent.schedule, isExpense: true)
        #expect(plan([ending]).map(\.dueDate) == [date(2026, 12, 1), date(2027, 1, 1)])
    }

    @Test func farAwayDueDatesWaitForLater() {
        let reminders = ReminderPlanner.plan([rent], leadDays: 3, now: date(2026, 11, 20, hour: 12), calendar: rome, horizonDays: 45)
        // Horizon is Jan 4: Dec 1 and Jan 1 fit, Feb 1 does not.
        #expect(reminders.map(\.dueDate) == [date(2026, 12, 1), date(2027, 1, 1)])
    }

    @Test func aRuleLeftOverdueForYearsWalksForwardToTheFuture() {
        let old = ReminderInput(key: "old", name: "Vecchia", amount: Money(cents: 500), nextDue: date(2010, 1, 15),
                                endDate: nil, schedule: RecurrenceSchedule(frequency: .weekly, interval: 1, dayOfMonth: 1),
                                isExpense: true)
        let now = date(2026, 11, 20, hour: 12)
        let reminders = plan([old], now: now)
        #expect(reminders.count == 3)
        #expect(reminders.allSatisfy { $0.fireDate > now })
    }

    @Test func theGlobalLimitKeepsTheEarliestOnes() {
        let many = (0..<5).map { index in
            ReminderInput(key: "r\(index)", name: "Voce \(index)", amount: Money(cents: 100),
                          nextDue: date(2026, 12, 1 + index), endDate: nil, schedule: rent.schedule, isExpense: true)
        }
        let reminders = ReminderPlanner.plan(many, leadDays: 3, now: date(2026, 11, 20, hour: 12), calendar: rome, globalLimit: 4)
        #expect(reminders.count == 4)
        #expect(reminders.map(\.fireDate) == reminders.map(\.fireDate).sorted())
        #expect(reminders.first?.name == "Voce 0")
    }
}

struct ReminderCopyTests {
    private let italian = Locale(identifier: "it_IT")
    private let amount = Money(cents: 78_000)

    @Test func sayHowManyDaysAreLeft() {
        #expect(ReminderCopy.body(name: "Affitto", amount: amount, daysBefore: 3, locale: italian)
                == "Psst, Affitto (€\u{00A0}780) arriva tra 3 giorni.")
        #expect(ReminderCopy.body(name: "Affitto", amount: amount, daysBefore: 7, locale: italian)
                == "Psst, Affitto (€\u{00A0}780) arriva tra 7 giorni.")
    }

    @Test func tomorrowAndToday() {
        #expect(ReminderCopy.body(name: "Netflix", amount: Money(cents: 1_299), daysBefore: 1, locale: italian)
                == "Psst, Netflix (€\u{00A0}12,99) scade domani.")
        #expect(ReminderCopy.body(name: "Netflix", amount: Money(cents: 1_299), daysBefore: 0, locale: italian)
                == "Psst, Netflix (€\u{00A0}12,99) scade oggi.")
    }
}

struct PayDayCopyTests {
    private let italian = Locale(identifier: "it_IT")
    private let amount = Money(cents: 150_000)

    @Test func theTitleSaysItIsPayDayAndTheDayAfterSaysItWas() {
        #expect(ReminderCopy.payDayTitle(followUp: false) == "È giorno di paga")
        #expect(ReminderCopy.payDayTitle(followUp: true) == "Ieri era giorno di paga")
    }

    @Test func theBodyAsksWhenToWriteItDownWithTheUsualAmount() {
        #expect(ReminderCopy.payDayBody(name: "Stipendio", amount: amount, followUp: false, locale: italian)
                == "Quando registriamo Stipendio? Di solito sono €\u{00A0}1.500.")
    }

    @Test func theFollowUpSaysItIsStillNotWrittenDown() {
        #expect(ReminderCopy.payDayBody(name: "Stipendio", amount: amount, followUp: true, locale: italian)
                == "Stipendio non è ancora registrato. Di solito sono €\u{00A0}1.500: lo facciamo adesso?")
    }
}

struct ReminderSummaryTests {
    private let italian = Locale(identifier: "it_IT")

    private func summary(enabled: Bool = true, lead: Int = 3, minute: Int = 9 * 60) -> String {
        ReminderCopy.summary(enabled: enabled, leadDays: lead, minuteOfDay: minute, locale: italian, calendar: rome)
    }

    @Test func saysWhenAndWhereToChangeIt() {
        let text = summary()
        #expect(text.contains("3 giorni prima"))
        #expect(text.contains("alle 9:00"))
        #expect(text.contains("giorno di paga"))
        #expect(text.contains("Impostazioni")) // where to change them
    }

    @Test func followsTheUsersChoices() {
        #expect(summary(lead: 0).contains("il giorno stesso"))
        #expect(summary(lead: 1).contains("1 giorno prima"))
        #expect(summary(lead: 7).contains("7 giorni prima"))
        #expect(summary(minute: 18 * 60 + 30).contains("18:30"))
        #expect(!summary(minute: 18 * 60 + 30).contains("9:00"))
    }

    @Test func whenTheyAreOffItSaysSoAndWhereToTurnThemOn() {
        let text = summary(enabled: false)
        #expect(text.contains("spenti"))
        #expect(text.contains("Impostazioni"))
        #expect(!text.contains("9:00")) // no times for something that is off
    }
}

struct ReminderSettingsTests {
    private func freshDefaults() throws -> (UserDefaults, String) {
        let suite = "billy.tests.reminders.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test func defaultsAreOnAndThreeDays() throws {
        let (defaults, suite) = try freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ReminderSettings.isEnabled(defaults))
        #expect(ReminderSettings.leadDays(defaults) == 3)
    }

    @Test func storedValuesAreReadBack() throws {
        let (defaults, suite) = try freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: ReminderSettings.enabledKey)
        defaults.set(7, forKey: ReminderSettings.leadDaysKey)
        #expect(!ReminderSettings.isEnabled(defaults))
        #expect(ReminderSettings.leadDays(defaults) == 7)
    }

    @Test func theTimeIsNineUntilTheUserChoosesAndThenItIsTheirs() throws {
        let (defaults, suite) = try freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ReminderSettings.minuteOfDay(defaults) == 9 * 60)

        defaults.set(8 * 60 + 30, forKey: ReminderSettings.timeKey)
        #expect(ReminderSettings.minuteOfDay(defaults) == 510)
        defaults.set(0, forKey: ReminderSettings.timeKey) // midnight is a time like any other
        #expect(ReminderSettings.minuteOfDay(defaults) == 0)
    }

    @Test func aTimeOutsideTheDayFallsBackToTheDefault() throws {
        let (defaults, suite) = try freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        for wrong in [-1, 1_440, 99_999] {
            defaults.set(wrong, forKey: ReminderSettings.timeKey)
            #expect(ReminderSettings.minuteOfDay(defaults) == ReminderSettings.defaultMinuteOfDay)
        }
        #expect(ReminderSettings.isValid(minuteOfDay: 0))
        #expect(ReminderSettings.isValid(minuteOfDay: 1_439))
        #expect(!ReminderSettings.isValid(minuteOfDay: 1_440))
    }

    @Test func theTimeIsWrittenTheWayTheLocaleWritesIt() {
        let italian = Locale(identifier: "it_IT")
        #expect(ReminderSettings.timeText(minuteOfDay: 9 * 60, locale: italian, calendar: rome) == "9:00")
        #expect(ReminderSettings.timeText(minuteOfDay: 8 * 60 + 30, locale: italian, calendar: rome) == "8:30")
        #expect(ReminderSettings.timeText(minuteOfDay: 18 * 60 + 5, locale: italian, calendar: rome) == "18:05")
        // A wrong value reads as the default, like it does everywhere else.
        #expect(ReminderSettings.timeText(minuteOfDay: -4, locale: italian, calendar: rome) == "9:00")
    }

    @Test func aValueOutsideTheOptionsFallsBackToTheDefault() throws {
        let (defaults, suite) = try freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(5, forKey: ReminderSettings.leadDaysKey)
        #expect(ReminderSettings.leadDays(defaults) == ReminderSettings.defaultLeadDays)
    }
}

/// A notification center that only remembers what it was asked, so the tests never touch the real one.
@MainActor
private final class FakeNotificationCenter: NotificationScheduling {
    struct Scheduled: Equatable {
        let identifier: String
        let title: String
        let body: String
        let fireDate: Date
        var categoryIdentifier: String?
        var userInfo: [String: String] = [:]
    }

    var pending: [String]
    var status: UNAuthorizationStatus
    /// What the status becomes when the user answers the permission prompt.
    var statusAfterPrompt: UNAuthorizationStatus
    private(set) var scheduled: [Scheduled] = []
    private(set) var removed: [String] = []
    private(set) var promptCount = 0

    init(pending: [String] = [], status: UNAuthorizationStatus = .authorized, statusAfterPrompt: UNAuthorizationStatus = .authorized) {
        self.pending = pending
        self.status = status
        self.statusAfterPrompt = statusAfterPrompt
    }

    func pendingIdentifiers() async -> [String] { pending }

    func removePending(identifiers: [String]) {
        removed += identifiers
        pending.removeAll { identifiers.contains($0) }
    }

    func schedule(
        identifier: String, title: String, body: String, categoryIdentifier: String?, userInfo: [String: String],
        at fireDate: Date, calendar: Calendar
    ) async throws {
        scheduled.append(Scheduled(
            identifier: identifier, title: title, body: body, fireDate: fireDate,
            categoryIdentifier: categoryIdentifier, userInfo: userInfo
        ))
        pending.append(identifier)
    }

    func authorizationStatus() async -> UNAuthorizationStatus { status }

    func requestAuthorization() async throws -> Bool {
        promptCount += 1
        status = statusAfterPrompt
        return status == .authorized
    }
}

@MainActor
struct ReminderSchedulerTests {
    private let italian = Locale(identifier: "it_IT")
    private let reminder = PlannedReminder(
        identifier: "billy.reminder.rent.20261201",
        fireDate: date(2026, 11, 28, hour: 9),
        dueDate: date(2026, 12, 1),
        name: "Affitto",
        amount: Money(cents: 78_000),
        daysBefore: 3
    )

    @Test func replacesOnlyBillysOwnPendingReminders() async {
        let center = FakeNotificationCenter(pending: ["billy.reminder.old.20261101", "somebody.else"])
        await ReminderScheduler(center: center).sync([reminder], locale: italian, calendar: rome)

        #expect(center.removed == ["billy.reminder.old.20261101"])
        #expect(center.pending.contains("somebody.else"))
        #expect(center.scheduled.map(\.identifier) == ["billy.reminder.rent.20261201"])
    }

    @Test func theNotificationHasTheTextAndTheTime() async {
        let center = FakeNotificationCenter()
        await ReminderScheduler(center: center).sync([reminder], locale: italian, calendar: rome)

        let scheduled = center.scheduled.first
        #expect(scheduled?.title == "Billy")
        #expect(scheduled?.body == "Psst, Affitto (€\u{00A0}780) arriva tra 3 giorni.")
        #expect(scheduled?.fireDate == date(2026, 11, 28, hour: 9))
    }

    @Test func anExpenseReminderHasNoActions() async {
        let center = FakeNotificationCenter()
        await ReminderScheduler(center: center).sync([reminder], locale: italian, calendar: rome)
        #expect(center.scheduled.first?.categoryIdentifier == nil)
    }

    @Test func aPayDayNotificationCarriesTheActionsAndTheRule() async {
        let payDay = PlannedReminder(
            identifier: "billy.reminder.salary.20261227.payday",
            fireDate: date(2026, 12, 27, hour: 9),
            dueDate: date(2026, 12, 27),
            name: "Stipendio",
            amount: Money(cents: 150_000),
            daysBefore: 0,
            kind: .payDay,
            ruleID: "x-coredata://ABC/RecurringRule/p1"
        )
        let followUp = PlannedReminder(
            identifier: "billy.reminder.salary.20261227.followup",
            fireDate: date(2026, 12, 28, hour: 9),
            dueDate: date(2026, 12, 27),
            name: "Stipendio",
            amount: Money(cents: 150_000),
            daysBefore: 0,
            kind: .payDayFollowUp,
            ruleID: "x-coredata://ABC/RecurringRule/p1"
        )
        let center = FakeNotificationCenter()
        await ReminderScheduler(center: center).sync([payDay, followUp], locale: italian, calendar: rome)

        #expect(center.scheduled.map(\.title) == ["È giorno di paga", "Ieri era giorno di paga"])
        #expect(center.scheduled.first?.body == "Quando registriamo Stipendio? Di solito sono €\u{00A0}1.500.")
        #expect(center.scheduled.allSatisfy { $0.categoryIdentifier == PayDayAction.categoryIdentifier })
        #expect(center.scheduled.allSatisfy { $0.userInfo == [PayDayAction.ruleIDKey: "x-coredata://ABC/RecurringRule/p1"] })
    }

    @Test func withoutPermissionItSchedulesNothingButStillCleansUp() async {
        let center = FakeNotificationCenter(pending: ["billy.reminder.old.20261101"], status: .denied)
        await ReminderScheduler(center: center).sync([reminder], locale: italian, calendar: rome)

        #expect(center.scheduled.isEmpty)
        #expect(center.pending.isEmpty)
    }

    @Test func anEmptyPlanRemovesEverythingOfBillys() async {
        let center = FakeNotificationCenter(pending: ["billy.reminder.a.1", "billy.reminder.b.2", "other"])
        await ReminderScheduler(center: center).sync([], locale: italian, calendar: rome)

        #expect(center.pending == ["other"])
        #expect(center.scheduled.isEmpty)
    }

    @Test func permissionIsAskedOnlyTheFirstTime() async {
        let undecided = FakeNotificationCenter(status: .notDetermined, statusAfterPrompt: .authorized)
        #expect(await ReminderAuthorization.requestIfNeeded(using: undecided) == .authorized)
        #expect(undecided.promptCount == 1)

        let denied = FakeNotificationCenter(status: .denied)
        #expect(await ReminderAuthorization.requestIfNeeded(using: denied) == .denied)
        #expect(denied.promptCount == 0)

        let refused = FakeNotificationCenter(status: .notDetermined, statusAfterPrompt: .denied)
        #expect(await ReminderAuthorization.requestIfNeeded(using: refused) == .denied)
    }
}

/// These tests work on the shared in-memory sample store and always `rollback()` at the end.
@MainActor
struct RecurrenceBookingTests {
    private var context: NSManagedObjectContext { PersistenceController.preview.viewContext }

    private func rule(named name: String) throws -> RecurringRule {
        let household = try #require(try context.currentHousehold())
        return try #require((household.recurringRules as? Set<RecurringRule>)?.first { $0.name == name })
    }

    @Test func sampleRulesFollowTheirDueDate() throws {
        let rent = try rule(named: "Affitto")
        let due = try #require(rent.nextDueDate)
        #expect(Int(rent.dayOfMonth) == Calendar.current.component(.day, from: due))
        #expect(rent.schedule.frequency == .monthly)
        #expect(rent.amount == Money(cents: 78_000))
    }

    @Test func bookingWritesTheMovementAndMovesTheRuleForward() throws {
        defer { context.rollback() }
        let household = try #require(try context.currentHousehold())
        let rent = try rule(named: "Affitto")
        let due = try #require(rent.nextDueDate)
        let movementsBefore = household.movements?.count ?? 0

        let movement = try RecurrenceBooking.book(rent, in: context, calendar: rome)

        #expect(household.movements?.count == movementsBefore + 1)
        #expect(movement.kind == .expense)
        #expect(movement.amountCents == 78_000)
        #expect(movement.category == .casa)
        #expect(movement.note == "Affitto")
        #expect(movement.date == due)
        #expect(movement.account == rent.account)
        #expect(movement.recurringRule == rent)
        #expect(movement.household == household)
        #expect(movement.author == household.currentPerson)
        #expect(rent.nextDueDate == rent.schedule.next(after: due, calendar: rome))
    }

    @Test func bookingAnIncomeWritesAnIncome() throws {
        defer { context.rollback() }
        let salary = try rule(named: "Stipendio")
        let movement = try RecurrenceBooking.book(salary, in: context, calendar: rome)
        #expect(movement.kind == .income)
        #expect(movement.signedAmount.cents == 190_000)
    }

    @Test func skippingMovesTheRuleWithoutWritingAnything() throws {
        defer { context.rollback() }
        let household = try #require(try context.currentHousehold())
        let netflix = try rule(named: "Netflix")
        let due = try #require(netflix.nextDueDate)
        let movementsBefore = household.movements?.count ?? 0

        try RecurrenceBooking.skip(netflix, calendar: rome)

        #expect(household.movements?.count == movementsBefore)
        #expect(netflix.nextDueDate == netflix.schedule.next(after: due, calendar: rome))
    }

    @Test func theRuleEndsWhenTheNextDueDateWouldPassTheEndDate() throws {
        defer { context.rollback() }
        let rent = try rule(named: "Affitto")
        rent.endDate = rent.nextDueDate // the next payment is the last one

        try RecurrenceBooking.book(rent, in: context, calendar: rome)
        #expect(rent.nextDueDate == nil)
        #expect(rent.isFinished)

        #expect(throws: RecurrenceBooking.BookingError.finished) { try RecurrenceBooking.book(rent, in: context) }
        #expect(throws: RecurrenceBooking.BookingError.finished) { try RecurrenceBooking.skip(rent) }
    }

    @Test func dueMeansTodayOrLate() throws {
        defer { context.rollback() }
        let rent = try rule(named: "Affitto") // due in 3 days
        let due = try #require(rent.nextDueDate)

        #expect(!rent.isDue(calendar: rome))
        #expect(!rent.isDue(on: rome.date(byAdding: .day, value: -1, to: due) ?? due, calendar: rome))
        #expect(rent.isDue(on: due, calendar: rome))
        #expect(rent.isDue(on: rome.date(byAdding: .day, value: 2, to: due) ?? due, calendar: rome))

        rent.nextDueDate = nil // a finished rule is never due
        #expect(!rent.isDue(on: due, calendar: rome))
    }

    @Test func aRuleWithoutAnAccountCannotBeBooked() throws {
        defer { context.rollback() }
        let rent = try rule(named: "Affitto")
        let due = rent.nextDueDate
        rent.account = nil

        #expect(throws: RecurrenceBooking.BookingError.missingAccount) { try RecurrenceBooking.book(rent, in: context) }
        #expect(rent.nextDueDate == due) // nothing moved
    }

    @Test func aFinishedRuleDisappearsFromTheHomeNextDue() throws {
        defer { context.rollback() }
        let household = try #require(try context.currentHousehold())
        #expect(HomeSnapshot(household: household).nextDue?.name == "Affitto")

        try rule(named: "Affitto").nextDueDate = nil
        #expect(HomeSnapshot(household: household).nextDue?.name == "Netflix")
    }
}

/// The unified form: a recurring payment is a movement that repeats. Like the other tests on the sample store,
/// they never save and always `rollback()` at the end.
@MainActor
struct RepeatingMovementDraftTests {
    private let italian = Locale(identifier: "it_IT")
    private var context: NSManagedObjectContext { PersistenceController.preview.viewContext }

    private func household() throws -> Household {
        try #require(try context.currentHousehold())
    }

    private func rule(named name: String) throws -> RecurringRule {
        try #require((try household().recurringRules as? Set<RecurringRule>)?.first { $0.name == name })
    }

    /// A valid repeating draft: monthly "Palestra" of € 35, dated `date`.
    private func draft(on day: Date, repeating frequency: RecurrenceFrequency? = .monthly) throws -> MovementDraft {
        var draft = MovementDraft(household: try household(), now: day, calendar: rome)
        draft.note = "Palestra"
        draft.amountText = "35"
        draft.category = .svago
        draft.repeatFrequency = frequency
        return draft
    }

    private let now = date(2026, 11, 28, hour: 15)

    // MARK: Draft state

    @Test func aNewDraftDoesNotRepeat() throws {
        let draft = MovementDraft(household: try household(), now: now, calendar: rome)
        #expect(!draft.isRepeating)
        #expect(draft.schedule(calendar: rome) == nil)
        #expect(draft.repeatInterval == 1)
        #expect(!draft.hasEndDate)
    }

    @Test func theScheduleFollowsTheDateAndTheRepeatFields() throws {
        var draft = try draft(on: date(2026, 12, 31, hour: 18))
        draft.repeatInterval = 3
        #expect(draft.schedule(calendar: rome) == RecurrenceSchedule(frequency: .monthly, interval: 3, dayOfMonth: 31))
    }

    @Test func aTransferCannotRepeat() throws {
        var draft = try draft(on: now)
        draft.kind = .transfer
        #expect(draft.repeatFrequency == nil) // switching to a transfer clears the repetition
        draft.repeatFrequency = .monthly
        draft.destinationAccount = try household().sortedAccounts.first { $0 != draft.account }
        #expect(throws: MovementDraft.ValidationError.transfersCannotRepeat) { try draft.validated(locale: italian, calendar: rome) }
    }

    @Test func theEndDateCannotComeBeforeTheDate() throws {
        var draft = try draft(on: date(2026, 11, 28))
        draft.hasEndDate = true
        draft.endDate = date(2026, 11, 1)
        #expect(throws: MovementDraft.ValidationError.endBeforeStart) { try draft.validated(locale: italian, calendar: rome) }
        draft.endDate = date(2026, 11, 28) // the same day is fine
        #expect(throws: Never.self) { try draft.validated(locale: italian, calendar: rome) }

        // An end date means nothing for a one-off movement.
        draft.repeatFrequency = nil
        draft.endDate = date(2020, 1, 1)
        #expect(throws: Never.self) { try draft.validated(locale: italian, calendar: rome) }
    }

    // MARK: How it ends

    @Test func anEndGivenAsACountSavesTheDateOfTheLastPayment() throws {
        defer { context.rollback() }
        var draft = try draft(on: date(2026, 12, 5))
        draft.setEnd(.afterPayments, calendar: rome)
        draft.paymentCount = 3

        let committed = try draft.commit(.newItem, in: try household(), context: context, locale: italian, now: now, calendar: rome)

        // Dec 5 is the first, then Jan 5, then Feb 5: only the DATE is saved.
        #expect(committed.rule?.nextDueDate == date(2026, 12, 5))
        #expect(committed.rule?.endDate == date(2027, 2, 5))
    }

    @Test func aCountOfOneIsASinglePayment() throws {
        // The last installment of a purchase: one payment, with its reminder and its automatic booking.
        defer { context.rollback() }
        var draft = try draft(on: date(2026, 12, 5))
        draft.setEnd(.afterPayments, calendar: rome)
        draft.paymentCount = 1

        let committed = try draft.commit(.newItem, in: try household(), context: context, locale: italian, now: now, calendar: rome)
        #expect(committed.rule?.endDate == date(2026, 12, 5))
        #expect(committed.rule?.isFinished == false) // not paid yet

        // On the day it is written down by itself and the rule is over.
        let rule = try #require(committed.rule)
        let booked = try RecurrenceBooking.bookDueAutomatically(in: context, now: date(2026, 12, 5, hour: 9), calendar: rome)
        #expect(booked.contains { $0.recurringRule == rule })
        #expect(rule.isFinished)
    }

    @Test func switchingBetweenADateAndACountKeepsTheMeaning() throws {
        var draft = try draft(on: date(2026, 11, 28))
        draft.setEnd(.onDate, calendar: rome)
        draft.endDate = date(2027, 1, 28)
        #expect(draft.paymentsUntilEnd(calendar: rome) == 3) // Nov 28, Dec 28, Jan 28

        draft.setEnd(.afterPayments, calendar: rome)
        #expect(draft.endChoice == .afterPayments)
        #expect(draft.paymentCount == 3)
        #expect(draft.lastPaymentDate(calendar: rome) == date(2027, 1, 28))

        draft.paymentCount = 5
        draft.setEnd(.onDate, calendar: rome)
        #expect(draft.endDate == date(2027, 3, 28))

        draft.setEnd(.never, calendar: rome)
        #expect(draft.resolvedEndDate(calendar: rome) == nil)
    }

    @Test func aCountNeverFailsValidationAndAClampedCountStillWorks() throws {
        var draft = try draft(on: date(2026, 11, 28))
        draft.setEnd(.afterPayments, calendar: rome)
        // The stepper keeps it at 1 or more, but the maths survives anything.
        draft.paymentCount = 0
        #expect(draft.lastPaymentDate(calendar: rome) == date(2026, 11, 28))
        draft.paymentCount = 1_000_000
        #expect(draft.lastPaymentDate(calendar: rome) != nil)
        #expect(throws: Never.self) { try draft.validated(locale: italian, calendar: rome) }
    }

    @Test func editingARuleThatEndsOnAPaymentShowsHowManyAreLeft() throws {
        defer { context.rollback() }
        let rent = try rule(named: "Affitto")
        let next = try #require(rent.nextDueDate)

        rent.endDate = rent.schedule.dateOfPayment(4, from: next, calendar: rome)
        var draft = MovementDraft(rule: rent, locale: italian, calendar: rome)
        #expect(draft.endChoice == .afterPayments)
        #expect(draft.paymentCount == 4)

        // An end that is not one of the payments stays a date.
        rent.endDate = rent.schedule.dateOfPayment(4, from: next, calendar: rome).addingTimeInterval(3 * 86_400)
        draft = MovementDraft(rule: rent, locale: italian, calendar: rome)
        #expect(draft.endChoice == .onDate)
    }

    @Test func aRuleIsNamedAfterTheNoteThenTheSubcategoryThenTheCategory() throws {
        var draft = try draft(on: now)
        #expect(draft.ruleName() == "Palestra")

        draft.note = "  "
        draft.subcategory = .new("Sport")
        #expect(draft.ruleName() == "Sport")

        draft.subcategory = .none
        #expect(draft.ruleName() == String(localized: CategoryCode.svago.title))
    }

    // MARK: Creating

    @Test func aFutureDateOnlySchedulesTheRule() throws {
        defer { context.rollback() }
        let household = try household()
        let movementsBefore = household.movements?.count ?? 0
        let draft = try draft(on: date(2026, 12, 31, hour: 18))

        let committed = try draft.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)

        #expect(committed.movement == nil)
        #expect(household.movements?.count == movementsBefore) // nothing written down yet
        let rule = try #require(committed.rule)
        #expect(rule.name == "Palestra")
        #expect(rule.kind == .expense)
        #expect(rule.amountCents == 3_500)
        #expect(rule.category == .svago)
        #expect(rule.frequency == .monthly)
        #expect(rule.dayOfMonth == 31)
        #expect(rule.nextDueDate == date(2026, 12, 31)) // the start of the day
        #expect(rule.endDate == nil)
        #expect(rule.household == household)
    }

    @Test func aDateOfTodayWritesTheFirstPaymentAndMovesTheRuleOn() throws {
        defer { context.rollback() }
        let household = try household()
        let movementsBefore = household.movements?.count ?? 0
        var draft = try draft(on: date(2026, 11, 28, hour: 10))
        draft.subcategory = .new("Sport")

        let committed = try draft.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)

        let movement = try #require(committed.movement)
        let rule = try #require(committed.rule)
        #expect(household.movements?.count == movementsBefore + 1)
        #expect(movement.date == date(2026, 11, 28))
        #expect(movement.amountCents == 3_500)
        #expect(movement.note == "Palestra")
        #expect(movement.recurringRule == rule)
        #expect(movement.subcategory?.name == "Sport")
        #expect(movement.author == draft.author)
        // The rule now waits for the next payment.
        #expect(rule.nextDueDate == date(2026, 12, 28))
        #expect(rule.subcategory?.name == "Sport")
    }

    @Test func aPastDateAlsoWritesOnlyTheFirstPayment() throws {
        defer { context.rollback() }
        let household = try household()
        let movementsBefore = household.movements?.count ?? 0
        let draft = try draft(on: date(2026, 8, 28))

        let committed = try draft.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)

        #expect(household.movements?.count == movementsBefore + 1)
        // Three more payments are late: they show up as "da registrare", one answer at a time.
        #expect(committed.rule?.nextDueDate == date(2026, 9, 28))
        #expect(committed.rule?.isDue(on: now, calendar: rome) == true)
    }

    @Test func aRuleThatEndsRightAfterTheFirstPaymentIsFinished() throws {
        defer { context.rollback() }
        var draft = try draft(on: date(2026, 11, 28))
        draft.hasEndDate = true
        draft.endDate = date(2026, 11, 28)

        let committed = try draft.commit(.newItem, in: try household(), context: context, locale: italian, now: now, calendar: rome)
        #expect(committed.movement != nil)
        #expect(committed.rule?.isFinished == true)
    }

    @Test func nothingIsCreatedWhenTheValuesAreNotValid() throws {
        defer { context.rollback() }
        let household = try household()
        let rulesBefore = household.recurringRules?.count ?? 0
        let movementsBefore = household.movements?.count ?? 0
        var draft = try draft(on: now)
        draft.amountText = "0"

        #expect(throws: MovementDraft.ValidationError.invalidAmount) {
            try draft.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)
        }
        #expect(household.recurringRules?.count == rulesBefore)
        #expect(household.movements?.count == movementsBefore)
    }

    @Test func withoutRepeatingItStaysAnOrdinaryMovement() throws {
        defer { context.rollback() }
        let household = try household()
        let rulesBefore = household.recurringRules?.count ?? 0
        let draft = try draft(on: now, repeating: nil)

        let committed = try draft.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)

        #expect(committed.rule == nil)
        #expect(committed.movement?.recurringRule == nil)
        #expect(household.recurringRules?.count == rulesBefore)
    }

    // MARK: Editing

    @Test func editingARuleLoadsItAndRewritesIt() throws {
        defer { context.rollback() }
        let household = try household()
        let rent = try rule(named: "Affitto")

        var draft = MovementDraft(rule: rent, locale: italian, calendar: rome)
        #expect(draft.note == "Affitto")
        #expect(draft.amountText == "780")
        #expect(draft.category == .casa)
        #expect(draft.repeatFrequency == .monthly)
        #expect(draft.repeatInterval == 1)
        #expect(draft.date == rent.nextDueDate)
        #expect(!draft.hasEndDate)

        draft.amountText = "800"
        draft.repeatInterval = 2
        draft.note = "Affitto casa"
        let committed = try draft.commit(.rule(rent), in: household, context: context, locale: italian, now: now, calendar: rome)

        #expect(committed.movement == nil) // editing never writes a payment
        #expect(rent.amountCents == 80_000)
        #expect(rent.name == "Affitto casa")
        #expect(rent.schedule == RecurrenceSchedule(frequency: .monthly, interval: 2, dayOfMonth: Int(rent.dayOfMonth)))
    }

    @Test func aFinishedRuleReopensFromItsEndDate() throws {
        defer { context.rollback() }
        let rent = try rule(named: "Affitto")
        rent.endDate = date(2026, 12, 1)
        rent.nextDueDate = nil

        let draft = MovementDraft(rule: rent, now: date(2027, 6, 1), locale: italian, calendar: rome)
        #expect(draft.date == date(2026, 12, 1))
        #expect(draft.hasEndDate)
    }

    @Test func editingAMovementNeverTurnsItIntoARule() throws {
        defer { context.rollback() }
        let household = try household()
        let rulesBefore = household.recurringRules?.count ?? 0
        let pizza = try #require((household.movements as? Set<Movement>)?.first { $0.note == "Pizzeria" })

        var draft = MovementDraft(movement: pizza, locale: italian, calendar: rome)
        #expect(!draft.isRepeating)
        draft.amountText = "52"
        try draft.commit(.movement(pizza), in: household, context: context, locale: italian, now: now, calendar: rome)

        #expect(pizza.amountCents == 5_200)
        #expect(household.recurringRules?.count == rulesBefore)
    }

    @Test func theSubcategoryTravelsWithTheRule() throws {
        defer { context.rollback() }
        let household = try household()
        let restaurant = try #require(household.subcategory(named: "Ristorante", in: .cibo))
        var draft = try draft(on: date(2027, 1, 10))
        draft.category = .cibo
        draft.subcategory = .existing(restaurant)

        let rule = try #require(try draft.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome).rule)
        #expect(rule.subcategory == restaurant)

        // Later, booking the rule gives the movement the same subcategory.
        let movement = try RecurrenceBooking.book(rule, in: context, calendar: rome)
        #expect(movement.subcategory == restaurant)

        // And the draft of that rule shows it again.
        #expect(MovementDraft(rule: rule, locale: italian, calendar: rome).subcategory == .existing(restaurant))
    }
}

@MainActor
struct ReminderCoordinatorTests {
    private let italian = Locale(identifier: "it_IT")
    private var context: NSManagedObjectContext { PersistenceController.preview.viewContext }

    private func coordinator(center: FakeNotificationCenter, defaults: UserDefaults) -> ReminderCoordinator {
        ReminderCoordinator(context: context, center: center, defaults: defaults, calendar: rome, locale: italian)
    }

    private func isolatedDefaults() throws -> (UserDefaults, String) {
        let suite = "billy.tests.coordinator.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test func plansExpenseRemindersAndPayDayNotificationsForIncomes() async throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeNotificationCenter()

        await coordinator(center: center, defaults: defaults).replanNow()

        // Expenses: "Billy", some days before, no actions.
        let expenses = center.scheduled.filter { $0.categoryIdentifier == nil }
        #expect(expenses.contains { $0.body.contains("Affitto") })
        #expect(expenses.contains { $0.body.contains("Netflix") })
        #expect(!expenses.contains { $0.body.contains("Stipendio") }) // an income is not a deadline to pay
        #expect(expenses.allSatisfy { $0.title == "Billy" })

        // The sample salary waits for the user (it does not book itself): pay day and the day after, with actions.
        let payDays = center.scheduled.filter { $0.categoryIdentifier == PayDayAction.categoryIdentifier }
        #expect(payDays.contains { $0.title == "È giorno di paga" && $0.body.contains("Stipendio") })
        #expect(payDays.contains { $0.title == "Ieri era giorno di paga" && $0.body.contains("Stipendio") })
        #expect(payDays.allSatisfy { !($0.userInfo[PayDayAction.ruleIDKey] ?? "").isEmpty }) // which rule to answer for

        // Nothing else, and everything is still to come and belongs to Billy.
        #expect(center.scheduled.count == expenses.count + payDays.count)
        #expect(center.scheduled.allSatisfy { $0.identifier.hasPrefix(ReminderPlanner.identifierPrefix) })
        #expect(center.scheduled.allSatisfy { $0.fireDate > .now })
    }

    @Test func planningTwiceDoesNotDuplicateAnything() async throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeNotificationCenter()
        let coordinator = coordinator(center: center, defaults: defaults)

        await coordinator.replanNow()
        let first = center.pending.sorted()
        await coordinator.replanNow()

        #expect(center.pending.sorted() == first)
        #expect(Set(center.pending).count == center.pending.count)
    }

    @Test func turningRemindersOffRemovesTheOnesAlreadyScheduled() async throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeNotificationCenter(pending: ["billy.reminder.old.20261101", "somebody.else"])
        defaults.set(false, forKey: ReminderSettings.enabledKey)

        await coordinator(center: center, defaults: defaults).replanNow()

        #expect(center.scheduled.isEmpty)
        #expect(center.pending == ["somebody.else"])
    }

    @Test func theChosenLeadTimeIsUsed() async throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeNotificationCenter()
        defaults.set(1, forKey: ReminderSettings.leadDaysKey)

        await coordinator(center: center, defaults: defaults).replanNow()

        // The lead time is for expenses: pay-day notifications are always on the day itself.
        let expenses = center.scheduled.filter { $0.categoryIdentifier == nil }
        #expect(!expenses.isEmpty)
        #expect(expenses.allSatisfy { $0.body.contains("domani") })
    }

    @Test func theChosenTimeIsUsedForExpensesAndPayDay() async throws {
        let (defaults, suite) = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = FakeNotificationCenter()
        defaults.set(18 * 60 + 30, forKey: ReminderSettings.timeKey)

        await coordinator(center: center, defaults: defaults).replanNow()

        #expect(center.scheduled.contains { $0.categoryIdentifier == nil })
        #expect(center.scheduled.contains { $0.categoryIdentifier == PayDayAction.categoryIdentifier })
        #expect(center.scheduled.allSatisfy {
            rome.component(.hour, from: $0.fireDate) == 18 && rome.component(.minute, from: $0.fireDate) == 30
        })
    }
}

/// The explicit choice "Registra in automatico alla scadenza". Like the other tests on the sample store, they
/// never save (except the coordinator one, which cleans up after itself) and `rollback()` at the end.
@MainActor
struct AutomaticBookingTests {
    private let italian = Locale(identifier: "it_IT")
    private let now = date(2026, 11, 28, hour: 15)
    private var context: NSManagedObjectContext { PersistenceController.preview.viewContext }

    private func household() throws -> Household {
        try #require(try context.currentHousehold())
    }

    /// A monthly rule of € 10 on the first liquid account, due on `due`.
    private func makeRule(_ name: String, auto: Bool, due: Date, end: Date? = nil, withAccount: Bool = true) throws -> RecurringRule {
        let household = try household()
        let rule = RecurringRule(context: context)
        rule.name = name
        rule.kind = .expense
        rule.amountCents = 1_000
        rule.category = .abbonamenti
        rule.frequency = .monthly
        rule.interval = 1
        rule.dayOfMonth = Int16(rome.component(.day, from: due))
        rule.nextDueDate = due
        rule.endDate = end
        rule.autoBook = auto
        rule.account = withAccount ? household.sortedAccounts.first { !$0.isSavings } : nil
        rule.household = household
        return rule
    }

    private func movements(of rule: RecurringRule) -> [Movement] {
        ((rule.movements as? Set<Movement>) ?? []).sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    // MARK: The choice

    @Test func existingRulesStayManualAndNewOnesStartAutomatic() throws {
        let rent = try #require((try household().recurringRules as? Set<RecurringRule>)?.first { $0.name == "Affitto" })
        #expect(!rent.autoBook) // the model default: nothing changes for rules made before the choice existed

        let draft = MovementDraft(household: try household(), now: now, calendar: rome)
        #expect(draft.autoBook)
    }

    @Test func theChoiceIsSavedAndLoadedBack() throws {
        defer { context.rollback() }
        let household = try household()
        var draft = MovementDraft(household: household, now: date(2027, 1, 10), calendar: rome)
        draft.amountText = "10"
        draft.repeatFrequency = .monthly
        draft.autoBook = false

        let rule = try #require(try draft.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome).rule)
        #expect(!rule.autoBook)
        #expect(!MovementDraft(rule: rule, locale: italian, calendar: rome).autoBook)

        rule.autoBook = true
        #expect(MovementDraft(rule: rule, locale: italian, calendar: rome).autoBook)
    }

    // MARK: The engine

    @Test func manualRulesAreNeverBookedByThemselves() throws {
        defer { context.rollback() }
        let rule = try makeRule("Manuale", auto: false, due: date(2026, 10, 28))

        let booked = try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome)

        #expect(booked.isEmpty)
        #expect(movements(of: rule).isEmpty)
        #expect(rule.nextDueDate == date(2026, 10, 28)) // untouched: it waits for the user
    }

    @Test func anAutomaticRuleWritesTheDuePaymentAndMovesOn() throws {
        defer { context.rollback() }
        let rule = try makeRule("Automatica", auto: true, due: date(2026, 11, 28))

        let booked = try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome)

        #expect(booked.count == 1)
        #expect(booked.first?.date == date(2026, 11, 28))
        #expect(booked.first?.amountCents == 1_000)
        #expect(booked.first?.recurringRule == rule)
        #expect(rule.nextDueDate == date(2026, 12, 28))
    }

    @Test func aFuturePaymentIsLeftAlone() throws {
        defer { context.rollback() }
        let rule = try makeRule("Futura", auto: true, due: date(2026, 11, 29))
        #expect(try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome).isEmpty)
        #expect(rule.nextDueDate == date(2026, 11, 29))
    }

    @Test func missedPaymentsAreAllCaughtUpWithTheirOwnDates() throws {
        defer { context.rollback() }
        let rule = try makeRule("Persa", auto: true, due: date(2026, 8, 28))

        try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome)

        #expect(movements(of: rule).map(\.date) == [date(2026, 8, 28), date(2026, 9, 28), date(2026, 10, 28), date(2026, 11, 28)])
        #expect(rule.nextDueDate == date(2026, 12, 28))
    }

    @Test func theEndDateStopsTheCatchUp() throws {
        defer { context.rollback() }
        let rule = try makeRule("Finita", auto: true, due: date(2026, 9, 28), end: date(2026, 10, 28))

        try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome)

        #expect(movements(of: rule).map(\.date) == [date(2026, 9, 28), date(2026, 10, 28)])
        #expect(rule.isFinished)
    }

    @Test func aPaymentAlreadyWrittenIsNotWrittenTwice() throws {
        defer { context.rollback() }
        let household = try household()
        let rule = try makeRule("Gia scritta", auto: true, due: date(2026, 11, 28))

        // Another device (or the user) already wrote this payment down.
        let existing = Movement(context: context)
        existing.kind = .expense
        existing.amountCents = 1_000
        existing.date = date(2026, 11, 28, hour: 9)
        existing.account = rule.account
        existing.household = household
        existing.recurringRule = rule

        let booked = try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome)

        #expect(booked.isEmpty)
        #expect(movements(of: rule).count == 1)
        #expect(rule.nextDueDate == date(2026, 12, 28)) // it still moves on

        // And running it again changes nothing.
        #expect(try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome).isEmpty)
        #expect(movements(of: rule).count == 1)
    }

    @Test func aRuleThatCannotBeBookedIsLeftForTheUser() throws {
        defer { context.rollback() }
        let broken = try makeRule("Senza conto", auto: true, due: date(2026, 10, 28), withAccount: false)
        let fine = try makeRule("Con conto", auto: true, due: date(2026, 11, 28))

        let booked = try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome)

        #expect(broken.nextDueDate == date(2026, 10, 28)) // stays due, waiting for the user
        #expect(booked.count == 1) // the other one is not blocked by it
        #expect(fine.nextDueDate == date(2026, 12, 28))
    }

    @Test func theCatchUpHasALimit() throws {
        defer { context.rollback() }
        let weekly = try makeRule("Settimanale", auto: true, due: date(2020, 1, 1))
        weekly.frequency = .weekly

        let booked = try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome, limitPerRule: 5)
        #expect(booked.count == 5)
    }

    // MARK: The coordinator and the Home

    @Test func theCoordinatorBooksDuePaymentsAndSavesThem() throws {
        let household = try household()
        let movementsBefore = household.movements?.count ?? 0
        let rule = try makeRule("Coordinatore", auto: true, due: rome.startOfDay(for: .now))
        let suite = "billy.tests.auto.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let coordinator = ReminderCoordinator(context: context, center: FakeNotificationCenter(), defaults: defaults, calendar: rome, locale: italian)
        coordinator.bookDuePayments() // synchronous: no other test can run in the middle of it

        let booked = movements(of: rule)
        #expect(booked.count == 1)
        #expect(household.movements?.count == movementsBefore + 1)
        #expect(!context.hasChanges) // it saved
        #expect(rule.nextDueDate != nil && rule.nextDueDate! > rome.startOfDay(for: .now))

        // Leave the sample store as it was (this one really saved).
        booked.forEach(context.delete)
        context.delete(rule)
        try context.save()
        #expect(household.movements?.count == movementsBefore)
    }

    @Test func aLateManualPaymentShowsOnTheHomeAsNegativeDays() throws {
        defer { context.rollback() }
        let household = try household()
        let rent = try #require((household.recurringRules as? Set<RecurringRule>)?.first { $0.name == "Affitto" })
        let today = Calendar.current.startOfDay(for: .now)
        rent.nextDueDate = Calendar.current.date(byAdding: .day, value: -2, to: today)

        let nextDue = try #require(HomeSnapshot(household: household).nextDue)
        #expect(nextDue.name == "Affitto")
        #expect(nextDue.daysUntil == -2)
    }
}

/// How many payments fall up to a date, and on which date the nth one falls.
struct PaymentCountTests {
    private let monthly = RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 28)

    @Test func countsFromTheStartThroughTheEndBothIncluded() {
        #expect(monthly.paymentCount(from: date(2026, 11, 28), through: date(2027, 1, 28), calendar: rome) == 3)
        #expect(monthly.paymentCount(from: date(2026, 11, 28), through: date(2027, 1, 27), calendar: rome) == 2)
        #expect(monthly.paymentCount(from: date(2026, 11, 28), through: date(2026, 11, 28), calendar: rome) == 1)
        #expect(monthly.paymentCount(from: date(2026, 11, 28), through: date(2026, 11, 27), calendar: rome) == 0)
    }

    @Test func theTimeOfDayOfTheEndDoesNotMatter() {
        #expect(monthly.paymentCount(from: date(2026, 11, 28), through: date(2027, 1, 28, hour: 23), calendar: rome) == 3)
    }

    @Test func theNthPaymentFallsWhereTheScheduleSays() {
        #expect(monthly.dateOfPayment(1, from: date(2026, 11, 28), calendar: rome) == date(2026, 11, 28))
        #expect(monthly.dateOfPayment(3, from: date(2026, 11, 28), calendar: rome) == date(2027, 1, 28))
        // Never before the start, whatever number is asked.
        #expect(monthly.dateOfPayment(0, from: date(2026, 11, 28), calendar: rome) == date(2026, 11, 28))
        #expect(monthly.dateOfPayment(-4, from: date(2026, 11, 28), calendar: rome) == date(2026, 11, 28))

        let weekly = RecurrenceSchedule(frequency: .weekly, interval: 2, dayOfMonth: 1)
        #expect(weekly.dateOfPayment(3, from: date(2026, 11, 28), calendar: rome) == date(2026, 12, 26))
    }

    @Test func theEndOfMonthStillComesBackAfterAShortMonth() {
        let thirtyFirst = RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: 31)
        #expect(thirtyFirst.dateOfPayment(2, from: date(2027, 1, 31), calendar: rome) == date(2027, 2, 28))
        #expect(thirtyFirst.dateOfPayment(3, from: date(2027, 1, 31), calendar: rome) == date(2027, 3, 31))
        #expect(thirtyFirst.paymentCount(from: date(2027, 1, 31), through: date(2027, 3, 31), calendar: rome) == 3)
    }

    @Test func countingAndDatingAreInverse() {
        for number in 1...24 {
            let last = monthly.dateOfPayment(number, from: date(2026, 11, 28), calendar: rome)
            #expect(monthly.paymentCount(from: date(2026, 11, 28), through: last, calendar: rome) == number)
        }
    }

    @Test func aHugeNumberIsCappedInsteadOfLooping() {
        let last = monthly.dateOfPayment(Int.max, from: date(2026, 11, 28), calendar: rome)
        #expect(monthly.paymentCount(from: date(2026, 11, 28), through: last, calendar: rome) == RecurrenceSchedule.maxPayments)
    }
}

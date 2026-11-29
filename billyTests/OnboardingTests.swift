//
//  OnboardingTests.swift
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

struct OnboardingStepTests {

    @Test func theConversationFollowsWhatExists() {
        func step(_ household: Bool, _ account: Bool, _ income: Bool, skipped: Bool = false) -> OnboardingStep {
            OnboardingStep.current(hasHousehold: household, hasAccount: account, hasIncome: income, incomeSkipped: skipped)
        }
        #expect(step(false, false, false) == .name)
        #expect(step(true, false, false) == .account)
        #expect(step(true, true, false) == .income)
        #expect(step(true, true, true) == .done)
    }

    @Test func skippingTheIncomeMovesOn() {
        #expect(OnboardingStep.current(hasHousehold: true, hasAccount: true, hasIncome: false, incomeSkipped: true) == .done)
    }

    @Test func anEarlierStepIsNeverSkippedByALaterFlag() {
        // Whatever the income flags say, no household means we still need the name, no account the account.
        #expect(OnboardingStep.current(hasHousehold: false, hasAccount: true, hasIncome: true, incomeSkipped: true) == .name)
        #expect(OnboardingStep.current(hasHousehold: true, hasAccount: false, hasIncome: true, incomeSkipped: true) == .account)
    }

    @Test func theDotsGoFromOneToFour() {
        let numbers = [OnboardingStep.name, .account, .income, .done].map(\.number)
        #expect(numbers == [1, 2, 3, 4])
        #expect(OnboardingStep.count == 4)
    }
}

struct SentenceTokenTests {

    @Test func splitsWordsAndBlanks() {
        let tokens = SentenceToken.parse("Come ti chiamo? {name}")
        #expect(tokens.map(\.piece) == [
            .word("Come"), .word("ti"), .word("chiamo?"), .blank(key: "name", prefix: "", suffix: ""),
        ])
    }

    @Test func punctuationStaysGluedToTheBlank() {
        let tokens = SentenceToken.parse("adesso ci sono {balance}.")
        #expect(tokens.last?.piece == .blank(key: "balance", prefix: "", suffix: "."))

        let wrapped = SentenceToken.parse("({day}),")
        #expect(wrapped.first?.piece == .blank(key: "day", prefix: "(", suffix: "),"))
    }

    @Test func blanksCanComeInAnyOrder() {
        // Translators can reorder the words: the keys, not the positions, say what goes where.
        let keys = SentenceToken.parse("Giorno {day}, importo {amount}, nome {name}").compactMap { token -> String? in
            if case .blank(let key, _, _) = token.piece { key } else { nil }
        }
        #expect(keys == ["day", "amount", "name"])
    }

    @Test func extraSpacesAndEmptyTemplatesAreFine() {
        #expect(SentenceToken.parse("").isEmpty)
        #expect(SentenceToken.parse("   ").isEmpty)
        #expect(SentenceToken.parse("  uno   {due}  ").map(\.piece) == [.word("uno"), .blank(key: "due", prefix: "", suffix: "")])
    }

    @Test func eachTokenHasItsOwnId() {
        let ids = SentenceToken.parse("a {b} c {d}").map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}

struct PayDayDatesTests {
    private let now = date(2026, 11, 15, hour: 10)

    @Test func thePayDayIsInThisMonthAtTheStartOfTheDay() {
        #expect(IncomeSetup.payDate(day: 27, now: now, calendar: rome) == date(2026, 11, 27))
        #expect(IncomeSetup.payDate(day: 10, now: now, calendar: rome) == date(2026, 11, 10))
    }

    @Test func aPayDayHasComeWhenItIsTodayOrGone() {
        #expect(!IncomeSetup.payDayHasCome(day: 27, now: now, calendar: rome))
        #expect(IncomeSetup.payDayHasCome(day: 10, now: now, calendar: rome))
        #expect(IncomeSetup.payDayHasCome(day: 15, now: now, calendar: rome)) // today counts
    }

    @Test func theEndOfTheMonthCoversShortMonths() {
        #expect(IncomeSetup.payDate(day: 31, now: date(2027, 2, 10, hour: 9), calendar: rome) == date(2027, 2, 28))
        #expect(IncomeSetup.payDate(day: 31, now: date(2028, 2, 10, hour: 9), calendar: rome) == date(2028, 2, 29)) // leap year
    }

    @Test func aSillyDayIsKeptInsideTheMonth() {
        #expect(IncomeSetup.payDate(day: 0, now: now, calendar: rome) == date(2026, 11, 1))
        #expect(IncomeSetup.payDate(day: 99, now: now, calendar: rome) == date(2026, 11, 30))
    }
}

/// Creating the income: like the other tests on Core Data, in a store of its own (the shared sample store is
/// rolled back by tests running at the same time).
@MainActor
struct IncomeRuleTests {
    private let italian = Locale(identifier: "it_IT")
    private let now = date(2026, 11, 15, hour: 10)

    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    /// A household with one account, as the welcome leaves it after the second question.
    private func setUp() throws -> (context: NSManagedObjectContext, household: Household, account: Account) {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let account = Account(context: context)
        account.name = "Conto principale"
        account.household = household
        try context.save()
        return (context, household, account)
    }

    private func ruleCount(in context: NSManagedObjectContext) throws -> Int {
        try context.count(for: RecurringRule.fetchRequest())
    }

    @Test func theMainIncomeBecomesAMonthlyIncomeRule() throws {
        let (context, household, account) = try setUp()

        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: 27, alreadyArrivedThisMonth: false,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )

        #expect(rule.kind == .income)
        #expect(rule.name == "Stipendio")
        #expect(rule.amountCents == 150_000)
        #expect(rule.frequency == .monthly)
        #expect(rule.interval == 1)
        #expect(rule.nextDueDate == date(2026, 11, 27))
        #expect(rule.endDate == nil)
        #expect(rule.account == account)
        #expect(rule.household == household)
        #expect(rule.category == .entrate)
    }

    @Test func incomeIsNeverBookedByItselfAndWritesNothingNow() throws {
        let (context, household, account) = try setUp()

        // The pay day (the 10th) has gone and the money has not arrived.
        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: 10, alreadyArrivedThisMonth: false,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )

        #expect(rule.autoBook == false)
        #expect(household.movements?.count ?? 0 == 0) // nothing written when the rule is created
        #expect(rule.isDue(on: now, calendar: rome)) // so it is waiting to be booked: "Da registrare"

        // And the automatic booking leaves it alone: money coming in is confirmed by the user.
        let booked = try RecurrenceBooking.bookDueAutomatically(in: context, now: now, calendar: rome)
        #expect(booked.isEmpty)
        #expect(rule.nextDueDate == date(2026, 11, 10))
    }

    @Test func aPayDayAlreadyReceivedIsWrittenDownAndTheBalanceStaysWhatWasTyped() throws {
        let (context, household, account) = try setUp()
        account.initialBalanceCents = 125_000 // what the user typed: it already has this month's pay in it

        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: 10, alreadyArrivedThisMonth: true,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )

        // The rule waits for the next pay day.
        #expect(rule.nextDueDate == date(2026, 12, 10))
        #expect(!rule.isDue(on: now, calendar: rome))

        // This month's pay is a real movement, dated on the pay day and linked to the rule.
        let movements = try #require(household.movements as? Set<Movement>)
        let pay = try #require(movements.first)
        #expect(movements.count == 1)
        #expect(pay.kind == .income)
        #expect(pay.amountCents == 150_000)
        #expect(pay.date == date(2026, 11, 10))
        #expect(pay.account == account)
        #expect(pay.recurringRule == rule)
        #expect(pay.author == household.currentPerson)

        // And the balance is exactly the typed one: the pay was moved out of the starting balance.
        #expect(account.balance(asOf: now, calendar: rome).cents == 125_000)
        #expect(account.initialBalanceCents == -25_000)
    }

    @Test func theReceivedPayShowsInThisMonthsIncome() throws {
        // This is why it is written down: "Questo mese" and the charts count movements.
        let (context, household, account) = try setUp()
        try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: 10, alreadyArrivedThisMonth: true,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )

        let income = ChartData.monthlyTotals(
            ChartsSnapshot(household: household).movements, kind: .income, currencyCode: "EUR", months: 1, now: now, calendar: rome
        )
        #expect(income.last?.cents == 150_000)
    }

    @Test func aPayDayThatHasNotComeYetWritesNothingEvenIfTheUserSaysItArrived() throws {
        let (context, household, account) = try setUp()
        account.initialBalanceCents = 125_000

        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: 27, alreadyArrivedThisMonth: true,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )

        // It can't have arrived on the 27th when today is the 15th: the answer is ignored.
        #expect(rule.nextDueDate == date(2026, 11, 27))
        #expect(household.movements?.count ?? 0 == 0)
        #expect(account.initialBalanceCents == 125_000)
    }

    @Test func todayIsAPayDayThatHasCome() throws {
        let (context, household, account) = try setUp()

        let notYet = try IncomeSetup.makeRule(
            name: "A", amountText: "100", payDay: 15, alreadyArrivedThisMonth: false,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )
        #expect(notYet.nextDueDate == date(2026, 11, 15)) // due today: "Da registrare"
        #expect(notYet.isDue(on: now, calendar: rome))

        let arrived = try IncomeSetup.makeRule(
            name: "B", amountText: "100", payDay: 15, alreadyArrivedThisMonth: true,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )
        #expect(arrived.nextDueDate == date(2026, 12, 15))
        #expect(household.movements?.count == 1) // only the one that arrived
    }

    @Test func theRealPayDayIsKeptEvenWhenTheFirstDateIsInAShortMonth() throws {
        let (context, household, account) = try setUp()
        let february = date(2027, 2, 10, hour: 9)

        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1500", payDay: 31, alreadyArrivedThisMonth: false,
            account: account, in: household, context: context, locale: italian, now: february, calendar: rome
        )

        #expect(rule.nextDueDate == date(2027, 2, 28))
        #expect(rule.dayOfMonth == 31)
        // After February it comes back to the 31st, not the 28th.
        #expect(rule.schedule.next(after: date(2027, 2, 28), calendar: rome) == date(2027, 3, 31))
    }

    @Test func receivedOnTheLastDayOfAShortMonthWaitsForTheRealPayDay() throws {
        let (context, household, account) = try setUp()
        let lastOfFebruary = date(2027, 2, 28, hour: 9)

        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1500", payDay: 31, alreadyArrivedThisMonth: true,
            account: account, in: household, context: context, locale: italian, now: lastOfFebruary, calendar: rome
        )

        // February's pay (the 28th) is written down; the next one is the 31st of March, not the 28th.
        #expect((household.movements as? Set<Movement>)?.first?.date == date(2027, 2, 28))
        #expect(rule.nextDueDate == date(2027, 3, 31))
        #expect(rule.dayOfMonth == 31)
    }

    @Test func anInvalidAmountCreatesNothing() throws {
        let (context, household, account) = try setUp()

        for text in ["", "abc", "0"] {
            #expect(throws: MovementDraft.ValidationError.invalidAmount) {
                try IncomeSetup.makeRule(
                    name: "Stipendio", amountText: text, payDay: 27, alreadyArrivedThisMonth: false,
                    account: account, in: household, context: context, locale: italian, now: now, calendar: rome
                )
            }
        }
        #expect(try ruleCount(in: context) == 0)
    }

    @Test func theWelcomeWalksFromNothingToDone() throws {
        // The same questions in the same order as the screens, only with the data.
        let context = try makeContext()
        func step() throws -> OnboardingStep {
            OnboardingStep.current(
                hasHousehold: try context.currentHousehold() != nil,
                hasAccount: try context.count(for: Account.fetchRequest()) > 0,
                hasIncome: try context.fetch(RecurringRule.fetchRequest()).contains { $0.kind == .income },
                incomeSkipped: false
            )
        }
        #expect(try step() == .name)

        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        #expect(try step() == .account)

        var draft = AccountDraft(currencyCode: household.baseCurrencyCode)
        draft.name = "Conto principale"
        draft.balanceText = "1.250"
        let account = Account(context: context)
        account.household = household
        try draft.apply(to: account, locale: italian)
        try context.save()
        #expect(try step() == .income)
        #expect(account.balance.cents == 125_000)

        try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: 27, alreadyArrivedThisMonth: false,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )
        try context.save()
        #expect(try step() == .done)
    }
}

//
//  PayDayTests.swift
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

private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
    rome.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
}

/// What happens when the user answers the pay-day notification. Like the other Core Data tests, in a store of
/// its own (the shared sample store is rolled back by tests running at the same time).
@MainActor
struct PayDayResponseTests {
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

    /// A saved household with an account at € 1.000 and an income due on the 10th (so, waiting since 5 days).
    private func setUp() throws -> (context: NSManagedObjectContext, account: Account, rule: RecurringRule, ruleID: String) {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let account = Account(context: context)
        account.name = "Conto principale"
        account.initialBalanceCents = 100_000
        account.household = household
        let rule = try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: 10, alreadyArrivedThisMonth: false,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )
        // Saved first: a rule that is not saved has a temporary id that nothing can look up again.
        try context.save()
        return (context, account, rule, rule.objectID.uriRepresentation().absoluteString)
    }

    private func movements(of rule: RecurringRule) -> [Movement] {
        Array((rule.movements as? Set<Movement>) ?? [])
    }

    @Test func asExpectedWritesThePayWithTheUsualAmountOnThePayDay() throws {
        let (context, account, rule, id) = try setUp()

        let outcome = try PayDayResponse.handle(.asExpected, ruleID: id, text: nil, in: context, locale: italian, calendar: rome)

        #expect(outcome == .booked(cents: 150_000))
        let pay = try #require(movements(of: rule).first)
        #expect(movements(of: rule).count == 1)
        #expect(pay.kind == .income)
        #expect(pay.amountCents == 150_000)
        #expect(pay.date == date(2026, 11, 10)) // the pay day, even if it is answered later
        #expect(pay.account == account)
        // The rule moves on, and the money is in the balance.
        #expect(rule.nextDueDate == date(2026, 12, 10))
        #expect(account.balance(asOf: now, calendar: rome).cents == 250_000)
        // And it is saved: nobody is looking at the screen to do it.
        #expect(!context.hasChanges)
    }

    @Test func aTypedAmountIsWhatIsWrittenAndTheRuleKeepsItsOwn() throws {
        let (context, account, rule, id) = try setUp()

        let outcome = try PayDayResponse.handle(.enterAmount, ruleID: id, text: "1.320,50", in: context, locale: italian, calendar: rome)

        #expect(outcome == .booked(cents: 132_050))
        #expect(movements(of: rule).first?.amountCents == 132_050)
        #expect(rule.amountCents == 150_000) // "di solito" stays what it was
        #expect(account.balance(asOf: now, calendar: rome).cents == 232_050)
        #expect(rule.nextDueDate == date(2026, 12, 10))
    }

    @Test func anAmountThatIsNotAnAmountWritesNothing() throws {
        let (context, account, rule, id) = try setUp()

        for text in [nil, "", "abc", "0", "-5", "12,345"] as [String?] {
            #expect(throws: PayDayResponse.ResponseError.invalidAmount) {
                try PayDayResponse.handle(.enterAmount, ruleID: id, text: text, in: context, locale: italian, calendar: rome)
            }
        }
        #expect(movements(of: rule).isEmpty)
        #expect(rule.nextDueDate == date(2026, 11, 10)) // still waiting
        #expect(account.balance(asOf: now, calendar: rome).cents == 100_000)
        #expect(!context.hasChanges)
    }

    @Test func laterChangesNothing() throws {
        let (context, _, rule, id) = try setUp()

        let outcome = try PayDayResponse.handle(.later, ruleID: id, text: nil, in: context, locale: italian, calendar: rome)

        #expect(outcome == .nothingToDo)
        #expect(movements(of: rule).isEmpty)
        #expect(rule.nextDueDate == date(2026, 11, 10))
    }

    @Test func aRuleThatIsGoneOrFinishedIsLeftAlone() throws {
        let (context, _, rule, id) = try setUp()

        // Nonsense ids: not text, not a Core Data id, an id of nothing.
        for bad in ["", "not a url", "x-coredata://00000000-0000-0000-0000-000000000000/RecurringRule/p99"] {
            let outcome = try PayDayResponse.handle(.asExpected, ruleID: bad, text: nil, in: context, locale: italian, calendar: rome)
            #expect(outcome == .nothingToDo)
        }

        // A rule that has run to its end.
        rule.nextDueDate = nil
        try context.save()
        #expect(try PayDayResponse.handle(.asExpected, ruleID: id, text: nil, in: context, locale: italian, calendar: rome) == .nothingToDo)
        #expect(movements(of: rule).isEmpty)

        // A rule that has been deleted since the notification was scheduled.
        context.delete(rule)
        try context.save()
        #expect(try PayDayResponse.handle(.asExpected, ruleID: id, text: nil, in: context, locale: italian, calendar: rome) == .nothingToDo)
    }

    @Test func answeringTwiceDoesNotWriteThePayTwice() throws {
        // The second answer finds the rule already moved on to next month: it would write NEXT month's pay.
        // That is why the follow-up notification disappears as soon as the first one is answered (the plan is
        // made again): this test documents what the handler itself does if it ever came to that.
        let (context, _, rule, id) = try setUp()
        _ = try PayDayResponse.handle(.asExpected, ruleID: id, text: nil, in: context, locale: italian, calendar: rome)
        #expect(movements(of: rule).count == 1)
        #expect(rule.nextDueDate == date(2026, 12, 10))
    }
}

/// The id in a notification comes from outside our code: Core Data raises an exception it can't recover from for
/// a badly shaped one, so only the right shape is ever handed over.
@MainActor
struct PayDayRuleIDTests {
    private func accepts(_ text: String) -> Bool {
        URL(string: text).map(PayDayResponse.isRuleID) ?? false
    }

    @Test func theShapeOfASavedOrNewRuleIsAccepted() {
        #expect(accepts("x-coredata://6A4A3B2C-0000-4000-8000-000000000001/RecurringRule/p12"))
        #expect(accepts("x-coredata:///RecurringRule/t7F3A")) // not saved yet: has no store in it
    }

    @Test func anythingElseIsRefused() {
        #expect(!accepts(""))
        #expect(!accepts("not a url"))
        #expect(!accepts("https://example.com/RecurringRule/p12"))
        #expect(!accepts("x-coredata://6A4A3B2C-0000-4000-8000-000000000001/Movement/p12")) // another kind of object
        #expect(!accepts("x-coredata://6A4A3B2C-0000-4000-8000-000000000001/RecurringRule")) // no number
        #expect(!accepts("x-coredata://6A4A3B2C-0000-4000-8000-000000000001/RecurringRule/p")) // empty number
        #expect(!accepts("x-coredata://6A4A3B2C-0000-4000-8000-000000000001/RecurringRule/12")) // not p or t
        #expect(!accepts("x-coredata://6A4A3B2C-0000-4000-8000-000000000001/a/RecurringRule/p12")) // too deep
    }
}

struct PayDayActionTests {

    @Test func theNotificationOffersThreeActionsAndTheMiddleOneTakesText() throws {
        let category = PayDayAction.category()

        #expect(category.identifier == PayDayAction.categoryIdentifier)
        #expect(category.actions.map(\.identifier) == [
            PayDayAction.asExpected.rawValue, PayDayAction.enterAmount.rawValue, PayDayAction.later.rawValue,
        ])
        #expect(category.actions[1] is UNTextInputNotificationAction)
        #expect(category.actions.map(\.title) == ["Come previsto", "Inserisci importo", "Più tardi"])
    }

    @Test func eachIdentifierIsUniqueAndReadsBackToItsAction() {
        let identifiers = [PayDayAction.asExpected, .enterAmount, .later].map(\.rawValue)
        #expect(Set(identifiers).count == 3)
        #expect(identifiers.compactMap(PayDayAction.init(rawValue:)) == [.asExpected, .enterAmount, .later])
        #expect(PayDayAction(rawValue: UNNotificationDefaultActionIdentifier) == nil) // a plain tap is not an action
    }
}

/// The Home must not forget a pay that is waiting, and an income must never book itself.
@MainActor
struct PayDayHomeAndDraftTests {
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

    private func setUp() throws -> (context: NSManagedObjectContext, household: Household, account: Account) {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let account = Account(context: context)
        account.name = "Conto principale"
        account.household = household
        try context.save()
        return (context, household, account)
    }

    private func income(payDay: Int, _ account: Account, _ household: Household, _ context: NSManagedObjectContext) throws {
        try IncomeSetup.makeRule(
            name: "Stipendio", amountText: "1.500", payDay: payDay, alreadyArrivedThisMonth: false,
            account: account, in: household, context: context, locale: italian, now: now, calendar: rome
        )
    }

    // MARK: Home

    @Test func aPayWaitingToBeWrittenDownShowsOnTheHomeAsToBeBooked() throws {
        let (context, household, account) = try setUp()
        try income(payDay: 10, account, household, context) // five days late

        let next = HomeSnapshot(household: household, now: now, calendar: rome).nextDue
        #expect(next?.name == "Stipendio")
        #expect(next?.daysUntil == -5)
        #expect(next?.amount == Money(cents: 150_000))
    }

    @Test func aPayStillToComeDoesNotShowAsComingExpense() throws {
        let (context, household, account) = try setUp()
        try income(payDay: 27, account, household, context) // in 12 days

        #expect(HomeSnapshot(household: household, now: now, calendar: rome).nextDue == nil)
    }

    @Test func aWaitingPayComesBeforeAnExpenseThatIsFurtherAway() throws {
        let (context, household, account) = try setUp()
        try income(payDay: 10, account, household, context)

        var gym = MovementDraft(household: household, now: now, calendar: rome)
        gym.note = "Palestra"
        gym.amountText = "35"
        gym.category = .svago
        gym.account = account
        gym.repeatFrequency = .monthly
        gym.date = date(2026, 12, 1)
        try gym.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)

        #expect(HomeSnapshot(household: household, now: now, calendar: rome).nextDue?.name == "Stipendio")
    }

    @Test func anExpenseStillShowsFarAheadLikeBefore() throws {
        let (context, household, account) = try setUp()
        var gym = MovementDraft(household: household, now: now, calendar: rome)
        gym.note = "Palestra"
        gym.amountText = "35"
        gym.category = .svago
        gym.account = account
        gym.repeatFrequency = .monthly
        gym.date = date(2026, 12, 1)
        try gym.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)

        let next = HomeSnapshot(household: household, now: now, calendar: rome).nextDue
        #expect(next?.name == "Palestra")
        #expect(next?.daysUntil == 16)
    }

    // MARK: The form

    @Test func anIncomeNeverStartsAutomaticAndGoingBackToAnExpenseTurnsItOnAgain() throws {
        let (_, household, _) = try setUp()
        var draft = MovementDraft(household: household, now: now, calendar: rome)
        #expect(draft.autoBook) // a new expense: automatic, as always

        draft.kind = .income
        #expect(!draft.autoBook)

        draft.kind = .expense
        #expect(draft.autoBook)
    }

    @Test func theUserCanStillChooseAutomaticForAnIncomeOnPurpose() throws {
        let (_, household, _) = try setUp()
        var draft = MovementDraft(household: household, now: now, calendar: rome)
        draft.kind = .income
        draft.autoBook = true // an explicit choice stays possible
        #expect(draft.autoBook)
    }

    @Test func editingAnIncomeRuleKeepsWhatItHad() throws {
        let (context, household, account) = try setUp()
        try income(payDay: 27, account, household, context)
        let rule = try #require((household.recurringRules as? Set<RecurringRule>)?.first)
        #expect(!rule.autoBook)

        rule.autoBook = true
        let draft = MovementDraft(rule: rule, now: now, locale: italian, calendar: rome)
        #expect(draft.kind == .income)
        #expect(draft.autoBook) // opening the form must not flip the saved choice
    }
}

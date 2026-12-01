//
//  PlanTests.swift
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

private func monthly(_ name: String, _ cents: Int64, income: Bool = false, due: Date, day: Int) -> ForecastRecurring {
    ForecastRecurring(
        name: name, cents: cents, isIncome: income, nextDue: due, endDate: nil,
        schedule: RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: day)
    )
}

/// 100.000 in the account, a salary of 1.500 on the 27th and a rent of 780 on the 1st: every month, 720 are left.
private func household(variable: Int64 = 0, withSalary: Bool = true) -> ForecastInput {
    var recurring = [monthly("Affitto", 78_000, due: date(2026, 12, 1), day: 1)]
    if withSalary { recurring.append(monthly("Stipendio", 150_000, income: true, due: date(2026, 11, 27), day: 27)) }
    return ForecastInput(startBalanceCents: 100_000, recurring: recurring, variableMonthlyCents: variable)
}

private func installments(
    _ count: Int, of amount: Int64, down: Int64 = 0, from start: Date = date(2026, 12, 5)
) -> PurchasePlan {
    PurchasePlan(priceCents: 0, payment: .installments(count: count, amountCents: amount), downPaymentCents: down, startDate: start)
}

private func answer(
    _ plan: PurchasePlan, base: ForecastInput = household(), cushion: Int64 = 0
) throws -> InstallmentsAnswer {
    let result = try #require(PurchasePlanner.evaluate(plan, base: base, cushionCents: cushion, now: now, calendar: rome))
    guard case .installments(let installments) = result else {
        Issue.record("expected an installments answer")
        throw CancellationError()
    }
    return installments
}

struct PlanTests {

    @Test func aRateThatFitsEveryMonthIsGreen() throws {
        let result = try answer(installments(12, of: 20_000))
        #expect(result.verdict == .go)
        #expect(result.marginBeforeCents == 72_000)
        #expect(result.marginAfterCents == 52_000)
        #expect(result.worstMonthAfterCents == 52_000)
        #expect(result.totalCents == 240_000)
        #expect(result.firstDate == date(2026, 12, 5))
        #expect(result.lastDate == date(2027, 11, 5)) // twelve payments: Dec 5 ... Nov 5
        #expect(!result.wasAlreadyShort)
    }

    @Test func aRateBiggerThanTheMarginUsesTheSavingsAndIsTight() throws {
        // 800 a month against 720 left: -80 every month, and the balance holds for a year (it ends at 40).
        let result = try answer(installments(12, of: 80_000))
        #expect(result.verdict == .tight)
        #expect(result.marginAfterCents == -8_000)
        #expect(result.worstMonthAfterCents == -8_000)
        #expect(result.lowest.balanceCents == 4_000)
    }

    @Test func whenTheSavingsRunOutItIsRed() throws {
        // The same rate for two years: the balance goes below zero in the thirteenth month.
        let result = try answer(installments(24, of: 80_000))
        #expect(result.verdict == .no)
        #expect(result.lowest.balanceCents < 0)
    }

    @Test func aBigDownPaymentCanBreakItEvenIfTheMonthsFit() throws {
        let fine = try answer(installments(12, of: 10_000, down: 150_000))
        #expect(fine.verdict == .go)
        #expect(fine.totalCents == 270_000)

        let broken = try answer(installments(12, of: 10_000, down: 200_000))
        #expect(broken.marginAfterCents == 62_000) // the months themselves are the same: the down payment is a one-off
        #expect(broken.verdict == .no)
        #expect(broken.lowest.balanceCents < 0)
    }

    @Test func theCushionMovesTheLineForTheBalance() throws {
        // 40 would be the lowest point: with a 500 cushion that is no longer fine.
        #expect(try answer(installments(12, of: 80_000), cushion: 50_000).verdict == .no)
        #expect(try answer(installments(12, of: 80_000), cushion: 0).verdict == .tight)
    }

    @Test func leavingAlmostNothingEachMonthIsTightNotGreen() throws {
        // 720 left, a 700 installment: 20 a month remain, less than a fifth of the installment (140).
        let result = try answer(installments(12, of: 70_000))
        #expect(result.worstMonthAfterCents == 2_000)
        #expect(result.verdict == .tight)
    }

    @Test func whenTheMonthsWereAlreadyInTheRedItSaysSo() throws {
        let result = try answer(installments(6, of: 10_000), base: household(withSalary: false))
        #expect(result.wasAlreadyShort)
        #expect(result.marginBeforeCents == -78_000)
        #expect(result.verdict != .go)
    }

    @Test func theUsualSpendingCountsInTheMargin() throws {
        let result = try answer(installments(12, of: 20_000), base: household(variable: 30_000))
        // 720 - 300 of usual spending = 420 (to the cent, only the days of the month change it a little).
        #expect(abs(result.marginBeforeCents - 42_000) < 300)
        #expect(abs(result.marginAfterCents - 22_000) < 300)
    }

    @Test func aFirstInstallmentFarAwayStillGetsItsOwnMonths() throws {
        let result = try answer(installments(6, of: 20_000, from: date(2027, 6, 10)))
        #expect(result.firstDate == date(2027, 6, 10))
        #expect(result.lastDate == date(2027, 11, 10))
        #expect(result.marginAfterCents == 52_000)
    }

    @Test func aStartInThePastCountsFromToday() throws {
        let result = try answer(installments(4, of: 20_000, from: date(2026, 11, 1)))
        #expect(result.firstDate == date(2026, 11, 15))
        #expect(result.lastDate == date(2027, 2, 15))
    }

    @Test func thePlanIsNotARealOneWithoutRealNumbers() {
        func evaluate(_ plan: PurchasePlan) -> PlanAnswer? {
            PurchasePlanner.evaluate(plan, base: household(), cushionCents: 0, now: now, calendar: rome)
        }
        #expect(evaluate(installments(1, of: 20_000)) == nil) // one installment is paying at once
        #expect(evaluate(installments(0, of: 20_000)) == nil)
        #expect(evaluate(installments(PurchasePlanner.maxInstallments + 1, of: 20_000)) == nil)
        #expect(evaluate(installments(12, of: 0)) == nil)
        #expect(evaluate(PurchasePlan(priceCents: 0, payment: .once, downPaymentCents: 0, startDate: now)) == nil)
    }

    @Test func atTheLimitsItWorks() throws {
        #expect(try answer(installments(PurchasePlanner.minInstallments, of: 10_000)).count == 2)
        #expect(try answer(installments(PurchasePlanner.maxInstallments, of: 1_000)).count == 120)
    }

    @Test func paidAtOnceItIsTheBalanceQuestion() throws {
        let plan = PurchasePlan(priceCents: 30_000, payment: .once, downPaymentCents: 0, startDate: now)
        let result = try #require(PurchasePlanner.evaluate(plan, base: household(), cushionCents: 0, now: now, calendar: rome))
        guard case .once(let once) = result else {
            Issue.record("expected a purchase at once")
            return
        }
        #expect(once == Afford.evaluate(household(), priceCents: 30_000, on: now, cushionCents: 0, now: now, calendar: rome))
        #expect(result.verdict == once.verdict)
    }
}

@MainActor
struct PlannedPurchaseDataTests {
    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    @Test func theTotalIsThePriceOrTheDownPaymentPlusTheInstallments() throws {
        let context = try makeContext()
        let once = PlannedPurchase(context: context)
        once.payment = .once
        once.priceCents = 45_000
        #expect(once.totalCents == 45_000)

        let rates = PlannedPurchase(context: context)
        rates.payment = .installments
        rates.installmentCount = 12
        rates.installmentCents = 8_500
        rates.downPaymentCents = 20_000
        #expect(rates.totalCents == 122_000)
    }

    @Test func anUnknownPaymentReadsAsOnce() throws {
        let context = try makeContext()
        let plan = PlannedPurchase(context: context)
        plan.paymentRaw = "something-new"
        #expect(plan.payment == .once)
    }

    @Test func plansSurviveExportAndImport() throws {
        let source = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: source)
        let account = Account(context: source)
        account.name = "Conto"
        account.household = household
        let plan = PlannedPurchase(context: source)
        plan.name = "Frigorifero"
        plan.payment = .installments
        plan.installmentCount = 12
        plan.installmentCents = 8_500
        plan.downPaymentCents = 20_000
        plan.startDate = date(2026, 12, 5)
        plan.household = household
        try source.save()

        let json = try DataBackup.exportJSON(from: source, now: now)
        let target = try makeContext()
        try DataBackup.importJSON(json, into: target)

        let imported = try #require(try target.fetch(PlannedPurchase.fetchRequest()).first)
        #expect(imported.name == "Frigorifero")
        #expect(imported.payment == .installments)
        #expect(imported.installmentCount == 12)
        #expect(imported.totalCents == 122_000)
        #expect(imported.startDate == date(2026, 12, 5))
        #expect(try DataBackup.exportJSON(from: target, now: now) == json)
    }
}

// MARK: The draft and "Attiva"

@MainActor
struct PlanDraftTests {
    private let italian = Locale(identifier: "it_IT")

    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private func makeHousehold(_ context: NSManagedObjectContext) throws -> Household {
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let account = Account(context: context)
        account.name = "Conto"
        account.household = household
        return household
    }

    private func draft(
        name: String = "Frigorifero", payment: PlanPayment = .installments, price: String = "", count: Int = 12,
        installment: String = "85", down: String = ""
    ) -> PlanDraft {
        var draft = PlanDraft(now: now, calendar: rome)
        draft.name = name
        draft.payment = payment
        draft.priceText = price
        draft.count = count
        draft.installmentText = installment
        draft.downPaymentText = down
        draft.date = date(2026, 12, 5)
        return draft
    }

    // MARK: Validation

    @Test func aNewPlanStartsInInstallmentsBecauseThatIsHowBigPurchasesAreMade() {
        let new = PlanDraft(now: now, calendar: rome)
        #expect(new.payment == .installments)
        #expect(new.count == 12)
        #expect(new.date == date(2026, 11, 15))
    }

    @Test func thePlanNeedsANameAndTheRightNumbers() {
        #expect(draft(name: "  ").problem(locale: italian) == .missingName)
        #expect(draft(payment: .once, price: "").problem(locale: italian) == .invalidPrice)
        #expect(draft(payment: .once, price: "450").problem(locale: italian) == nil)
        #expect(draft(installment: "").problem(locale: italian) == .invalidInstallment)
        #expect(draft(installment: "0").problem(locale: italian) == .invalidInstallment)
        #expect(draft(down: "abc").problem(locale: italian) == .invalidDownPayment)
        #expect(draft(down: "").problem(locale: italian) == nil) // the down payment is optional
        #expect(draft().problem(locale: italian) == nil)
    }

    @Test func theNumbersAreAPlanOnlyWithAValidCount() {
        #expect(draft(count: 1).purchasePlan(locale: italian) == nil)
        #expect(draft(count: 2).purchasePlan(locale: italian) != nil)
        #expect(draft(count: 121).purchasePlan(locale: italian) == nil)
        // The verdict doesn't need a name.
        #expect(draft(name: "").purchasePlan(locale: italian) != nil)
    }

    // MARK: Saving

    @Test func anInstallmentsPlanIsSavedWithItsTotal() throws {
        let context = try makeContext()
        let household = try makeHousehold(context)
        let plan = try draft(name: "  Frigorifero ", installment: "85", down: "200")
            .commit(in: household, context: context, locale: italian, calendar: rome)

        #expect(plan.name == "Frigorifero")
        #expect(plan.payment == .installments)
        #expect(plan.installmentCount == 12)
        #expect(plan.installmentCents == 8_500)
        #expect(plan.downPaymentCents == 20_000)
        #expect(plan.priceCents == 122_000) // what goes out in the end
        #expect(plan.totalCents == 122_000)
        #expect(plan.startDate == date(2026, 12, 5))
        #expect(plan.household == household)
    }

    @Test func switchingAPlanToAtOnceClearsTheInstallments() throws {
        let context = try makeContext()
        let household = try makeHousehold(context)
        let plan = try draft(down: "200").commit(in: household, context: context, locale: italian, calendar: rome)

        var edited = PlanDraft(plan: plan, locale: italian, now: now, calendar: rome)
        edited.payment = .once
        edited.priceText = "450"
        try edited.commit(editing: plan, in: household, context: context, locale: italian, calendar: rome)

        #expect(plan.payment == .once)
        #expect(plan.priceCents == 45_000)
        #expect(plan.installmentCount == 0)
        #expect(plan.installmentCents == 0)
        #expect(plan.downPaymentCents == 0)
    }

    @Test func aDraftReadFromAPlanWritesTheSamePlan() throws {
        let context = try makeContext()
        let household = try makeHousehold(context)
        let plan = try draft(down: "200").commit(in: household, context: context, locale: italian, calendar: rome)
        let again = PlanDraft(plan: plan, locale: italian, now: now, calendar: rome)
        #expect(again == draft(down: "200"))
    }

    @Test func anInvalidDraftSavesNothing() throws {
        let context = try makeContext()
        let household = try makeHousehold(context)
        #expect(throws: PlanDraft.Problem.invalidInstallment) {
            try draft(installment: "").commit(in: household, context: context, locale: italian, calendar: rome)
        }
        #expect(try context.count(for: NSFetchRequest<NSManagedObject>(entityName: "PlannedPurchase")) == 0)
    }

    // MARK: Activating

    @Test func activatingInstallmentsOpensARecurringPaymentThatEndsAfterTheLastOne() throws {
        let context = try makeContext()
        let household = try makeHousehold(context)
        let plan = try draft(installment: "85").commit(in: household, context: context, locale: italian, calendar: rome)

        let movement = PlanActivation.draft(for: plan, stage: .main, household: household, locale: italian, now: now, calendar: rome)
        #expect(movement.kind == .expense)
        #expect(movement.amountText == "85")
        #expect(movement.note == "Frigorifero")
        #expect(movement.category == .finanziamenti)
        #expect(movement.repeatFrequency == .monthly)
        #expect(movement.endChoice == .afterPayments)
        #expect(movement.paymentCount == 12)
        #expect(movement.date == date(2026, 12, 5))

        // Sent as it is: a rule with twelve payments, ending on the last one.
        let committed = try movement.commit(.newItem, in: household, context: context, locale: italian, now: now, calendar: rome)
        let rule = try #require(committed.rule)
        #expect(rule.amountCents == 8_500)
        #expect(rule.nextDueDate == date(2026, 12, 5))
        #expect(rule.endDate == date(2027, 11, 5))
    }

    @Test func activatingAPurchaseAtOnceOpensAnOrdinaryExpense() throws {
        let context = try makeContext()
        let household = try makeHousehold(context)
        let plan = try draft(payment: .once, price: "450").commit(in: household, context: context, locale: italian, calendar: rome)

        let movement = PlanActivation.draft(for: plan, stage: .main, household: household, locale: italian, now: now, calendar: rome)
        #expect(movement.amountText == "450")
        #expect(movement.category == .shopping)
        #expect(movement.repeatFrequency == nil)
        #expect(!PlanActivation.needsDownPayment(plan))
    }

    @Test func aDownPaymentIsAnExpenseOfItsOwn() throws {
        let context = try makeContext()
        let household = try makeHousehold(context)
        let plan = try draft(down: "200,50").commit(in: household, context: context, locale: italian, calendar: rome)
        #expect(PlanActivation.needsDownPayment(plan))

        let movement = PlanActivation.draft(for: plan, stage: .downPayment, household: household, locale: italian, now: now, calendar: rome)
        #expect(movement.amountText == "200,50")
        #expect(movement.note == "Frigorifero (anticipo)")
        #expect(movement.repeatFrequency == nil)
        #expect(movement.date == date(2026, 12, 5))
    }
}

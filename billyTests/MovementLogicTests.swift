//
//  MovementLogicTests.swift
//  billyTests
//

import CoreData
import Foundation
import Testing
@testable import billy

struct MoneyInputTests {
    private let italian = Locale(identifier: "it_IT")
    private let english = Locale(identifier: "en_US")

    private func cents(_ text: String, _ locale: Locale? = nil) -> Int64? {
        Money(input: text, locale: locale ?? italian)?.cents
    }

    @Test func readsPlainAmounts() {
        #expect(cents("12") == 1_200)
        #expect(cents("12,50") == 1_250)
        #expect(cents("12.50") == 1_250)
        #expect(cents("12,5") == 1_250)
        #expect(cents("0,05") == 5)
        #expect(cents(",5") == 50)
        #expect(cents("  42  ") == 4_200)
    }

    @Test func readsThousands() {
        #expect(cents("1.250") == 125_000)
        #expect(cents("1.250,50") == 125_050)
        #expect(cents("1,250.50") == 125_050)
        #expect(cents("1.250.000") == 125_000_000)
        #expect(cents("1,250", english) == 125_000)
    }

    @Test func rejectsWhatIsNotAnAmount() {
        for bad in ["", " ", "abc", "-5", "12,345", "1.2.3", "12,50 €", "1.250.0", ",", ".", "1,2,3", "1.2345,50", "1,250,5"] {
            #expect(cents(bad) == nil, "\(bad) should not be accepted")
        }
        #expect(cents("1234567890123") == nil) // 13 digits
        // In English "." is the decimal separator: three digits after it are too many decimals.
        #expect(cents("12.345", english) == nil)
    }

    @Test func producesTheRequestedCurrency() {
        #expect(Money(input: "5", currencyCode: "USD", locale: italian)?.currencyCode == "USD")
    }

    @Test func formatsAmountsBackForInputFields() {
        #expect(Money(cents: 1_250).inputText(locale: italian) == "12,50")
        #expect(Money(cents: 1_200).inputText(locale: italian) == "12")
        #expect(Money(cents: 5).inputText(locale: italian) == "0,05")
        #expect(Money(cents: 1_250).inputText(locale: english) == "12.50")
        // Round trip.
        #expect(Money(input: Money(cents: 98_765).inputText(locale: italian), locale: italian)?.cents == 98_765)
    }
}

struct CategoriesForKindTests {
    @Test func expensesUseEveryCategoryExceptIncome() {
        let categories = CategoryCode.categories(for: .expense)
        #expect(!categories.contains(.entrate))
        #expect(categories.count == CategoryCode.allCases.count - 1)
    }

    @Test func incomeUsesOnlyIncomeAndTransfersNone() {
        #expect(CategoryCode.categories(for: .income) == [.entrate])
        #expect(CategoryCode.categories(for: .transfer).isEmpty)
    }

    @Test func everyKindHasAValidDefault() {
        for kind in MovementKind.allCases where kind != .transfer {
            #expect(CategoryCode.categories(for: kind).contains(CategoryCode.defaultCategory(for: kind)))
        }
    }
}

/// These tests work on the shared in-memory sample store and always `rollback()` at the end,
/// which discards every unsaved change and leaves the sample data as it was.
@MainActor
struct DraftTests {
    private let italian = Locale(identifier: "it_IT")

    private var context: NSManagedObjectContext { PersistenceController.preview.viewContext }

    private func household() throws -> Household {
        try #require(try context.currentHousehold())
    }

    private func account(named name: String, in household: Household) throws -> Account {
        try #require(household.sortedAccounts.first { $0.name == name })
    }

    // MARK: Account

    @Test func accountNeedsAName() {
        var draft = AccountDraft()
        draft.name = "   "
        #expect(throws: AccountDraft.ValidationError.missingName) { try draft.validated(locale: italian) }
    }

    @Test func accountBalanceIsOptionalAndMayBeNegative() throws {
        var draft = AccountDraft()
        draft.name = "Carta"
        #expect(try draft.validated(locale: italian).balance == .zero())

        draft.balanceText = "-120,50"
        #expect(try draft.validated(locale: italian).balance == Money(cents: -12_050))

        draft.balanceText = "boh"
        #expect(throws: AccountDraft.ValidationError.invalidBalance) { try draft.validated(locale: italian) }
    }

    @Test func newAccountStartsWithTheTypedBalance() throws {
        defer { context.rollback() }
        let household = try household()

        var draft = AccountDraft(currencyCode: household.baseCurrencyCode)
        draft.name = " Vacanze "
        draft.kind = .savings
        draft.isSavings = true
        draft.balanceText = "1.250,50"

        let account = Account(context: context)
        account.household = household
        try draft.apply(to: account, locale: italian)

        #expect(account.name == "Vacanze")
        #expect(account.kind == .savings)
        #expect(account.isSavings)
        #expect(account.initialBalanceCents == 125_050)
        #expect(account.balance == Money(cents: 125_050))
    }

    @Test func editingTheBalanceReconcilesWithoutTouchingMovements() throws {
        defer { context.rollback() }
        let household = try household()
        let main = try account(named: "Conto principale", in: household)
        let movementsBefore = (main.outgoingMovements?.count ?? 0)
        let movementsEffect = main.balance.cents - main.initialBalanceCents

        var draft = AccountDraft(account: main, locale: italian)
        #expect(try draft.validated(locale: italian).balance == main.balance)

        draft.balanceText = "5.000"
        try draft.apply(to: main, locale: italian)

        #expect(main.balance == Money(cents: 500_000))
        #expect(main.initialBalanceCents == 500_000 - movementsEffect)
        #expect(main.outgoingMovements?.count == movementsBefore)
    }

    @Test func theOverdrawnSwitchMakesTheBalanceNegative() throws {
        var draft = AccountDraft()
        draft.name = "Carta"
        draft.balanceText = "120,50"
        draft.isOverdrawn = true
        #expect(try draft.validated(locale: italian).balance == Money(cents: -12_050))

        // Zero is zero, with or without the switch.
        draft.balanceText = ""
        #expect(try draft.validated(locale: italian).balance == .zero())

        // A typed minus still works (Mac keyboard), with the switch off.
        draft.isOverdrawn = false
        draft.balanceText = "-10"
        #expect(try draft.validated(locale: italian).balance == Money(cents: -1_000))
    }

    @Test func reopeningAnOverdrawnAccountKeepsItNegative() throws {
        defer { context.rollback() }
        let household = try household()
        let card = Account(context: context)
        card.household = household
        card.name = "Carta in rosso"
        card.initialBalanceCents = -5_000

        var draft = AccountDraft(account: card, locale: italian)
        #expect(draft.isOverdrawn)
        #expect(draft.balanceText == "50") // magnitude only: the sign lives in the switch

        // Saving without touching anything changes nothing.
        try draft.apply(to: card, locale: italian)
        #expect(card.balance == Money(cents: -5_000))

        // Turning the switch off flips it to positive.
        draft.isOverdrawn = false
        try draft.apply(to: card, locale: italian)
        #expect(card.balance == Money(cents: 5_000))
    }

    // MARK: Movement

    @Test func newMovementStartsAsATodayExpenseByTheCurrentPerson() throws {
        let household = try household()
        let now = Date.now
        let draft = MovementDraft(household: household, now: now)
        #expect(draft.kind == .expense)
        #expect(draft.category == .cibo)
        #expect(draft.date == now)
        #expect(draft.author == household.currentPerson)
        // The first account that counts as liquid, never the savings one.
        #expect(draft.account?.isSavings == false)
    }

    @Test func changingKindFixesTheCategory() throws {
        var draft = MovementDraft(household: try household())
        draft.kind = .income
        #expect(draft.category == .entrate)
        draft.kind = .expense
        #expect(draft.category == .cibo)
        draft.category = .trasporti
        draft.kind = .transfer
        #expect(draft.category == .altro)
    }

    @Test func switchingCategoryDropsTheSubcategory() throws {
        let household = try household()
        var draft = MovementDraft(household: household)
        let restaurant = try #require(household.subcategory(named: "ristorante", in: .cibo))
        draft.subcategory = .existing(restaurant)
        draft.category = .cibo
        #expect(draft.subcategory == .existing(restaurant))
        draft.category = .trasporti
        #expect(draft.subcategory == .none)

        draft.category = .cibo
        draft.subcategory = .new("Colazione")
        draft.category = .svago
        #expect(draft.subcategory == .none)
    }

    @Test func validationReportsTheFirstProblem() throws {
        let household = try household()
        var draft = MovementDraft(household: household)

        draft.amountText = ""
        #expect(throws: MovementDraft.ValidationError.invalidAmount) { try draft.validated(locale: italian) }
        draft.amountText = "0"
        #expect(throws: MovementDraft.ValidationError.invalidAmount) { try draft.validated(locale: italian) }
        draft.amountText = "12,50"
        #expect(try draft.validated(locale: italian) == Money(cents: 1_250))

        draft.account = nil
        #expect(throws: MovementDraft.ValidationError.missingAccount) { try draft.validated(locale: italian) }
    }

    @Test func transfersNeedADifferentDestination() throws {
        let household = try household()
        let main = try account(named: "Conto principale", in: household)
        let savings = try account(named: "Risparmi", in: household)

        var draft = MovementDraft(household: household)
        draft.kind = .transfer
        draft.amountText = "100"
        draft.account = main
        #expect(throws: MovementDraft.ValidationError.missingDestination) { try draft.validated(locale: italian) }
        draft.destinationAccount = main
        #expect(throws: MovementDraft.ValidationError.sameAccount) { try draft.validated(locale: italian) }
        draft.destinationAccount = savings
        #expect(try draft.validated(locale: italian) == Money(cents: 10_000))
    }

    @Test func transfersBetweenCurrenciesAreRefused() throws {
        defer { context.rollback() }
        let household = try household()
        let main = try account(named: "Conto principale", in: household)
        let dollars = Account(context: context)
        dollars.household = household
        dollars.currencyCode = "USD"

        var draft = MovementDraft(household: household)
        draft.kind = .transfer
        draft.amountText = "10"
        draft.account = main
        draft.destinationAccount = dollars
        #expect(throws: MovementDraft.ValidationError.differentCurrencies) { try draft.validated(locale: italian) }
    }

    @Test func savingANewExpenseKeepsTheAmountPositive() throws {
        defer { context.rollback() }
        let household = try household()
        let main = try account(named: "Conto principale", in: household)
        let balanceBefore = main.balance

        var draft = MovementDraft(household: household)
        draft.account = main
        draft.amountText = "25,90"
        draft.category = .svago
        draft.note = "  Cinema  "

        let movement = Movement(context: context)
        try draft.apply(to: movement, in: household, context: context, locale: italian)

        #expect(movement.amountCents == 2_590)
        #expect(movement.kind == .expense)
        #expect(movement.signedAmount.cents == -2_590)
        #expect(movement.category == .svago)
        #expect(movement.note == "Cinema")
        #expect(movement.household == household)
        #expect(movement.account == main)
        #expect(movement.destinationAccount == nil)
        #expect(main.balance == balanceBefore - Money(cents: 2_590))
    }

    @Test func savingATransferMovesMoneyBetweenAccounts() throws {
        defer { context.rollback() }
        let household = try household()
        let main = try account(named: "Conto principale", in: household)
        let savings = try account(named: "Risparmi", in: household)
        let (mainBefore, savingsBefore) = (main.balance, savings.balance)

        var draft = MovementDraft(household: household)
        draft.kind = .transfer
        draft.account = main
        draft.destinationAccount = savings
        draft.amountText = "300"

        let movement = Movement(context: context)
        try draft.apply(to: movement, in: household, context: context, locale: italian)

        #expect(movement.signedAmount.isZero)
        #expect(main.balance == mainBefore - Money(cents: 30_000))
        #expect(savings.balance == savingsBefore + Money(cents: 30_000))
    }

    @Test func aNewSubcategoryIsOnlyCreatedWhenSaving() throws {
        defer { context.rollback() }
        let household = try household()
        let before = household.subcategories?.count ?? 0

        var draft = MovementDraft(household: household)
        draft.amountText = "3"
        draft.category = .cibo
        draft.subcategory = .new("Colazione")
        #expect(household.subcategories?.count == before) // the draft alone creates nothing

        let movement = Movement(context: context)
        try draft.apply(to: movement, in: household, context: context, locale: italian)
        #expect(household.subcategories?.count == before + 1)
        #expect(movement.subcategory?.name == "Colazione")
        #expect(movement.subcategory?.parentCategory == .cibo)

        // Typing the same name again reuses it (case-insensitive) instead of duplicating it.
        var again = MovementDraft(household: household)
        again.amountText = "4"
        again.category = .cibo
        again.subcategory = .new("colazione")
        let second = Movement(context: context)
        try again.apply(to: second, in: household, context: context, locale: italian)
        #expect(household.subcategories?.count == before + 1)
        #expect(second.subcategory == movement.subcategory)
    }

    @Test func editingAMovementLoadsAndRewritesIt() throws {
        defer { context.rollback() }
        let household = try household()
        let existing = try #require((household.movements as? Set<Movement>)?.first { $0.note == "Pizzeria" })

        var draft = MovementDraft(movement: existing, locale: italian)
        #expect(draft.kind == .expense)
        #expect(draft.category == .cibo)
        #expect(draft.amountText == "48,50")
        #expect(draft.note == "Pizzeria")

        draft.amountText = "52"
        draft.note = "Pizzeria da Mario"
        try draft.apply(to: existing, in: household, context: context, locale: italian)
        #expect(existing.amountCents == 5_200)
        #expect(existing.note == "Pizzeria da Mario")
        #expect(existing.subcategory?.name == "Ristorante") // untouched
    }

    @Test func switchingAnExpenseToATransferClearsWhatNoLongerApplies() throws {
        defer { context.rollback() }
        let household = try household()
        let existing = try #require((household.movements as? Set<Movement>)?.first { $0.note == "Pizzeria" })
        let savings = try account(named: "Risparmi", in: household)

        var draft = MovementDraft(movement: existing, locale: italian)
        draft.kind = .transfer
        draft.destinationAccount = savings
        try draft.apply(to: existing, in: household, context: context, locale: italian)

        #expect(existing.kind == .transfer)
        #expect(existing.subcategory == nil)
        #expect(existing.destinationAccount == savings)
        #expect(existing.category == .altro)
    }

    // MARK: Deleting

    @Test func deletingAnAccountDeletesItsMovementsButKeepsIncomingTransfers() throws {
        defer { context.rollback() }
        let household = try household()
        let main = try account(named: "Conto principale", in: household)
        let savings = try account(named: "Risparmi", in: household)

        let outgoing = Array((main.outgoingMovements as? Set<Movement>) ?? [])
        let transfer = try #require(outgoing.first { $0.kind == .transfer })
        #expect(!outgoing.isEmpty)

        // Deleting the destination of a transfer keeps the transfer, with no destination.
        context.delete(savings)
        context.processPendingChanges()
        #expect(!transfer.isDeleted)
        #expect(transfer.destinationAccount == nil)

        // Deleting the source account deletes all its movements.
        context.delete(main)
        context.processPendingChanges()
        #expect(outgoing.allSatisfy { $0.isDeleted })
    }
}

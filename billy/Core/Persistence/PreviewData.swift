//
//  PreviewData.swift
//  billy
//
//  Sample data for SwiftUI previews and tests ONLY. The whole file is compiled out of Release
//  builds, and the data lives in an in-memory store that has no CloudKit configuration.
//

#if DEBUG

import CoreData

extension PersistenceController {
    /// Shared in-memory stack pre-filled with `PreviewData`. Use it in `#Preview`:
    /// `ContentView().environment(\.managedObjectContext, PersistenceController.preview.viewContext)`
    static let preview: PersistenceController = {
        let controller = PersistenceController(inMemory: true)
        PreviewData.populate(controller.viewContext)
        return controller
    }()
}

enum PreviewData {
    /// Fills `context` with one household. Dates are relative to `now`, so previews always look current.
    @discardableResult
    static func populate(_ context: NSManagedObjectContext, now: Date = .now) -> Household {
        let calendar = Calendar.current
        func daysAgo(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: -days, to: now) ?? now
        }
        func daysFromNow(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: days, to: now) ?? now
        }

        let household = Household(context: context)
        household.name = "Casa di Gian"

        // People
        let gian = Person(context: context)
        gian.name = "Gian"
        gian.initial = "G"
        gian.colorHex = "4B2FF0"
        gian.household = household

        let marta = Person(context: context)
        marta.name = "Marta"
        marta.initial = "M"
        marta.colorHex = "FF6A2B"
        marta.household = household

        // Accounts
        func makeAccount(_ name: String, _ kind: AccountKind, balanceCents: Int64, shared: Bool = false) -> Account {
            let account = Account(context: context)
            account.name = name
            account.kind = kind
            account.initialBalanceCents = balanceCents
            account.isSavings = kind == .savings
            account.isShared = shared
            account.household = household
            return account
        }
        let main = makeAccount("Conto principale", .bank, balanceCents: 185_000, shared: true)
        let card = makeAccount("Carta", .card, balanceCents: 32_000)
        let savings = makeAccount("Risparmi", .savings, balanceCents: 420_000)
        let cash = makeAccount("Contanti", .cash, balanceCents: 6_500)

        // Subcategories
        func makeSubcategory(_ name: String, _ parent: CategoryCode) -> Subcategory {
            let subcategory = Subcategory(context: context)
            subcategory.name = name
            subcategory.parentCategory = parent
            subcategory.household = household
            return subcategory
        }
        let restaurant = makeSubcategory("Ristorante", .cibo)
        let groceries = makeSubcategory("Spesa", .cibo)
        let fuel = makeSubcategory("Benzina", .trasporti)

        // Recurring rules
        func makeRule(_ name: String, _ kind: TransactionKind, cents: Int64, _ category: CategoryCode,
                      day: Int16, dueInDays: Int, account: Account) -> RecurringRule {
            let rule = RecurringRule(context: context)
            rule.name = name
            rule.kind = kind
            rule.amountCents = cents
            rule.category = category
            rule.frequency = .monthly
            rule.interval = 1
            rule.dayOfMonth = day
            rule.nextDueDate = daysFromNow(dueInDays)
            rule.account = account
            rule.household = household
            return rule
        }
        let rent = makeRule("Affitto", .expense, cents: 78_000, .casa, day: 1, dueInDays: 3, account: main)
        _ = makeRule("Netflix", .expense, cents: 1_299, .abbonamenti, day: 15, dueInDays: 12, account: card)
        let salary = makeRule("Stipendio", .income, cents: 190_000, .entrate, day: 27, dueInDays: 20, account: main)

        // Transactions: (days ago, kind, cents, category, subcategory, note, account, author)
        struct Row {
            let daysAgo: Int
            let kind: TransactionKind
            let cents: Int64
            let category: CategoryCode
            let subcategory: Subcategory?
            let note: String
            let account: Account
            let author: Person
            var destination: Account?
            var rule: RecurringRule?
        }
        let rows: [Row] = [
            Row(daysAgo: 1, kind: .expense, cents: 4_850, category: .cibo, subcategory: restaurant, note: "Pizzeria", account: card, author: gian),
            Row(daysAgo: 2, kind: .expense, cents: 6_320, category: .cibo, subcategory: groceries, note: "Spesa settimanale", account: main, author: marta),
            Row(daysAgo: 3, kind: .expense, cents: 5_000, category: .trasporti, subcategory: fuel, note: "Pieno", account: card, author: gian),
            Row(daysAgo: 4, kind: .expense, cents: 1_200, category: .svago, subcategory: nil, note: "Cinema", account: cash, author: marta),
            Row(daysAgo: 6, kind: .expense, cents: 3_900, category: .cibo, subcategory: restaurant, note: "Sushi", account: card, author: gian),
            Row(daysAgo: 9, kind: .expense, cents: 7_480, category: .shopping, subcategory: nil, note: "Scarpe", account: card, author: marta),
            Row(daysAgo: 11, kind: .expense, cents: 4_150, category: .cibo, subcategory: groceries, note: "Spesa", account: main, author: gian),
            Row(daysAgo: 14, kind: .expense, cents: 2_400, category: .salute, subcategory: nil, note: "Farmacia", account: card, author: gian),
            Row(daysAgo: 20, kind: .expense, cents: 78_000, category: .casa, subcategory: nil, note: "Affitto", account: main, author: gian, rule: rent),
            Row(daysAgo: 7, kind: .income, cents: 190_000, category: .entrate, subcategory: nil, note: "Stipendio", account: main, author: gian, rule: salary),
            Row(daysAgo: 5, kind: .transfer, cents: 20_000, category: .altro, subcategory: nil, note: "Risparmio del mese", account: main, author: gian, destination: savings)
        ]
        for row in rows {
            let transaction = Transaction(context: context)
            transaction.date = daysAgo(row.daysAgo)
            transaction.kind = row.kind
            transaction.amountCents = row.cents
            transaction.category = row.category
            transaction.subcategory = row.subcategory
            transaction.note = row.note
            transaction.account = row.account
            transaction.destinationAccount = row.destination
            transaction.author = row.author
            transaction.recurringRule = row.rule
            transaction.household = household
        }

        // Goal
        let goal = Goal(context: context)
        goal.name = "Vacanza"
        goal.targetCents = 150_000
        goal.savedCents = 93_000
        goal.deadline = daysFromNow(150)
        goal.household = household

        // Wishlist
        func makeWish(_ name: String, cents: Int64, priority: Int16) {
            let item = WishlistItem(context: context)
            item.name = name
            item.priceCents = cents
            item.priority = priority
            item.status = .wanted
            item.household = household
        }
        makeWish("Cuffie", cents: 34_900, priority: 1)
        makeWish("Bicicletta", cents: 89_000, priority: 2)

        // Exaggeration rule
        let rule = ExaggerationRule(context: context)
        rule.category = .cibo
        rule.subcategory = restaurant
        rule.thresholdCents = 12_000
        rule.period = .week
        rule.isActive = true
        rule.household = household

        do {
            try context.save()
        } catch {
            assertionFailure("Unable to save preview data: \(error)")
        }
        return household
    }
}

#endif

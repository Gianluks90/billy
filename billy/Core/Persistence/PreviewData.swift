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
        // History: five earlier months of ordinary life, so the charts have something to show.
        struct HistoryRow {
            let monthsAgo: Int
            let day: Int
            let kind: MovementKind
            let cents: Int64
            let category: CategoryCode
            let note: String
            let onCard: Bool
        }
        let history: [HistoryRow] = (1...5).flatMap { k -> [HistoryRow] in
            let step = Int64(k)
            return [
                HistoryRow(monthsAgo: k, day: 1, kind: .expense, cents: 78_000, category: .casa, note: "Affitto", onCard: false),
                HistoryRow(monthsAgo: k, day: 8, kind: .expense, cents: 21_000 + step * 1_800, category: .cibo, note: "Spesa del mese", onCard: false),
                HistoryRow(monthsAgo: k, day: 14, kind: .expense, cents: 4_000 + Int64((k * 7) % 5) * 2_500, category: .svago, note: "Serata", onCard: true),
                HistoryRow(monthsAgo: k, day: 19, kind: .expense, cents: 6_500, category: .trasporti, note: "Abbonamento treno", onCard: true),
                HistoryRow(monthsAgo: k, day: 22, kind: .expense, cents: 7_500 + Int64(k % 2) * 6_000, category: .shopping, note: "Acquisti", onCard: true),
                HistoryRow(monthsAgo: k, day: 27, kind: .income, cents: 190_000, category: .entrate, note: "Stipendio", onCard: false)
            ]
        }
        /// What the history adds to an account: income in, expenses out.
        func historyEffect(onCard: Bool) -> Int64 {
            history.filter { $0.onCard == onCard }.reduce(0) { $0 + ($1.kind == .income ? $1.cents : -$1.cents) }
        }

        // Initial balances are chosen so that, after ALL the sample movements (history included), the four accounts
        // add up to € 12.480 and each one ends where it always did.
        let main = makeAccount("Conto principale", .bank, balanceCents: 361_150 - historyEffect(onCard: false), shared: true)
        let card = makeAccount("Carta", .card, balanceCents: 120_000 - historyEffect(onCard: true))
        let savings = makeAccount("Risparmi", .savings, balanceCents: 680_000)
        let cash = makeAccount("Contanti", .cash, balanceCents: 20_000)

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
        func makeRule(_ name: String, _ kind: MovementKind, cents: Int64, _ category: CategoryCode,
                      dueInDays: Int, account: Account) -> RecurringRule {
            let due = calendar.startOfDay(for: daysFromNow(dueInDays))
            let rule = RecurringRule(context: context)
            rule.name = name
            rule.kind = kind
            rule.amountCents = cents
            rule.category = category
            rule.frequency = .monthly
            rule.interval = 1
            rule.dayOfMonth = Int16(calendar.component(.day, from: due)) // the schedule day follows the due date
            rule.nextDueDate = due
            rule.account = account
            rule.household = household
            return rule
        }
        let rent = makeRule("Affitto", .expense, cents: 78_000, .casa, dueInDays: 3, account: main)
        _ = makeRule("Netflix", .expense, cents: 1_299, .abbonamenti, dueInDays: 12, account: card)
        let salary = makeRule("Stipendio", .income, cents: 190_000, .entrate, dueInDays: 20, account: main)

        // Movements: (days ago, kind, cents, category, subcategory, note, account, author)
        struct Row {
            let daysAgo: Int
            let kind: MovementKind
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
            // The three restaurant movements of the last 7 days add up to € 186.
            Row(daysAgo: 3, kind: .expense, cents: 9_850, category: .cibo, subcategory: restaurant, note: "Cena di compleanno", account: card, author: marta),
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
            let movement = Movement(context: context)
            movement.date = daysAgo(row.daysAgo)
            movement.kind = row.kind
            movement.amountCents = row.cents
            movement.category = row.category
            movement.subcategory = row.subcategory
            movement.note = row.note
            movement.account = row.account
            movement.destinationAccount = row.destination
            movement.author = row.author
            movement.recurringRule = row.rule
            movement.household = household
        }

        // The earlier months (no subcategory, so the restaurant figures of the last week stay as they are).
        let startOfThisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        for row in history {
            let month = calendar.date(byAdding: .month, value: -row.monthsAgo, to: startOfThisMonth) ?? startOfThisMonth
            let daysInMonth = calendar.range(of: .day, in: .month, for: month)?.count ?? 28
            let movement = Movement(context: context)
            movement.date = calendar.date(byAdding: .day, value: min(row.day, daysInMonth) - 1, to: month)
            movement.kind = row.kind
            movement.amountCents = row.cents
            movement.category = row.category
            movement.note = row.note
            movement.account = row.onCard ? card : main
            movement.author = gian
            movement.household = household
        }

        // Goal
        let goal = Goal(context: context)
        goal.name = "Vacanza"
        goal.targetCents = 300_000
        goal.savedCents = 186_000
        goal.deadline = daysFromNow(150)
        goal.household = household

        // A planned purchase: a fridge in installments, not counted anywhere until it is activated.
        let plan = PlannedPurchase(context: context)
        plan.name = "Frigorifero"
        plan.payment = .installments
        plan.installmentCount = 12
        plan.installmentCents = 8_500
        plan.priceCents = 102_000
        plan.startDate = calendar.startOfDay(for: daysFromNow(20))
        plan.household = household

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

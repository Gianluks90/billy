//
//  MovementDraft.swift
//  billy
//

import CoreData
import Foundation

/// The values being typed in the movement form: quick add, editing a movement, and editing or creating a
/// recurring payment (a movement that repeats). Nothing touches Core Data until `commit`, so cancelling the
/// form leaves no trace, not even a new subcategory.
struct MovementDraft {
    /// What the user picked for the subcategory.
    enum SubcategoryChoice: Hashable {
        case none
        case existing(Subcategory)
        /// A subcategory to create when the movement is saved.
        case new(String)
    }

    enum ValidationError: Error, Equatable {
        case invalidAmount
        case missingAccount
        case missingDestination
        case sameAccount
        case differentCurrencies
        case transfersCannotRepeat
        case endBeforeStart

        var message: LocalizedStringResource {
            switch self {
            case .invalidAmount: "Scrivi un importo maggiore di zero, come 12,50."
            case .missingAccount: "Scegli il conto."
            case .missingDestination: "Scegli il conto di destinazione."
            case .sameAccount: "Il conto di partenza e quello di arrivo devono essere diversi."
            case .differentCurrencies: "I due conti hanno valute diverse: per ora non si può trasferire tra loro."
            case .transfersCannotRepeat: "Un trasferimento non si può ripetere: la ripetizione vale per spese ed entrate."
            case .endBeforeStart: "La data di fine non può venire prima della data del pagamento."
            }
        }
    }

    var kind: MovementKind {
        didSet {
            guard kind != oldValue else { return }
            // Money coming in is never written down by itself (it may not have arrived): the user confirms it.
            // Going back to an expense turns the automatic booking on again, like for any new recurring payment.
            if kind == .income { autoBook = false } else if oldValue == .income, kind == .expense { autoBook = true }
            if !CategoryCode.categories(for: kind).contains(category) {
                category = CategoryCode.defaultCategory(for: kind)
            }
            if kind == .transfer {
                subcategory = .none
                repeatFrequency = nil
            } else {
                destinationAccount = nil
            }
        }
    }

    var amountText = ""

    var category: CategoryCode {
        didSet {
            // A subcategory belongs to one category: switching category drops it.
            if case .existing(let existing) = subcategory, existing.parentCategory != category {
                subcategory = .none
            } else if case .new = subcategory, category != oldValue {
                subcategory = .none
            }
        }
    }

    var subcategory: SubcategoryChoice = .none
    var account: Account?
    var destinationAccount: Account?
    /// The date of the movement; for a recurring payment, its (next) due date.
    var date: Date
    /// The note of a movement; for a recurring payment, its name ("Affitto").
    var note = ""
    var author: Person?

    // MARK: Repetition

    /// nil means a one-off movement. Otherwise this is a recurring payment: it repeats every
    /// `repeatInterval` weeks, months or years, starting from `date`.
    var repeatFrequency: RecurrenceFrequency?
    var repeatInterval = 1
    var hasEndDate = false
    var endDate: Date
    /// When there is an end, it can be given as a date (`endDate`) or as how many payments are left
    /// (`paymentCount`, this one included), which is what a bill or an installment plan usually says.
    /// Either way only the END DATE is saved: the count is just a comfortable way to type it.
    var endsByCount = false
    var paymentCount = 3
    /// The user's explicit choice: write each payment down by itself when it falls due, or wait for them.
    /// New recurring payments start with it on; existing rules keep what they had.
    var autoBook = true

    var isRepeating: Bool { repeatFrequency != nil }

    // MARK: How it ends

    enum EndChoice: Hashable {
        case never
        case afterPayments
        case onDate
    }

    /// What the form's "Finisce" picker shows. Switching keeps what the user had already said: from a date to a
    /// count it becomes the number of payments up to that date, and the other way round the date of the last one.
    var endChoice: EndChoice {
        get { !hasEndDate ? .never : (endsByCount ? .afterPayments : .onDate) }
        set { setEnd(newValue) }
    }

    mutating func setEnd(_ choice: EndChoice, calendar: Calendar = .current) {
        switch choice {
        case .never:
            hasEndDate = false
        case .afterPayments:
            if hasEndDate, !endsByCount, let count = paymentsUntilEnd(calendar: calendar), count >= 1 { paymentCount = count }
            hasEndDate = true
            endsByCount = true
        case .onDate:
            if hasEndDate, endsByCount, let last = lastPaymentDate(calendar: calendar) { endDate = last }
            hasEndDate = true
            endsByCount = false
        }
    }

    /// The date saved as the end: the one typed, or the date of the last payment when it is given as a count.
    /// Nil when it never ends.
    func resolvedEndDate(calendar: Calendar = .current) -> Date? {
        guard hasEndDate else { return nil }
        return endsByCount ? lastPaymentDate(calendar: calendar) : calendar.startOfDay(for: endDate)
    }

    /// The date of the last payment when the end is a count (this payment is the first one).
    func lastPaymentDate(calendar: Calendar = .current) -> Date? {
        schedule(calendar: calendar)?.dateOfPayment(paymentCount, from: date, calendar: calendar)
    }

    /// How many payments there are from this one to the end date, this one included.
    func paymentsUntilEnd(calendar: Calendar = .current) -> Int? {
        guard hasEndDate, let schedule = schedule(calendar: calendar) else { return nil }
        let end = endsByCount ? (lastPaymentDate(calendar: calendar) ?? endDate) : endDate
        return schedule.paymentCount(from: date, through: end, calendar: calendar)
    }

    /// A new movement: an expense today, from the first account that counts as liquid, by the current person.
    init(household: Household, now: Date = .now, calendar: Calendar = .current) {
        kind = .expense
        category = CategoryCode.defaultCategory(for: .expense)
        date = now
        endDate = calendar.date(byAdding: .year, value: 1, to: now) ?? now
        let accounts = household.sortedAccounts
        account = accounts.first { !$0.isSavings } ?? accounts.first
        author = household.currentPerson
    }

    /// An existing movement, to edit.
    init(movement: Movement, locale: Locale = .current, calendar: Calendar = .current) {
        kind = movement.kind
        category = movement.kind == .transfer ? CategoryCode.defaultCategory(for: .transfer) : movement.category
        amountText = Money(cents: movement.amountCents).inputText(locale: locale)
        subcategory = movement.subcategory.map { .existing($0) } ?? .none
        account = movement.account
        destinationAccount = movement.destinationAccount
        date = movement.date ?? .now
        endDate = calendar.date(byAdding: .year, value: 1, to: movement.date ?? .now) ?? .now
        note = movement.note ?? ""
        author = movement.author
    }

    /// An existing recurring payment, to edit.
    init(rule: RecurringRule, now: Date = .now, locale: Locale = .current, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        kind = rule.kind
        category = rule.category
        amountText = rule.amount.inputText(locale: locale)
        subcategory = rule.subcategory.map { .existing($0) } ?? .none
        account = rule.account
        // A finished rule has no next due date: start again from its end date (or today).
        date = rule.nextDueDate ?? rule.endDate ?? today
        note = rule.name ?? ""
        author = rule.household?.currentPerson
        repeatFrequency = rule.frequency
        repeatInterval = max(1, Int(rule.interval))
        autoBook = rule.autoBook
        hasEndDate = rule.endDate != nil
        endDate = rule.endDate ?? (calendar.date(byAdding: .year, value: 1, to: rule.nextDueDate ?? today) ?? today)
        // An end that falls exactly on a payment reads best as "how many are left": show it that way.
        // Any other end (or a finished rule) stays a date.
        if let end = rule.endDate, let next = rule.nextDueDate {
            let count = rule.schedule.paymentCount(from: next, through: end, calendar: calendar)
            let last = rule.schedule.dateOfPayment(count, from: next, calendar: calendar)
            if count >= 1, calendar.isDate(last, inSameDayAs: end) {
                endsByCount = true
                paymentCount = count
            }
        }
    }

    /// The schedule described by the repeat fields (nil for a one-off movement).
    func schedule(calendar: Calendar = .current) -> RecurrenceSchedule? {
        repeatFrequency.map {
            RecurrenceSchedule(frequency: $0, interval: repeatInterval, dayOfMonth: calendar.component(.day, from: date))
        }
    }

    /// What a recurring payment is called: the note, otherwise the subcategory, otherwise the category.
    func ruleName() -> String {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch subcategory {
        case .existing(let existing): if let name = existing.name, !name.isEmpty { return name }
        case .new(let name): return name
        case .none: break
        }
        return String(localized: category.title)
    }

    // MARK: Validation

    /// The amount if everything is valid, otherwise the first problem found.
    func validated(locale: Locale = .current, calendar: Calendar = .current) throws -> Money {
        guard let account else { throw ValidationError.missingAccount }
        let currency = account.currencyCode ?? Money.defaultCurrencyCode
        guard let amount = Money(input: amountText, currencyCode: currency, locale: locale), amount.cents > 0 else {
            throw ValidationError.invalidAmount
        }
        if kind == .transfer {
            guard let destinationAccount else { throw ValidationError.missingDestination }
            guard destinationAccount != account else { throw ValidationError.sameAccount }
            guard (destinationAccount.currencyCode ?? Money.defaultCurrencyCode) == currency else {
                throw ValidationError.differentCurrencies
            }
        }
        if isRepeating {
            guard kind != .transfer else { throw ValidationError.transfersCannotRepeat }
            // A count can't end before the start (the form keeps it at 1 or more); only a typed date can.
            if hasEndDate, !endsByCount, calendar.startOfDay(for: endDate) < calendar.startOfDay(for: date) {
                throw ValidationError.endBeforeStart
            }
        }
        return amount
    }

    // MARK: Saving

    /// What the draft is being saved into.
    enum Target {
        /// A new movement, or a new recurring payment if the draft repeats.
        case newItem
        case movement(Movement)
        case rule(RecurringRule)
    }

    /// What `commit` created or changed.
    struct Committed {
        var movement: Movement?
        var rule: RecurringRule?
    }

    /// Validates and writes the draft. Does not save the context.
    ///
    /// A new draft that repeats creates a recurring payment. If its date is today or in the past, the first payment
    /// is also written down right away (like paying it now) and the rule moves on to the next due date; with a
    /// future date the payment is only scheduled.
    @discardableResult
    func commit(
        _ target: Target,
        in household: Household,
        context: NSManagedObjectContext,
        locale: Locale = .current,
        now: Date = .now,
        calendar: Calendar = .current
    ) throws -> Committed {
        // Validate before creating anything: nothing is inserted if the values are not good.
        _ = try validated(locale: locale, calendar: calendar)

        switch target {
        case .movement(let movement):
            try apply(to: movement, in: household, context: context, locale: locale)
            return Committed(movement: movement)

        case .rule(let rule):
            try applyRule(to: rule, in: household, context: context, locale: locale, calendar: calendar)
            return Committed(rule: rule)

        case .newItem where isRepeating:
            let rule = RecurringRule(context: context)
            try applyRule(to: rule, in: household, context: context, locale: locale, calendar: calendar)
            var booked: Movement?
            if calendar.startOfDay(for: date) <= calendar.startOfDay(for: now) {
                booked = try RecurrenceBooking.book(rule, in: context, author: author, calendar: calendar)
            }
            return Committed(movement: booked, rule: rule)

        case .newItem:
            let movement = Movement(context: context)
            try apply(to: movement, in: household, context: context, locale: locale)
            return Committed(movement: movement)
        }
    }

    /// Writes the draft into `movement` (new or existing). Does not save the context.
    func apply(
        to movement: Movement,
        in household: Household,
        context: NSManagedObjectContext,
        locale: Locale = .current
    ) throws {
        let amount = try validated(locale: locale)

        movement.kind = kind
        movement.amountCents = amount.cents
        movement.category = kind == .transfer ? CategoryCode.defaultCategory(for: .transfer) : category
        movement.date = date
        movement.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        movement.account = account
        movement.destinationAccount = kind == .transfer ? destinationAccount : nil
        movement.author = author
        movement.household = household
        movement.subcategory = resolvedSubcategory(in: household, context: context)
    }

    /// Writes the draft into a recurring payment (new or existing). Does not save the context.
    func applyRule(
        to rule: RecurringRule,
        in household: Household,
        context: NSManagedObjectContext,
        locale: Locale = .current,
        calendar: Calendar = .current
    ) throws {
        let amount = try validated(locale: locale, calendar: calendar)
        guard let schedule = schedule(calendar: calendar) else { throw ValidationError.invalidAmount }

        rule.name = ruleName()
        rule.kind = kind
        rule.amountCents = amount.cents
        rule.category = category
        rule.subcategory = resolvedSubcategory(in: household, context: context)
        rule.account = account
        rule.frequency = schedule.frequency
        rule.interval = Int16(clamping: schedule.interval)
        rule.autoBook = autoBook
        rule.dayOfMonth = Int16(schedule.dayOfMonth)
        rule.nextDueDate = calendar.startOfDay(for: date)
        rule.endDate = resolvedEndDate(calendar: calendar)
        rule.household = household
    }

    /// The chosen subcategory, creating it if it is new. Transfers have none.
    private func resolvedSubcategory(in household: Household, context: NSManagedObjectContext) -> Subcategory? {
        guard kind != .transfer else { return nil }
        switch subcategory {
        case .none:
            return nil
        case .existing(let existing):
            return existing
        case .new(let name):
            return household.subcategory(named: name, in: category)
                ?? Subcategory.make(name: name, parent: category, in: household, context: context)
        }
    }
}

extension Household {
    /// The user's subcategory with this name under this category, if it exists.
    func subcategory(named name: String, in category: CategoryCode) -> Subcategory? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ((subcategories as? Set<Subcategory>) ?? []).first {
            $0.parentCategory == category && ($0.name ?? "").lowercased() == wanted
        }
    }

    /// The user's subcategories of a category, by name.
    func subcategories(of category: CategoryCode) -> [Subcategory] {
        ((subcategories as? Set<Subcategory>) ?? [])
            .filter { $0.parentCategory == category }
            .sorted { ($0.name ?? "") < ($1.name ?? "") }
    }
}

extension Subcategory {
    /// Creates a subcategory in the household (it is saved with the rest of the context).
    static func make(
        name: String,
        parent: CategoryCode,
        in household: Household,
        context: NSManagedObjectContext
    ) -> Subcategory {
        let subcategory = Subcategory(context: context)
        subcategory.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        subcategory.parentCategory = parent
        subcategory.household = household
        return subcategory
    }
}

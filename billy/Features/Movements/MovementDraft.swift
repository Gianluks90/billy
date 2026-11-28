//
//  MovementDraft.swift
//  billy
//

import CoreData
import Foundation

/// The values being typed in the movement form (quick add and edit). Nothing touches Core Data until
/// `apply(to:in:)`, so cancelling the form leaves no trace, not even a new subcategory.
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

        var message: LocalizedStringResource {
            switch self {
            case .invalidAmount: "Scrivi un importo maggiore di zero, come 12,50."
            case .missingAccount: "Scegli il conto."
            case .missingDestination: "Scegli il conto di destinazione."
            case .sameAccount: "Il conto di partenza e quello di arrivo devono essere diversi."
            case .differentCurrencies: "I due conti hanno valute diverse: per ora non si può trasferire tra loro."
            }
        }
    }

    var kind: MovementKind {
        didSet {
            guard kind != oldValue else { return }
            if !CategoryCode.categories(for: kind).contains(category) {
                category = CategoryCode.defaultCategory(for: kind)
            }
            if kind == .transfer { subcategory = .none } else { destinationAccount = nil }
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
    var date: Date
    var note = ""
    var author: Person?

    /// A new movement: an expense today, from the first account that counts as liquid, by the current person.
    init(household: Household, now: Date = .now) {
        kind = .expense
        category = CategoryCode.defaultCategory(for: .expense)
        date = now
        let accounts = household.sortedAccounts
        account = accounts.first { !$0.isSavings } ?? accounts.first
        author = household.currentPerson
    }

    /// An existing movement, to edit.
    init(movement: Movement, locale: Locale = .current) {
        kind = movement.kind
        category = movement.kind == .transfer ? CategoryCode.defaultCategory(for: .transfer) : movement.category
        amountText = Money(cents: movement.amountCents).inputText(locale: locale)
        subcategory = movement.subcategory.map { .existing($0) } ?? .none
        account = movement.account
        destinationAccount = movement.destinationAccount
        date = movement.date ?? .now
        note = movement.note ?? ""
        author = movement.author
    }

    // MARK: Validation

    /// The amount if everything is valid, otherwise the first problem found.
    func validated(locale: Locale = .current) throws -> Money {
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
        return amount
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

        switch (kind, subcategory) {
        case (.transfer, _), (_, .none):
            movement.subcategory = nil
        case (_, .existing(let existing)):
            movement.subcategory = existing
        case (_, .new(let name)):
            movement.subcategory = household.subcategory(named: name, in: category)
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

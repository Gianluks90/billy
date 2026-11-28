//
//  AccountDraft.swift
//  billy
//

import CoreData
import Foundation

/// The values being typed in the account form. Nothing touches Core Data until `apply(to:)`,
/// so cancelling the form leaves no trace.
struct AccountDraft {
    var name = ""
    var kind: AccountKind = .bank
    /// What the user types as the account's CURRENT balance, without sign (empty means 0). A leading "-" is
    /// still understood (a Mac keyboard has it), but the numeric keypad on iPhone has no minus: use `isOverdrawn`.
    var balanceText = ""
    /// The balance is negative (a card with debt, an overdraft).
    var isOverdrawn = false
    /// Savings are left out of the "liquid" money used by the Home sentence.
    var isSavings = false
    let currencyCode: String

    enum ValidationError: Error, Equatable {
        case missingName
        case invalidBalance

        var message: LocalizedStringResource {
            switch self {
            case .missingName: "Dai un nome al conto."
            case .invalidBalance: "Il saldo non è valido. Scrivi un importo come 1.250,50."
            }
        }
    }

    /// A new account, in the household's currency.
    init(currencyCode: String = Money.defaultCurrencyCode) {
        self.currencyCode = currencyCode
    }

    /// An existing account: the form shows its current balance.
    init(account: Account, locale: Locale = .current) {
        name = account.name ?? ""
        kind = account.kind
        isSavings = account.isSavings
        currencyCode = account.currencyCode ?? Money.defaultCurrencyCode
        let balance = account.balance
        isOverdrawn = balance.isNegative
        balanceText = balance.inputText(locale: locale) // magnitude only: the sign is `isOverdrawn`
    }

    /// The typed name and balance, or why they are not valid.
    func validated(locale: Locale = .current) throws -> (name: String, balance: Money) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw ValidationError.missingName }

        var text = balanceText.trimmingCharacters(in: .whitespaces)
        var isNegative = isOverdrawn
        if let first = text.first, first == "-" || first == "−" {
            isNegative = true
            text.removeFirst()
        }
        if text.isEmpty { return (trimmedName, .zero(currencyCode)) }

        guard let magnitude = Money(input: text, currencyCode: currencyCode, locale: locale) else {
            throw ValidationError.invalidBalance
        }
        return (trimmedName, isNegative ? -magnitude : magnitude)
    }

    /// Writes the draft into `account`. For an existing account the typed balance is the NEW current balance:
    /// the initial balance is moved so that the movements keep adding up to it ("reconciling").
    func apply(to account: Account, locale: Locale = .current) throws {
        let (trimmedName, balance) = try validated(locale: locale)
        // What movements have added so far, measured before touching anything.
        let movementsEffect = account.balance.cents - account.initialBalanceCents

        account.name = trimmedName
        account.kind = kind
        account.isSavings = isSavings
        account.currencyCode = currencyCode
        account.initialBalanceCents = balance.cents - movementsEffect
    }
}

//
//  Money.swift
//  billy
//

import Foundation

/// An amount of money: integer minor units (cents) plus an ISO 4217 currency code.
/// Never a `Double`: floating point can't represent 0.10 exactly, integers can.
/// It's a value type, like a frozen object in JS: every operation returns a new one.
///
/// Two decimal places are assumed (EUR, USD, GBP...). Currencies without minor units
/// (e.g. JPY) are out of scope for now.
nonisolated struct Money: Hashable, Sendable, Codable {
    var cents: Int64
    var currencyCode: String

    init(cents: Int64, currencyCode: String = Money.defaultCurrencyCode) {
        self.cents = cents
        self.currencyCode = currencyCode
    }

    static let defaultCurrencyCode = "EUR"

    static func zero(_ currencyCode: String = defaultCurrencyCode) -> Money {
        Money(cents: 0, currencyCode: currencyCode)
    }

    var isZero: Bool { cents == 0 }
    var isNegative: Bool { cents < 0 }

    /// Exact decimal value (e.g. 1250 cents -> 12.5), handy for formatting.
    var decimalValue: Decimal { Decimal(cents) / 100 }

    /// Localized currency string, e.g. "1.234,50 €" in it_IT. Sign is included for negatives.
    func formatted(locale: Locale = .current) -> String {
        decimalValue.formatted(.currency(code: currencyCode).locale(locale))
    }

    // MARK: Arithmetic

    // Mixing currencies is a programming error (there is no conversion), so it traps.
    static func + (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currencyCode == rhs.currencyCode, "Cannot add different currencies")
        return Money(cents: lhs.cents + rhs.cents, currencyCode: lhs.currencyCode)
    }

    static func - (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currencyCode == rhs.currencyCode, "Cannot subtract different currencies")
        return Money(cents: lhs.cents - rhs.cents, currencyCode: lhs.currencyCode)
    }

    static prefix func - (value: Money) -> Money {
        Money(cents: -value.cents, currencyCode: value.currencyCode)
    }

    static func += (lhs: inout Money, rhs: Money) { lhs = lhs + rhs }
    static func -= (lhs: inout Money, rhs: Money) { lhs = lhs - rhs }
}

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

    enum SignDisplay: Sendable {
        /// Only negative amounts get a sign ("−€ 42").
        case negativeOnly
        /// Positive amounts get "+" too ("+€ 1.900"); zero never has a sign.
        case always
    }

    /// Display format used in the UI: symbol first, no decimals when the amount is whole
    /// ("€ 12.480", "€ 42", but "€ 123,45"). Thousands are always grouped, even for 4 digits
    /// (Italian CLDR would write "1860"), so "€ 1.860" matches the design.
    func formattedCompact(signDisplay: SignDisplay = .negativeOnly, locale: Locale = .current) -> String {
        let sign: String = if cents < 0 {
            "−"
        } else if signDisplay == .always, cents > 0 {
            "+"
        } else {
            ""
        }

        let whole = String(cents.magnitude / 100)
        let fraction = cents.magnitude % 100
        let groupingSeparator = locale.groupingSeparator ?? "."
        let decimalSeparator = locale.decimalSeparator ?? ","

        // Insert the separator every 3 digits, counting from the right.
        var grouped = ""
        for (offset, digit) in whole.reversed().enumerated() {
            if offset > 0, offset % 3 == 0 { grouped.append(contentsOf: groupingSeparator.reversed()) }
            grouped.append(digit)
        }
        var number = String(grouped.reversed())
        if fraction != 0 {
            number += decimalSeparator + (fraction < 10 ? "0\(fraction)" : "\(fraction)")
        }

        // Non-breaking space so the symbol never ends up alone on a line.
        return "\(sign)\(Self.currencySymbol(for: currencyCode, locale: locale))\u{00A0}\(number)"
    }

    /// "€" for "EUR" (as written in the given locale).
    static func currencySymbol(for code: String, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = code
        return formatter.currencySymbol ?? code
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

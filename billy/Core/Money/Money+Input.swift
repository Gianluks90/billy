//
//  Money+Input.swift
//  billy
//

import Foundation

extension Money {
    /// Biggest number of digits before the decimal separator: keeps the cents safely inside `Int64`.
    private static let maxWholeDigits = 12

    /// Reads an amount typed by the user ("12,50", "1.250", "1.250,50", "0,5") into exact cents, without ever
    /// going through `Double`. Returns nil for anything that is not a plain positive amount (signs, letters,
    /// more than 2 decimals, empty text).
    ///
    /// Rules for the separators:
    /// - with both "." and ",", the last one is the decimal separator and the other one groups thousands;
    /// - with a single separator followed by 1 or 2 digits, it is the decimal separator ("12,5" is 12.50);
    /// - with a single separator followed by exactly 3 digits, it is a thousands separator only if it is the
    ///   locale's grouping separator ("1.250" is 1250 in Italian), otherwise the input is rejected.
    init?(input: String, currencyCode: String = Money.defaultCurrencyCode, locale: Locale = .current) {
        let text = input.filter { !$0.isWhitespace }
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }) else {
            return nil
        }

        let separators = text.filter { $0 == "." || $0 == "," }
        var whole = text.filter(\.isNumber)
        var fraction = ""

        if let last = text.lastIndex(where: { $0 == "." || $0 == "," }) {
            let separator = text[last]
            let after = text[text.index(after: last)...]
            let kinds = Set(separators)

            if kinds.count == 2 {
                // Mixed: the last separator is the decimal one, the other one must group thousands correctly.
                guard after.count <= 2, after.allSatisfy(\.isNumber) else { return nil }
                let grouping: Character = separator == "." ? "," : "."
                let groups = text[..<last].split(separator: grouping, omittingEmptySubsequences: false)
                guard groups.allSatisfy({ !$0.contains(separator) }),
                      groups.dropFirst().allSatisfy({ $0.count == 3 }),
                      (1...3).contains(groups[0].count) else { return nil }
                whole = text[..<last].filter(\.isNumber)
                fraction = String(after)
            } else if separators.count == 1, after.count <= 2 {
                whole = text[..<last].filter(\.isNumber)
                fraction = String(after)
            } else if after.count == 3, String(separator) == locale.groupingSeparator {
                // Thousands only: every group must have 3 digits.
                let groups = text.split(separator: separator, omittingEmptySubsequences: false)
                guard groups.dropFirst().allSatisfy({ $0.count == 3 }), (1...3).contains(groups[0].count) else {
                    return nil
                }
            } else {
                return nil
            }
        }

        guard whole.count <= Self.maxWholeDigits, !(whole.isEmpty && fraction.isEmpty) else { return nil }
        let wholeCents = (Int64(whole.isEmpty ? "0" : whole) ?? 0) * 100
        let paddedFraction = fraction.padding(toLength: 2, withPad: "0", startingAt: 0)
        self.init(cents: wholeCents + (Int64(paddedFraction) ?? 0), currencyCode: currencyCode)
    }

    /// The amount as text for an input field, with the locale's decimal separator and no grouping:
    /// 1250 cents become "12,50" in Italian, 1200 become "12".
    func inputText(locale: Locale = .current) -> String {
        let magnitude = cents.magnitude
        let whole = String(magnitude / 100)
        let fraction = magnitude % 100
        guard fraction != 0 else { return whole }
        let separator = locale.decimalSeparator ?? ","
        return whole + separator + (fraction < 10 ? "0\(fraction)" : "\(fraction)")
    }
}

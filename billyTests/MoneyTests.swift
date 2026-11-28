//
//  MoneyTests.swift
//  billyTests
//

import Foundation
import Testing
@testable import billy

struct MoneyTests {

    @Test func storesCentsAndCurrency() {
        let money = Money(cents: 123_450, currencyCode: "EUR")
        #expect(money.cents == 123_450)
        #expect(money.currencyCode == "EUR")
        #expect(Money(cents: 1).currencyCode == "EUR")
    }

    @Test func zeroAndSignFlags() {
        #expect(Money.zero().isZero)
        #expect(Money.zero("USD").currencyCode == "USD")
        #expect(Money(cents: -1).isNegative)
        #expect(!Money(cents: 1).isNegative)
    }

    @Test func arithmeticIsExactInCents() {
        // With Double, 0.10 + 0.20 != 0.30. With integer cents it is exact.
        let sum = Money(cents: 10) + Money(cents: 20)
        #expect(sum == Money(cents: 30))
        #expect(Money(cents: 1_000) - Money(cents: 1_250) == Money(cents: -250))
        #expect(-Money(cents: 500) == Money(cents: -500))

        var total = Money.zero()
        total += Money(cents: 799)
        total -= Money(cents: 99)
        #expect(total.cents == 700)
    }

    @Test func decimalValueIsExact() {
        #expect(Money(cents: 1_250).decimalValue == Decimal(string: "12.5"))
        #expect(Money(cents: -5).decimalValue == Decimal(string: "-0.05"))
    }

    @Test func formatsWithCurrencyAndLocale() {
        let usd = Money(cents: 123_450, currencyCode: "USD")
        #expect(usd.formatted(locale: Locale(identifier: "en_US")) == "$1,234.50")

        // Italian skips the thousands separator on 4-digit numbers, so use 5 digits.
        let eur = Money(cents: 1_234_567, currencyCode: "EUR").formatted(locale: Locale(identifier: "it_IT"))
        #expect(eur.contains("12.345,67"))
        #expect(eur.contains("€"))

        let negative = Money(cents: -4_200, currencyCode: "USD").formatted(locale: Locale(identifier: "en_US"))
        #expect(negative.contains("-"))
        #expect(negative.contains("42.00"))
    }

    @Test func roundTripsThroughCodable() throws {
        let original = Money(cents: 9_999, currencyCode: "GBP")
        let data = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(Money.self, from: data) == original)
    }
}

//
//  DesignSystemTests.swift
//  billyTests
//

import CoreData
import Foundation
import SwiftUI
import Testing
@testable import billy

struct RGBContrastTests {

    @Test func blackOnWhiteIsTwentyOne() {
        let ratio = RGB(hex: 0x000000).contrastRatio(with: .white)
        #expect(abs(ratio - 21) < 0.001)
        #expect(abs(RGB.white.contrastRatio(with: .white) - 1) < 0.001)
    }

    @Test func parsesHexStrings() {
        #expect(RGB(hexString: "4B2FF0") == RGB(hex: 0x4B2FF0))
        #expect(RGB(hexString: "#FF6A2B") == RGB(hex: 0xFF6A2B))
        #expect(RGB(hexString: "nope") == nil)
        #expect(RGB(hexString: "12345") == nil)
    }

    @Test func mixingBlendsLinearly() {
        let mixed = RGB(hex: 0x000000).mixed(with: .white, amount: 0.5)
        #expect(abs(mixed.red - 0.5) < 0.001)
        #expect(RGB.ink.mixed(with: .white, amount: 0) == .ink)
        #expect(RGB.ink.mixed(with: .white, amount: 1) == .white)
    }

    @Test(arguments: AccentPreset.allCases)
    func onAccentPassesWCAGOnEveryAccent(accent: AccentPreset) {
        #expect(accent.rgb.contrastRatio(with: accent.onAccentRGB) >= 4.5)
    }

    @Test func onAccentPicksTheBetterOfWhiteAndInk() {
        #expect(AccentPreset.violet.onAccentRGB == .white)
        #expect(AccentPreset.orange.onAccentRGB == .ink)
        #expect(AccentPreset.pink.onAccentRGB == .ink)
        #expect(AccentPreset.lime.onAccentRGB == .ink)
    }
}

struct PaletteContrastTests {

    @Test func mutedTextIsReadableOnCardAndBackground() {
        #expect(PaletteRGB.mutedLight.contrastRatio(with: PaletteRGB.cardLight) >= 4.5)
        #expect(PaletteRGB.mutedLight.contrastRatio(with: PaletteRGB.bgLight) >= 4.5)
        #expect(PaletteRGB.mutedDark.contrastRatio(with: PaletteRGB.cardDark) >= 4.5)
        #expect(PaletteRGB.mutedDark.contrastRatio(with: PaletteRGB.bgDark) >= 4.5)
    }

    @Test func positiveAmountsAreReadableOnCards() {
        #expect(PaletteRGB.positiveLight.contrastRatio(with: PaletteRGB.cardLight) >= 4.5)
        #expect(PaletteRGB.positiveDark.contrastRatio(with: PaletteRGB.cardDark) >= 4.5)
    }

    @Test func verdictColorsAreReadableOnCards() {
        #expect(PaletteRGB.cautionLight.contrastRatio(with: PaletteRGB.cardLight) >= 4.5)
        #expect(PaletteRGB.cautionDark.contrastRatio(with: PaletteRGB.cardDark) >= 4.5)
        #expect(PaletteRGB.negativeLight.contrastRatio(with: PaletteRGB.cardLight) >= 4.5)
        #expect(PaletteRGB.negativeDark.contrastRatio(with: PaletteRGB.cardDark) >= 4.5)
    }

    @Test func inkIsReadableOnCards() {
        #expect(PaletteRGB.inkLight.contrastRatio(with: PaletteRGB.cardLight) >= 4.5)
        #expect(PaletteRGB.inkDark.contrastRatio(with: PaletteRGB.cardDark) >= 4.5)
    }

    @Test(arguments: AccentPreset.allCases, [false, true])
    func softBlockSecondaryTextIsReadable(accent: AccentPreset, isDark: Bool) {
        let soft = accent.softRGB(isDark: isDark)
        let ink = isDark ? PaletteRGB.inkDark : PaletteRGB.inkLight
        // Same 75% ink over soft used by BlockCard.
        let secondary = soft.mixed(with: ink, amount: 0.75)
        #expect(secondary.contrastRatio(with: soft) >= 4.5, "\(accent) isDark=\(isDark)")
        #expect(ink.contrastRatio(with: soft) >= 4.5)
    }

    @Test(arguments: AccentPreset.allCases)
    func accentBlockSecondaryTextIsReadable(accent: AccentPreset) {
        // Same 85% onAccent over accent used by BlockCard.
        let secondary = accent.rgb.mixed(with: accent.onAccentRGB, amount: 0.85)
        #expect(secondary.contrastRatio(with: accent.rgb) >= 4.5, "\(accent)")
    }

    @Test func softIsTheAccentOverTheBackground() {
        // Violet at 20% over the light background is the lavender of the design (about #D3CBED).
        let soft = AccentPreset.violet.softRGB(isDark: false)
        #expect(abs(soft.red * 255 - 211) < 1)
        #expect(abs(soft.green * 255 - 203) < 1)
        #expect(abs(soft.blue * 255 - 237) < 1)
        #expect(AccentPreset.softAmount(isDark: false) == 0.20)
        #expect(AccentPreset.softAmount(isDark: true) == 0.26)
    }

    @Test(arguments: CategoryCode.allCases)
    func categoryIconsAreReadableOnTheirTint(category: CategoryCode) {
        let tint = category.tintRGB
        // Icons are graphics: 3:1 is the minimum.
        #expect(tint.contrastRatio(with: tint.readableForeground) >= 3)
    }
}

struct MoneyDisplayTests {
    private let italian = Locale(identifier: "it_IT")

    @Test func compactFormatDropsDecimalsWhenWhole() {
        #expect(Money(cents: 4_200).formattedCompact(locale: italian) == "€\u{00A0}42")
        #expect(Money(cents: 1_248_000).formattedCompact(locale: italian) == "€\u{00A0}12.480")
        #expect(Money(cents: 12_345).formattedCompact(locale: italian) == "€\u{00A0}123,45")
        #expect(Money(cents: 5).formattedCompact(locale: italian) == "€\u{00A0}0,05")
    }

    @Test func compactFormatAlwaysGroupsThousands() {
        // Italian CLDR would write "1860"; the design wants "1.860".
        #expect(Money(cents: 186_000).formattedCompact(locale: italian) == "€\u{00A0}1.860")
        #expect(Money(cents: 300_000).formattedCompact(locale: italian) == "€\u{00A0}3.000")
        #expect(Money(cents: 123_456_700).formattedCompact(locale: italian) == "€\u{00A0}1.234.567")
    }

    @Test func compactFormatSigns() {
        #expect(Money(cents: -4_200).formattedCompact(locale: italian) == "−€\u{00A0}42")
        #expect(Money(cents: 190_000).formattedCompact(signDisplay: .always, locale: italian) == "+€\u{00A0}1.900")
        #expect(Money(cents: 190_000).formattedCompact(locale: italian) == "€\u{00A0}1.900")
        #expect(Money.zero().formattedCompact(signDisplay: .always, locale: italian) == "€\u{00A0}0")
    }
}

struct LivingSentenceTokenTests {

    @Test func splitsWordsAndKeepsPunctuationWithFigures() {
        let tokens = LivingSentence.Token.parse("Oggi **€ 42** e basta, **€ 516**.")
        let texts = tokens.map { $0.runs.map(\.text).joined() }
        #expect(texts == ["Oggi", "€ 42", "e", "basta,", "€ 516."])

        // The figure and the full stop are one unbreakable token.
        let last = tokens[tokens.count - 1]
        #expect(last.runs.map(\.isHighlighted) == [true, false])
        #expect(last.hasLeadingSpace)
        #expect(!tokens[0].hasLeadingSpace)
    }

    @Test func highlightsOnlyTheMarkedText() {
        let tokens = LivingSentence.Token.parse("a **b** c")
        #expect(tokens.map { $0.runs.contains { $0.isHighlighted } } == [false, true, false])
    }

    @Test func emptyMarkupHasNoTokens() {
        #expect(LivingSentence.Token.parse("").isEmpty)
    }
}

@MainActor
struct ThemeStoreTests {

    @Test func defaultsAreVioletAndSystem() {
        let theme = ThemeStore()
        #expect(theme.accent == .violet)
        #expect(theme.appearance == .system)
        #expect(theme.preferredColorScheme == nil)
    }

    @Test func appearanceMapsToColorScheme() {
        let theme = ThemeStore(appearance: .dark)
        #expect(theme.preferredColorScheme == .dark)
        theme.appearance = .light
        #expect(theme.preferredColorScheme == .light)
    }

    @Test func choicesArePersistedAndReloaded() throws {
        let suiteName = "billy.tests.theme.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = ThemeStore(defaults: defaults)
        first.accent = .lime
        first.appearance = .dark

        let second = ThemeStore(defaults: defaults)
        #expect(second.accent == .lime)
        #expect(second.appearance == .dark)
    }

    @Test func storeWithoutDefaultsDoesNotPersist() throws {
        let suiteName = "billy.tests.theme.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let theme = ThemeStore()
        theme.accent = .pink
        #expect(ThemeStore(defaults: defaults).accent == .violet)
    }
}

@MainActor
struct HomeSnapshotTests {

    private func snapshot() throws -> HomeSnapshot {
        let context = PersistenceController.preview.viewContext
        let household = try #require(try context.fetch(Household.fetchRequest()).first)
        return HomeSnapshot(household: household)
    }

    @Test func totalAddsUpAllAccounts() throws {
        let snapshot = try snapshot()
        #expect(snapshot.total == Money(cents: 1_248_000))
        #expect(snapshot.accountCount == 4)
    }

    @Test func peopleAreSortedAndTheFirstIsTheUser() throws {
        let snapshot = try snapshot()
        #expect(snapshot.people.map(\.name) == ["Gian", "Marta"])
        #expect(snapshot.userName == "Gian")
    }

    @Test func nextDueIsTheRentInThreeDays() throws {
        let nextDue = try #require(try snapshot().nextDue)
        #expect(nextDue.name == "Affitto")
        #expect(nextDue.amount == Money(cents: 78_000))
        #expect(nextDue.daysUntil == 3)
    }

    @Test func goalIsSixtyTwoPercent() throws {
        let goal = try #require(try snapshot().goal)
        #expect(goal.name == "Vacanza")
        #expect(goal.saved == Money(cents: 186_000))
        #expect(goal.target == Money(cents: 300_000))
        #expect(goal.percent == 62)
    }

    @Test func restaurantNudgeAddsUpTheWeek() throws {
        let nudge = try #require(try snapshot().nudge)
        #expect(nudge.subcategory == "Ristorante")
        #expect(nudge.spentCents == 18_600)
        #expect(nudge.thresholdCents == 12_000)
        guard case .overThreshold = nudge.kind else {
            Issue.record("The sample restaurant rule is over its threshold, not a suggestion")
            return
        }
    }

    @Test func theSentenceFiguresComeFromTheCycleOrTheMonth() throws {
        let household = try #require(try PersistenceController.preview.viewContext.fetch(Household.fetchRequest()).first)
        let snapshot = HomeSnapshot(household: household)
        switch PayCycleSnapshot.state(for: household) {
        case .running(let cycle):
            #expect(snapshot.period == .untilPayDay(cycle.end))
            #expect(snapshot.spendToday.cents == cycle.spendTodayCents)
            #expect(snapshot.leftInPeriod.cents == cycle.leftCents)
        case .waitingForPay:
            #expect(snapshot.period == .waitingForPay)
        case .none:
            let budget = MonthBudget.make(from: ForecastSnapshot.input(for: household), now: .now)
            #expect(snapshot.period == .untilEndOfMonth)
            #expect(snapshot.spendToday.cents == budget.spendTodayCents)
            #expect(snapshot.leftInPeriod.cents == budget.leftThisMonthCents)
        }
    }
}

@MainActor
struct AccountBalanceTests {

    @Test func balanceFollowsExpensesIncomeAndTransfers() {
        let context = PersistenceController.preview.viewContext
        let source = Account(context: context)
        source.initialBalanceCents = 100_000
        let destination = Account(context: context)
        destination.initialBalanceCents = 50_000

        func add(_ kind: MovementKind, _ cents: Int64, from account: Account, to other: Account? = nil) -> Movement {
            let movement = Movement(context: context)
            movement.kind = kind
            movement.amountCents = cents
            movement.account = account
            movement.destinationAccount = other
            return movement
        }
        let movements = [
            add(.expense, 2_500, from: source),
            add(.income, 10_000, from: source),
            add(.transfer, 30_000, from: source, to: destination)
        ]

        // 100.000 - 2.500 + 10.000 - 30.000
        #expect(source.balance.cents == 77_500)
        // 50.000 + 30.000
        #expect(destination.balance.cents == 80_000)
        _ = movements
    }
}

/// What an account's balance counts: what has happened up to today, not what is only planned.
@MainActor
struct PlannedBalanceTests {
    /// A context of its own: the shared sample one is rolled back by other tests running at the same time,
    /// which would wipe objects that are not saved yet. It reuses the app's model (loading it twice aborts).
    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func day(_ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour)) ?? .distantPast
    }

    @Test func onlyAMovementAfterTodayIsPlanned() throws {
        let context = try makeContext()
        func movement(on date: Date?) -> Movement {
            let movement = Movement(context: context)
            movement.date = date
            return movement
        }
        let today = day(15, hour: 8)

        #expect(!movement(on: day(10)).isPlanned(asOf: today, calendar: calendar)) // past
        #expect(!movement(on: day(15, hour: 23)).isPlanned(asOf: today, calendar: calendar)) // later today
        #expect(!movement(on: nil).isPlanned(asOf: today, calendar: calendar)) // no date
        #expect(movement(on: day(16)).isPlanned(asOf: today, calendar: calendar)) // tomorrow
        // And it stops being planned when its day comes.
        #expect(!movement(on: day(16)).isPlanned(asOf: day(16, hour: 7), calendar: calendar))
    }

    @Test func aFutureMovementDoesNotMoveTheBalanceUntilItsDay() throws {
        let context = try makeContext()
        let source = Account(context: context)
        source.initialBalanceCents = 100_000
        let destination = Account(context: context)
        destination.initialBalanceCents = 50_000

        func add(_ kind: MovementKind, _ cents: Int64, on date: Date?, to other: Account? = nil) -> Movement {
            let movement = Movement(context: context)
            movement.kind = kind
            movement.amountCents = cents
            movement.date = date
            movement.account = source
            movement.destinationAccount = other
            return movement
        }
        let movements = [
            add(.expense, 2_500, on: day(10)), // past
            add(.expense, 1_000, on: day(15, hour: 23)), // later today: counts
            add(.expense, 4_000, on: day(16)), // tomorrow: planned
            add(.income, 7_000, on: day(20)), // planned
            add(.transfer, 30_000, on: day(18), to: destination), // planned, on both sides
            add(.expense, 500, on: nil) // no date: counts, as it always did
        ]

        let today = day(15, hour: 8)
        // 100.000 - 2.500 - 1.000 - 500
        #expect(source.balance(asOf: today, calendar: calendar).cents == 96_000)
        #expect(destination.balance(asOf: today, calendar: calendar).cents == 50_000)

        // Once the days pass, the planned ones count: 96.000 - 4.000 + 7.000 - 30.000.
        let later = day(21)
        #expect(source.balance(asOf: later, calendar: calendar).cents == 69_000)
        #expect(destination.balance(asOf: later, calendar: calendar).cents == 80_000)

        movements.forEach(context.delete)
        context.delete(source)
        context.delete(destination)
    }
}

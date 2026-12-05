//
//  ExaggerationTests.swift
//  billyTests
//

import CoreData
import Foundation
import Testing
@testable import billy

/// When Billy notices that spending went up, and what the user's answers do.
@MainActor
struct ExaggerationTests {
    /// Weeks start on Monday, in UTC: the same answer on every machine.
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    /// Wednesday 2 December 2026, noon. This week started on Monday 30 November.
    private var now: Date { date(2026, 12, 2, hour: 12) }
    private var thisWeekStart: Date { date(2026, 11, 30) }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    private func weekStart(back weeks: Int) -> Date {
        calendar.date(byAdding: .weekOfYear, value: -weeks, to: thisWeekStart) ?? thisWeekStart
    }

    private func sample(_ euros: Int, weeksBack: Int, day: Int = 2, category: CategoryCode = .cibo) -> ExaggerationSample {
        let start = weekStart(back: weeksBack)
        return ExaggerationSample(
            date: calendar.date(byAdding: .day, value: day, to: start) ?? start,
            cents: Int64(euros) * 100,
            category: category,
            subcategory: nil,
            currencyCode: "EUR"
        )
    }

    /// Eight weeks of the same weekly spending, then this week's.
    private func history(weekly: Int, category: CategoryCode = .cibo) -> [ExaggerationSample] {
        (1...8).map { sample(weekly, weeksBack: $0, category: category) }
    }

    private func detect(
        _ samples: [ExaggerationSample],
        rules: [ExaggerationRuleInfo] = [],
        answered: Set<String> = [],
        special: Set<Date> = []
    ) -> Exaggeration? {
        ExaggerationDetector.detect(
            samples: samples, rules: rules, answeredKeys: answered, specialWeekStarts: special,
            currencyCode: "EUR", now: now, calendar: calendar
        )
    }

    // MARK: Suggestions

    @Test func spendingFarAboveTheUsualIsNoticed() throws {
        let found = try #require(detect(history(weekly: 40) + [sample(100, weeksBack: 0)]))

        #expect(found.kind == .suggestion)
        #expect(found.category == .cibo)
        #expect(found.spentCents == 10_000)
        #expect(found.usualCents == 4_000)
        #expect(found.periodStart == thisWeekStart)
    }

    @Test func aModerateRiseIsLeftAlone() {
        // 60 against a usual 40: 1.5 times, under 1.8.
        #expect(detect(history(weekly: 40) + [sample(60, weeksBack: 0)]) == nil)
    }

    @Test func theRatioIsExactlyOnePointEight() {
        #expect(detect(history(weekly: 50) + [sample(90, weeksBack: 0)]) != nil)
        #expect(detect(history(weekly: 50) + [sample(89, weeksBack: 0)]) == nil)
    }

    @Test func aTinyRiseIsNoiseWhateverTheRatio() {
        // 5 -> 10 euros is double, but only 5 euros more.
        #expect(detect(history(weekly: 5) + [sample(10, weeksBack: 0)]) == nil)
    }

    @Test func essentialSpendingIsNeverJudged() {
        #expect(detect(history(weekly: 40, category: .casa) + [sample(400, weeksBack: 0, category: .casa)]) == nil)
        #expect(detect(history(weekly: 40, category: .salute) + [sample(400, weeksBack: 0, category: .salute)]) == nil)
        #expect(detect(history(weekly: 40, category: .finanziamenti) + [sample(400, weeksBack: 0, category: .finanziamenti)]) == nil)
    }

    @Test func aNewUserHasNoUsualYet() {
        // Only two weeks of data, even with a big jump.
        let recent = [sample(40, weeksBack: 2), sample(40, weeksBack: 1), sample(300, weeksBack: 0)]
        #expect(detect(recent) == nil)
    }

    @Test func aCategoryWithoutHistoryIsNotCompared() {
        // The app has months of data, but never any svago: nothing to call "usual".
        let samples = history(weekly: 40) + [sample(300, weeksBack: 0, category: .svago)]
        #expect(detect(samples)?.category != .svago)
    }

    @Test func weeksBeforeTheFirstMovementAreNotZeros() throws {
        // Data from 4 weeks ago only: those 4 weeks are the whole history, no phantom zeros.
        let samples = (1...4).map { sample(40, weeksBack: $0) } + [sample(100, weeksBack: 0)]
        let found = try #require(detect(samples))
        #expect(found.usualCents == 4_000)
    }

    @Test func futureMovementsDoNotCount() {
        let future = ExaggerationSample(
            date: date(2026, 12, 20), cents: 50_000, category: .cibo, subcategory: nil, currencyCode: "EUR"
        )
        #expect(detect(history(weekly: 40) + [future]) == nil)
    }

    @Test func otherCurrenciesAreIgnored() {
        let dollars = ExaggerationSample(date: now, cents: 50_000, category: .cibo, subcategory: nil, currencyCode: "USD")
        #expect(detect(history(weekly: 40) + [dollars]) == nil)
    }

    // MARK: Asking once

    @Test func aQuestionIsAskedOnlyOncePerCategoryAndWeek() throws {
        let samples = history(weekly: 40) + [sample(100, weeksBack: 0)]
        let found = try #require(detect(samples))
        #expect(detect(samples, answered: [found.key]) == nil)
    }

    @Test func aNewWeekAsksAgain() throws {
        let samples = history(weekly: 40) + [sample(100, weeksBack: 0)]
        let found = try #require(detect(samples))
        let nextWeek = ExaggerationDetector.detect(
            samples: samples + [sample(100, weeksBack: 0, day: 8)],
            rules: [], answeredKeys: [found.key], specialWeekStarts: [], currencyCode: "EUR",
            now: calendar.date(byAdding: .day, value: 7, to: now) ?? now, calendar: calendar
        )
        // A different period has a different key (whether it triggers depends on the new week's history).
        #expect(nextWeek?.key != found.key)
    }

    @Test func atMostTwoQuestionsPerWeek() {
        let suffix = "|week|\(Int(thisWeekStart.timeIntervalSince1970))"
        let answered: Set<String> = ["svago||\(suffix.dropFirst())", "shopping||\(suffix.dropFirst())"]
        let samples = history(weekly: 40) + [sample(100, weeksBack: 0)]
        #expect(detect(samples, answered: answered) == nil)
    }

    // MARK: Special weeks

    @Test func aSpecialWeekStaysOutOfTheUsual() throws {
        // Four big weeks (a holiday) and four normal ones: the usual is 120, so 100 is nothing.
        var samples = (5...8).map { sample(200, weeksBack: $0) } + (1...4).map { sample(40, weeksBack: $0) }
        samples.append(sample(100, weeksBack: 0))
        #expect(detect(samples) == nil)

        // Once the big weeks are called special, the usual is 40 and 100 stands out.
        let special = Set((5...8).map { weekStart(back: $0) })
        let found = try #require(detect(samples, special: special))
        #expect(found.usualCents == 4_000)
    }

    @Test func theMedianOfAnEvenCountIsTheMiddleMean() {
        #expect(ExaggerationDetector.median([10, 20, 30, 40]) == 25)
        #expect(ExaggerationDetector.median([30, 10, 20]) == 20)
        #expect(ExaggerationDetector.median([]) == nil)
    }

    // MARK: The user's own threshold

    private func rule(
        threshold: Int64 = 5_000, period: ExaggerationPeriod = .week, active: Bool = true, snoozed: Date? = nil
    ) -> ExaggerationRuleInfo {
        ExaggerationRuleInfo(
            id: "rule-1", category: .cibo, subcategory: nil, thresholdCents: threshold,
            period: period, isActive: active, snoozedUntil: snoozed
        )
    }

    @Test func goingOverTheThresholdIsNoticed() throws {
        let found = try #require(detect([sample(60, weeksBack: 0)], rules: [rule()]))

        #expect(found.kind == .overThreshold(ruleID: "rule-1"))
        #expect(found.spentCents == 6_000)
        #expect(found.thresholdCents == 5_000)
    }

    @Test func atTheThresholdIsStillFine() {
        #expect(detect([sample(50, weeksBack: 0)], rules: [rule()]) == nil)
    }

    @Test func aSnoozedOrInactiveRuleStaysQuiet() {
        let spending = [sample(60, weeksBack: 0)]
        let tomorrow = date(2026, 12, 3)
        #expect(detect(spending, rules: [rule(snoozed: tomorrow)]) == nil)
        #expect(detect(spending, rules: [rule(active: false)]) == nil)
    }

    @Test func aMonthlyRuleLooksAtTheLastMonth() throws {
        // 30 on 20 October is older than a month. 20 + 40 in the last month are 60 > 50.
        let spending = [
            ExaggerationSample(date: date(2026, 10, 20), cents: 3_000, category: .cibo, subcategory: nil, currencyCode: "EUR"),
            ExaggerationSample(date: date(2026, 11, 20), cents: 2_000, category: .cibo, subcategory: nil, currencyCode: "EUR"),
            ExaggerationSample(date: date(2026, 12, 2), cents: 4_000, category: .cibo, subcategory: nil, currencyCode: "EUR"),
        ]
        let found = try #require(detect(spending, rules: [rule(threshold: 5_000, period: .month)]))
        #expect(found.spentCents == 6_000)
        #expect(found.periodStart == calendar.date(byAdding: .month, value: -1, to: now))
        #expect(found.periodEnd == calendar.date(byAdding: .month, value: 1, to: now))
    }

    @Test func aWeeklyRuleDoesNotResetOnMonday() throws {
        // Sunday evening's spending still counts on Monday morning: the window slides.
        let monday = date(2026, 11, 30, hour: 9)
        let sunday = ExaggerationSample(date: date(2026, 11, 29, hour: 20), cents: 6_000, category: .cibo, subcategory: nil, currencyCode: "EUR")
        let found = ExaggerationDetector.detect(
            samples: [sunday], rules: [rule()], answeredKeys: [], specialWeekStarts: [],
            currencyCode: "EUR", now: monday, calendar: calendar
        )
        #expect(found?.spentCents == 6_000)
    }

    @Test func aWatchedCategoryIsNotSuggestedAgain() {
        // The rule governs it: with spending under the threshold nothing is said, even if far above the usual.
        let samples = history(weekly: 40) + [sample(100, weeksBack: 0)]
        #expect(detect(samples, rules: [rule(threshold: 20_000)]) == nil)
    }

    @Test func aSubcategoryRuleOnlyCountsItsOwnSpending() throws {
        let restaurant = ExaggerationSample(date: now, cents: 6_000, category: .cibo, subcategory: "Ristorante", currencyCode: "EUR")
        let groceries = ExaggerationSample(date: now, cents: 9_000, category: .cibo, subcategory: "Spesa", currencyCode: "EUR")
        let watch = ExaggerationRuleInfo(
            id: "r", category: .cibo, subcategory: "Ristorante", thresholdCents: 5_000,
            period: .week, isActive: true, snoozedUntil: nil
        )
        let found = try #require(detect([restaurant, groceries], rules: [watch]))
        #expect(found.spentCents == 6_000)
        #expect(found.subcategory == "Ristorante")
    }

    // MARK: Thresholds

    @Test func theSuggestedThresholdIsAboveTheUsualAndRound() {
        #expect(ExaggerationDetector.suggestedThreshold(usualCents: 4_000) == 6_000)
        #expect(ExaggerationDetector.suggestedThreshold(usualCents: 4_100) == 6_500)
        #expect(ExaggerationDetector.suggestedThreshold(usualCents: 100) == 600)
    }

    // MARK: The answers

    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private func makeMemory() -> ExaggerationMemory {
        let name = "exaggeration-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return ExaggerationMemory(defaults: defaults)
    }

    private func suggestion() -> Exaggeration {
        Exaggeration(
            kind: .suggestion, category: .cibo, subcategory: nil, period: .week,
            periodStart: thisWeekStart, periodEnd: date(2026, 12, 7),
            spentCents: 10_000, usualCents: 4_000, thresholdCents: nil, currencyCode: "EUR"
        )
    }

    @Test func watchingCreatesARuleAndIsRemembered() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let memory = makeMemory()
        let found = suggestion()

        try ExaggerationActions.apply(.watch, to: found, household: household, memory: memory, context: context)

        let rules = try #require(household.exaggerationRules as? Set<ExaggerationRule>)
        let rule = try #require(rules.first)
        #expect(rules.count == 1)
        #expect(rule.category == .cibo)
        #expect(rule.period == .week)
        #expect(rule.isActive)
        #expect(rule.thresholdCents == 6_000)
        #expect(memory.answeredKeys.contains(found.key))
    }

    @Test func beingFineWithItCreatesNothing() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let memory = makeMemory()
        let found = suggestion()

        try ExaggerationActions.apply(.fine, to: found, household: household, memory: memory, context: context)

        #expect((household.exaggerationRules?.count ?? 0) == 0)
        #expect(memory.answeredKeys.contains(found.key))
        #expect(memory.specialWeekStarts.isEmpty)
    }

    @Test func aSpecialWeekIsRememberedAsSuch() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let memory = makeMemory()
        let found = suggestion()

        try ExaggerationActions.apply(.special, to: found, household: household, memory: memory, context: context)

        #expect(memory.answeredKeys.contains(found.key))
        #expect(memory.specialWeekStarts == [thisWeekStart])
    }

    @Test func acknowledgingSnoozesTheRuleUntilTheNextPeriod() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let stored = ExaggerationRule(context: context)
        stored.household = household
        stored.category = .cibo
        stored.thresholdCents = 5_000
        stored.isActive = true
        try context.save()

        let id = stored.objectID.uriRepresentation().absoluteString
        var found = suggestion()
        found = Exaggeration(
            kind: .overThreshold(ruleID: id), category: .cibo, subcategory: nil, period: .week,
            periodStart: thisWeekStart, periodEnd: date(2026, 12, 7),
            spentCents: 6_000, usualCents: nil, thresholdCents: 5_000, currencyCode: "EUR"
        )

        try ExaggerationActions.apply(.acknowledge, to: found, household: household, memory: makeMemory(), context: context)
        #expect(stored.snoozedUntil == date(2026, 12, 7))
        #expect(stored.isActive)

        try ExaggerationActions.apply(.stopWatching, to: found, household: household, memory: makeMemory(), context: context)
        #expect(!stored.isActive)
    }

    @Test func anAnswerThatDoesNotFitTheQuestionDoesNothing() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let saved = try ExaggerationActions.apply(.stopWatching, to: suggestion(), household: household, memory: makeMemory(), context: context)
        #expect(!saved)
        #expect((household.exaggerationRules?.count ?? 0) == 0)
    }
}

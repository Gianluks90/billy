//
//  ExaggerationMemory.swift
//  billy
//

import CoreData
import Foundation

/// What Billy remembers about its own questions: which ones were answered, and which weeks were "special".
/// Personal (what I answered on MY phone), so it lives in `UserDefaults`, not in the shared data.
nonisolated struct ExaggerationMemory {
    private static let answeredKey = "exaggeration.answered"
    private static let specialKey = "exaggeration.specialWeeks"
    /// Old answers have no use after a while: keep the list short.
    private static let limit = 120

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// "Category in period" keys already answered (see `Exaggeration.key`).
    var answeredKeys: Set<String> {
        Set(defaults.stringArray(forKey: Self.answeredKey) ?? [])
    }

    /// Start of the weeks the user called special: they stay out of the "usual" Billy compares with.
    var specialWeekStarts: Set<Date> {
        Set((defaults.array(forKey: Self.specialKey) as? [Double] ?? []).map(Date.init(timeIntervalSince1970:)))
    }

    func markAnswered(_ key: String) {
        var keys = defaults.stringArray(forKey: Self.answeredKey) ?? []
        guard !keys.contains(key) else { return }
        keys.append(key)
        defaults.set(Array(keys.suffix(Self.limit)), forKey: Self.answeredKey)
    }

    func markSpecialWeek(startingAt start: Date) {
        var weeks = defaults.array(forKey: Self.specialKey) as? [Double] ?? []
        let value = start.timeIntervalSince1970
        guard !weeks.contains(value) else { return }
        weeks.append(value)
        defaults.set(Array(weeks.suffix(Self.limit)), forKey: Self.specialKey)
    }
}

/// How the user can answer Billy.
nonisolated enum ExaggerationAnswer: Equatable, Sendable {
    /// "Tienilo d'occhio": a watching rule is created.
    case watch
    /// "Sto bene così": no more questions about this category until the next period.
    case fine
    /// "È una settimana speciale": same, and the week stays out of the average.
    case special
    /// Over the threshold: "Ho capito", quiet until the next period.
    case acknowledge
    /// Over the threshold: stop watching it.
    case stopWatching
}

/// What each answer does to the data.
enum ExaggerationActions {
    /// Applies the answer. Returns true if something was saved.
    @discardableResult
    static func apply(
        _ answer: ExaggerationAnswer,
        to exaggeration: Exaggeration,
        household: Household,
        memory: ExaggerationMemory = ExaggerationMemory(),
        context: NSManagedObjectContext
    ) throws -> Bool {
        switch (exaggeration.kind, answer) {
        case (.suggestion, .watch):
            let rule = ExaggerationRule(context: context)
            rule.household = household
            rule.category = exaggeration.category
            rule.period = exaggeration.period
            rule.isActive = true
            rule.thresholdCents = ExaggerationDetector.suggestedThreshold(usualCents: exaggeration.usualCents ?? exaggeration.spentCents)
            memory.markAnswered(exaggeration.key)
            try context.saveOrRollback()
            return true

        case (.suggestion, .fine):
            memory.markAnswered(exaggeration.key)
            return false

        case (.suggestion, .special):
            memory.markAnswered(exaggeration.key)
            memory.markSpecialWeek(startingAt: exaggeration.periodStart)
            return false

        case (.overThreshold(let id), .acknowledge):
            guard let rule = rule(withID: id, in: household) else { return false }
            rule.snoozedUntil = exaggeration.periodEnd
            try context.saveOrRollback()
            return true

        case (.overThreshold(let id), .stopWatching):
            guard let rule = rule(withID: id, in: household) else { return false }
            rule.isActive = false
            try context.saveOrRollback()
            return true

        default:
            // An answer that does not belong to this kind of question.
            return false
        }
    }

    private static func rule(withID id: String, in household: Household) -> ExaggerationRule? {
        ((household.exaggerationRules as? Set<ExaggerationRule>) ?? [])
            .first { $0.objectID.uriRepresentation().absoluteString == id }
    }
}

/// The adapter from Core Data to the detector.
enum ExaggerationSnapshot {
    static func detect(
        for household: Household,
        memory: ExaggerationMemory = ExaggerationMemory(),
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Exaggeration? {
        let accounts = ((household.accounts as? Set<Account>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
        let currency = accounts.first?.currencyCode ?? Money.defaultCurrencyCode

        let samples = ((household.movements as? Set<Movement>) ?? []).compactMap { movement -> ExaggerationSample? in
            guard movement.kind == .expense, let date = movement.date else { return nil }
            return ExaggerationSample(
                date: date,
                cents: movement.amountCents,
                category: movement.category,
                subcategory: movement.subcategory?.name,
                currencyCode: movement.account?.currencyCode ?? Money.defaultCurrencyCode
            )
        }

        let rules = ((household.exaggerationRules as? Set<ExaggerationRule>) ?? []).map { rule in
            ExaggerationRuleInfo(
                id: rule.objectID.uriRepresentation().absoluteString,
                category: rule.category,
                subcategory: rule.subcategory?.name,
                thresholdCents: rule.thresholdCents,
                period: rule.period,
                isActive: rule.isActive,
                snoozedUntil: rule.snoozedUntil
            )
        }

        return ExaggerationDetector.detect(
            samples: samples,
            rules: rules,
            answeredKeys: memory.answeredKeys,
            specialWeekStarts: memory.specialWeekStarts,
            currencyCode: currency,
            now: now,
            calendar: calendar
        )
    }
}

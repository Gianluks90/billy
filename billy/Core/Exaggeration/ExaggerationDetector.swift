//
//  ExaggerationDetector.swift
//  billy
//

import Foundation

/// An expense, as plain values (no Core Data): all the detector needs to know about spending.
nonisolated struct ExaggerationSample: Equatable, Sendable {
    let date: Date
    /// Always positive, like in the database.
    let cents: Int64
    let category: CategoryCode
    /// Name of the user's own subcategory, if the movement has one.
    let subcategory: String?
    let currencyCode: String
}

/// A watching rule, as plain values.
nonisolated struct ExaggerationRuleInfo: Equatable, Sendable {
    /// Where to find it again (the Core Data object id, as text).
    let id: String
    let category: CategoryCode
    let subcategory: String?
    let thresholdCents: Int64
    let period: ExaggerationPeriod
    let isActive: Bool
    let snoozedUntil: Date?
}

/// What Billy noticed: a category (or subcategory) that went up too much in the current period.
nonisolated struct Exaggeration: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// No rule yet: it is far above what is usual, Billy suggests watching it.
        case suggestion
        /// The user already watches it, and went over the threshold they chose.
        case overThreshold(ruleID: String)
    }

    let kind: Kind
    let category: CategoryCode
    let subcategory: String?
    let period: ExaggerationPeriod
    /// First day of the period this is about.
    let periodStart: Date
    /// First day of the next period (until then Billy has nothing more to say about it).
    let periodEnd: Date
    let spentCents: Int64
    /// What is usual for one period (the median of the last weeks). Only known for a suggestion.
    let usualCents: Int64?
    /// The threshold of the rule. Only known when the user already watches it.
    let thresholdCents: Int64?
    let currencyCode: String

    /// Identifies "this category in this period": Billy asks about it only once.
    var key: String {
        "\(category.rawValue)|\(subcategory ?? "")|\(period.rawValue)|\(Int(periodStart.timeIntervalSince1970))"
    }
}

/// Decides if Billy has something to say about spending that went up. Pure: the same samples and the same clock
/// always give the same answer.
///
/// The rules of the product (see the brief):
/// - a category goes under watch when it passes the user's threshold, or about 1.8 times its median of the last
///   8 weeks;
/// - Billy asks once per category and period, and at most a couple of times a week;
/// - never about essential spending (home, health, installments) and never about income;
/// - never with little history: a new user has no "usual" yet.
nonisolated enum ExaggerationDetector {
    /// 1.8, as integers: `spent * 10 >= usual * 18`.
    static let ratioTimesTen: Int64 = 18
    static let historyWeeks = 8
    /// How many whole weeks of data Billy wants before it has an opinion.
    static let minimumHistoryWeeks = 4
    /// And how many usable weeks it compares with (special weeks do not count).
    static let minimumComparedWeeks = 3
    /// Going up by less than this is noise, whatever the ratio (a coffee that became two).
    static let minimumExtraCents: Int64 = 2_000
    /// Questions per period: enough to be useful, few enough not to nag.
    static let maxQuestionsPerPeriod = 2

    static func detect(
        samples: [ExaggerationSample],
        rules: [ExaggerationRuleInfo],
        answeredKeys: Set<String>,
        specialWeekStarts: Set<Date>,
        currencyCode: String,
        now: Date,
        calendar: Calendar = .current
    ) -> Exaggeration? {
        let spending = samples.filter {
            $0.currencyCode == currencyCode && $0.date <= now && $0.category != .entrate && !$0.category.isEssential
        }

        if let overThreshold = overThresholdCase(spending, rules: rules, currencyCode: currencyCode, now: now, calendar: calendar) {
            return overThreshold
        }
        return suggestionCase(
            spending, rules: rules, answeredKeys: answeredKeys, specialWeekStarts: specialWeekStarts,
            currencyCode: currencyCode, now: now, calendar: calendar
        )
    }

    // MARK: Over the user's own threshold

    private static func overThresholdCase(
        _ spending: [ExaggerationSample], rules: [ExaggerationRuleInfo], currencyCode: String, now: Date, calendar: Calendar
    ) -> Exaggeration? {
        var best: Exaggeration?
        var bestOvershoot: Int64 = 0

        for rule in rules where rule.isActive && rule.thresholdCents > 0 && !rule.category.isEssential {
            if let snoozed = rule.snoozedUntil, snoozed > now { continue }
            // The user's threshold is "per week" or "per month": the last 7 days or the last month, counted back from
            // today, so a rule never resets (and goes quiet) just because a new calendar week began.
            guard let interval = rollingWindow(for: rule.period, endingAt: now, calendar: calendar) else { continue }
            let spent = total(spending, category: rule.category, subcategory: rule.subcategory, in: interval.start...now)
            let overshoot = spent - rule.thresholdCents
            guard overshoot > 0, overshoot > bestOvershoot else { continue }
            bestOvershoot = overshoot
            best = Exaggeration(
                kind: .overThreshold(ruleID: rule.id),
                category: rule.category,
                subcategory: rule.subcategory,
                period: rule.period,
                periodStart: interval.start,
                periodEnd: interval.end,
                spentCents: spent,
                usualCents: nil,
                thresholdCents: rule.thresholdCents,
                currencyCode: currencyCode
            )
        }
        return best
    }

    // MARK: Far above what is usual

    private static func suggestionCase(
        _ spending: [ExaggerationSample],
        rules: [ExaggerationRuleInfo],
        answeredKeys: Set<String>,
        specialWeekStarts: Set<Date>,
        currencyCode: String,
        now: Date,
        calendar: Calendar
    ) -> Exaggeration? {
        guard let week = interval(for: .week, containing: now, calendar: calendar),
              let firstDate = spending.map(\.date).min() else { return nil }

        // The earliest week we have data for: the weeks before it are not "zero spending", they are unknown.
        let firstWeekStart = interval(for: .week, containing: firstDate, calendar: calendar)?.start ?? firstDate

        // A new user has no "usual": wait for a few weeks of data.
        guard let enoughHistorySince = calendar.date(byAdding: .weekOfYear, value: -minimumHistoryWeeks, to: week.start),
              firstWeekStart <= enoughHistorySince else { return nil }

        // At most a couple of questions per week, whatever they were about.
        let suffix = "|\(ExaggerationPeriod.week.rawValue)|\(Int(week.start.timeIntervalSince1970))"
        guard answeredKeys.filter({ $0.hasSuffix(suffix) }).count < maxQuestionsPerPeriod else { return nil }

        let watched = Set(rules.filter(\.isActive).map(\.category))
        var best: Exaggeration?
        var bestExtra: Int64 = 0

        for category in Set(spending.map(\.category)) where !watched.contains(category) {
            let spent = total(spending, category: category, subcategory: nil, in: week.start...now)
            guard spent > 0 else { continue }

            var weeklyTotals: [Int64] = []
            for back in 1...historyWeeks {
                guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: week.start),
                      start >= firstWeekStart,
                      !specialWeekStarts.contains(start),
                      let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) else { continue }
                weeklyTotals.append(total(spending, category: category, subcategory: nil, in: start...end.addingTimeInterval(-1)))
            }
            guard weeklyTotals.count >= minimumComparedWeeks, let usual = median(weeklyTotals), usual > 0 else { continue }

            let extra = spent - usual
            guard spent * 10 >= usual * ratioTimesTen, extra >= minimumExtraCents, extra > bestExtra else { continue }

            let candidate = Exaggeration(
                kind: .suggestion,
                category: category,
                subcategory: nil,
                period: .week,
                periodStart: week.start,
                periodEnd: week.end,
                spentCents: spent,
                usualCents: usual,
                thresholdCents: nil,
                currencyCode: currencyCode
            )
            guard !answeredKeys.contains(candidate.key) else { continue }
            bestExtra = extra
            best = candidate
        }
        return best
    }

    // MARK: Helpers

    /// The last 7 days, or the last month, up to `date`. The end is when the period is over (the answer lasts that long).
    static func rollingWindow(for period: ExaggerationPeriod, endingAt date: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        switch period {
        case .week:
            guard let start = calendar.date(byAdding: .day, value: -7, to: date),
                  let end = calendar.date(byAdding: .day, value: 7, to: date) else { return nil }
            return (start, end)
        case .month:
            guard let start = calendar.date(byAdding: .month, value: -1, to: date),
                  let end = calendar.date(byAdding: .month, value: 1, to: date) else { return nil }
            return (start, end)
        }
    }

    /// The calendar week or month that contains `date`.
    static func interval(for period: ExaggerationPeriod, containing date: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        let component: Calendar.Component = period == .week ? .weekOfYear : .month
        return calendar.dateInterval(of: component, for: date).map { ($0.start, $0.end) }
    }

    private static func total(
        _ samples: [ExaggerationSample], category: CategoryCode, subcategory: String?, in range: ClosedRange<Date>
    ) -> Int64 {
        samples
            .filter { $0.category == category && (subcategory == nil || $0.subcategory == subcategory) && range.contains($0.date) }
            .reduce(Int64(0)) { $0 + $1.cents }
    }

    /// The middle value; with an even count, the mean of the two in the middle (rounded down).
    static func median(_ values: [Int64]) -> Int64? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// The threshold a new watch starts with: half as much again as usual, up to a whole 5 euros, and always
    /// above what is usual. The user can change it later.
    static func suggestedThreshold(usualCents: Int64) -> Int64 {
        let step: Int64 = 500
        let raised = usualCents * 3 / 2
        let rounded = ((raised + step - 1) / step) * step
        return max(rounded, usualCents + step)
    }
}

//
//  HomeSnapshot.swift
//  billy
//

import CoreData

/// Everything the Home needs, as plain values read once from the household.
/// The views only see this struct, never Core Data objects.
struct HomeSnapshot: Equatable {
    struct PersonBadge: Equatable, Identifiable {
        let id: String
        let name: String
        let initial: String
        let colorHex: String
    }

    struct NextDue: Equatable {
        let name: String
        let amount: Money
        /// Days from today to the due date: 0 is today, negative means late.
        let daysUntil: Int
    }

    struct GoalProgress: Equatable {
        let name: String
        let saved: Money
        let target: Money

        /// Whole percent of the target reached (a ratio, not an amount of money).
        var percent: Int {
            guard target.cents > 0 else { return 0 }
            return Int((Double(saved.cents) / Double(target.cents) * 100).rounded())
        }
    }

    /// A category (or subcategory) that went over the user's threshold in the current period.
    struct NudgeInfo: Equatable {
        let subject: String
        let amount: Money
    }

    let userName: String
    let people: [PersonBadge]
    /// How much can be spent today. PLACEHOLDER until the Forecast engine exists (roadmap step 7).
    let spendToday: Money
    /// What is left at the end of the month. PLACEHOLDER until the Forecast engine exists (roadmap step 7).
    let leftThisMonth: Money
    let total: Money
    let accountCount: Int
    let nextDue: NextDue?
    let goal: GoalProgress?
    let nudge: NudgeInfo?
    /// Income and spending written down so far this month (transfers never count).
    let monthIncome: Money
    let monthExpenses: Money

    /// What is left (or missing) this month so far: income minus spending.
    var monthNet: Money {
        Money(cents: monthIncome.cents - monthExpenses.cents, currencyCode: monthIncome.currencyCode)
    }

    init(
        household: Household,
        now: Date = .now,
        calendar: Calendar = .current,
        spendToday: Money = Money(cents: 4_200),
        leftThisMonth: Money = Money(cents: 51_600)
    ) {
        self.spendToday = spendToday
        self.leftThisMonth = leftThisMonth

        // People. TODO(step 6): "who am I" comes from the CloudKit user record; for now the first by name.
        let sortedPeople = ((household.people as? Set<Person>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
        people = sortedPeople.map {
            PersonBadge(
                id: $0.objectID.uriRepresentation().absoluteString,
                name: $0.name ?? "",
                initial: $0.initial ?? "",
                colorHex: $0.colorHex ?? ""
            )
        }
        userName = sortedPeople.first?.name ?? ""

        // Accounts. TODO: multi-currency; for now only accounts in the first account's currency are summed.
        let accounts = ((household.accounts as? Set<Account>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
        accountCount = accounts.count
        let baseCurrency = accounts.first?.currencyCode ?? Money.defaultCurrencyCode
        let totalCents = accounts
            .filter { ($0.currencyCode ?? Money.defaultCurrencyCode) == baseCurrency }
            .reduce(Int64(0)) { $0 + $1.balance(asOf: now, calendar: calendar).cents }
        total = Money(cents: totalCents, currencyCode: baseCurrency)

        // Next expense due. A late one counts too (negative days): it is exactly what the user must not miss,
        // because until it is written down the balance does not include it.
        let today = calendar.startOfDay(for: now)
        // Expenses count even when they are far (the next one "in arrivo"); an income only once it is due and
        // waiting to be written down (pay day passed), because that is the one waiting for an answer.
        let upcoming = ((household.recurringRules as? Set<RecurringRule>) ?? [])
            .compactMap { rule -> (rule: RecurringRule, due: Date)? in
                guard let due = rule.nextDueDate else { return nil }
                switch rule.kind {
                case .expense: return (rule, due)
                case .income: return calendar.startOfDay(for: due) <= today ? (rule, due) : nil
                case .transfer: return nil
                }
            }
            .min { $0.due < $1.due }
        nextDue = upcoming.map { item in
            NextDue(
                name: item.rule.name ?? "",
                amount: Money(cents: item.rule.amountCents, currencyCode: item.rule.account?.currencyCode ?? Money.defaultCurrencyCode),
                daysUntil: calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: item.due)).day ?? 0
            )
        }

        // This month so far, from the same numbers as the Charts tab.
        let thisMonth = ChartData.monthlyFlows(
            ChartsSnapshot(household: household).movements, currencyCode: baseCurrency, months: 1, now: now, calendar: calendar
        ).last
        monthIncome = Money(cents: thisMonth?.incomeCents ?? 0, currencyCode: baseCurrency)
        monthExpenses = Money(cents: thisMonth?.expenseCents ?? 0, currencyCode: baseCurrency)

        // Goal closest to its deadline.
        let nextGoal = ((household.goals as? Set<Goal>) ?? [])
            .filter { $0.targetCents > 0 }
            .min { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
        goal = nextGoal.map {
            GoalProgress(
                name: $0.name ?? "",
                saved: Money(cents: $0.savedCents, currencyCode: baseCurrency),
                target: Money(cents: $0.targetCents, currencyCode: baseCurrency)
            )
        }

        // Exaggeration: an active, not snoozed rule whose spending in the period is above its threshold.
        // TODO(step 8): the real detection (1.8x the median of 8 weeks) and the "once per period" rules.
        let movements = (household.movements as? Set<Movement>) ?? []
        let rules = ((household.exaggerationRules as? Set<ExaggerationRule>) ?? []).sorted { ($0.categoryCode ?? "") < ($1.categoryCode ?? "") }
        nudge = rules.lazy
            .filter { $0.isActive && ($0.snoozedUntil ?? .distantPast) <= now }
            .compactMap { rule -> NudgeInfo? in
                let windowStart = switch rule.period {
                case .week: calendar.date(byAdding: .day, value: -7, to: now) ?? now
                case .month: calendar.date(byAdding: .month, value: -1, to: now) ?? now
                }
                let spent = movements
                    .filter { movement in
                        movement.kind == .expense
                            && movement.categoryCode == rule.categoryCode
                            && (rule.subcategory == nil || movement.subcategory == rule.subcategory)
                            && (movement.date.map { $0 >= windowStart && $0 <= now } ?? false)
                    }
                    .reduce(Int64(0)) { $0 + $1.amountCents }
                guard spent > rule.thresholdCents else { return nil }
                return NudgeInfo(
                    subject: rule.subcategory?.name ?? String(localized: rule.category.title),
                    amount: Money(cents: spent, currencyCode: baseCurrency)
                )
            }
            .first
    }
}

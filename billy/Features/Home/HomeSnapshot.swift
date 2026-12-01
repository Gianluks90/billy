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
        /// The profile photo, if the person chose one.
        let photoData: Data?
    }

    struct NextDue: Equatable {
        let name: String
        let amount: Money
        /// Days from today to the due date: 0 is today, negative means late.
        let daysUntil: Int
        let source: Source

        /// Where it comes from decides which screen a tap opens.
        enum Source: Equatable {
            case recurrence
            /// A single movement dated in the future (the "Futuri").
            case planned
        }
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
    /// What the two figures of the sentence are about.
    enum Period: Equatable {
        /// The pay cycle (`PayCycle`): what is left of the pay up to the next pay day.
        case untilPayDay(Date)
        /// There is a main income, but the pay is due and not written down yet: no figures until it is.
        case waitingForPay
        /// No main income with a date: what the accounts leave up to the end of the month (`MonthBudget`).
        case untilEndOfMonth
    }

    let period: Period
    /// How much can be spent today.
    let spendToday: Money
    /// What is left up to the end of the period. Negative when it does not add up.
    let leftInPeriod: Money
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
        cushionCents: Int64 = 0
    ) {
        // People. TODO(step 6): "who am I" comes from the CloudKit user record; for now the first by name.
        let sortedPeople = ((household.people as? Set<Person>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
        people = sortedPeople.map {
            PersonBadge(
                id: $0.objectID.uriRepresentation().absoluteString,
                name: $0.name ?? "",
                initial: $0.initial ?? "",
                colorHex: $0.colorHex ?? "",
                photoData: $0.photoData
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

        // The sentence: what can be spent today and what is left, from the pay cycle when there is a main income.
        // What was set aside for goals is out of the way: during the cycle (cycle), or all of it (no main income).
        let spendCents: Int64
        let leftCents: Int64
        switch PayCycleSnapshot.state(for: household, now: now, cushionCents: cushionCents, calendar: calendar) {
        case .running(let cycle):
            period = .untilPayDay(cycle.end)
            spendCents = cycle.spendTodayCents
            leftCents = cycle.leftCents
        case .waitingForPay:
            period = .waitingForPay
            spendCents = 0
            leftCents = 0
        case .none:
            let budget = MonthBudget.make(
                from: ForecastSnapshot.input(for: household, now: now, calendar: calendar),
                now: now, cushionCents: cushionCents + GoalSnapshot.totalSavedCents(of: household), calendar: calendar
            )
            period = .untilEndOfMonth
            spendCents = budget.spendTodayCents
            leftCents = budget.leftThisMonthCents
        }
        spendToday = Money(cents: spendCents, currencyCode: baseCurrency)
        leftInPeriod = Money(cents: leftCents, currencyCode: baseCurrency)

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
        // The planned (future) expenses compete for the same spot: the nearest wins, and on a tie the recurring
        // payment does (it is the one that can wait for an answer).
        let nextPlanned = ((household.movements as? Set<Movement>) ?? [])
            .filter { $0.kind == .expense && $0.isPlanned(asOf: now, calendar: calendar) && $0.date != nil }
            .min { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        func days(to date: Date) -> Int {
            calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        }
        let fromRule = upcoming.map { item in
            NextDue(
                name: item.rule.name ?? "",
                amount: Money(cents: item.rule.amountCents, currencyCode: item.rule.account?.currencyCode ?? Money.defaultCurrencyCode),
                daysUntil: days(to: item.due),
                source: .recurrence
            )
        }
        let fromPlanned = nextPlanned.flatMap { movement -> NextDue? in
            guard let date = movement.date else { return nil }
            return NextDue(
                name: movement.displayTitle,
                amount: Money(cents: movement.amountCents, currencyCode: movement.account?.currencyCode ?? baseCurrency),
                daysUntil: days(to: date),
                source: .planned
            )
        }
        switch (fromRule, fromPlanned) {
        case let (rule?, planned?): nextDue = planned.daysUntil < rule.daysUntil ? planned : rule
        case let (rule?, nil): nextDue = rule
        case let (nil, planned?): nextDue = planned
        case (nil, nil): nextDue = nil
        }

        // This month so far, from the same numbers as the Charts tab.
        let thisMonth = ChartData.monthlyFlows(
            ChartsSnapshot(household: household).movements, currencyCode: baseCurrency, months: 1, now: now, calendar: calendar
        ).last
        monthIncome = Money(cents: thisMonth?.incomeCents ?? 0, currencyCode: baseCurrency)
        monthExpenses = Money(cents: thisMonth?.expenseCents ?? 0, currencyCode: baseCurrency)

        // The goal closest to its deadline among the ones still to reach.
        let nextGoal = ((household.goals as? Set<Goal>) ?? [])
            .filter { $0.targetCents > 0 && $0.totalSavedCents < $0.targetCents }
            .min { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
        goal = nextGoal.map {
            GoalProgress(
                name: $0.name ?? "",
                saved: Money(cents: $0.totalSavedCents, currencyCode: baseCurrency),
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

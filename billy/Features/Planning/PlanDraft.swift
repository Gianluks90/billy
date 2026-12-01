//
//  PlanDraft.swift
//  billy
//

import CoreData
import Foundation

/// A planned purchase being written or edited. Like the other drafts it is a plain value: it validates, and only
/// `commit` touches Core Data, so cancelling leaves nothing behind.
struct PlanDraft: Equatable {
    var name: String
    var payment: PlanPayment
    /// The price, for a purchase paid at once.
    var priceText: String
    var count: Int
    var installmentText: String
    /// Optional.
    var downPaymentText: String
    /// The day of the purchase, or of the first installment.
    var date: Date

    enum Problem: LocalizedError, Equatable {
        case missingName
        case invalidPrice
        case invalidInstallment
        case invalidDownPayment

        var errorDescription: String? {
            switch self {
            case .missingName: String(localized: "Dai un nome alla spesa.")
            case .invalidPrice: String(localized: "Scrivi il prezzo, per esempio 450.")
            case .invalidInstallment: String(localized: "Scrivi l'importo della rata, per esempio 85.")
            case .invalidDownPayment: String(localized: "L'anticipo non è un importo valido: lascia vuoto se non c'è.")
            }
        }
    }

    /// A new plan. Most big purchases are paid in installments, so that is where it starts.
    init(now: Date = .now, calendar: Calendar = .current) {
        name = ""
        payment = .installments
        priceText = ""
        count = 12
        installmentText = ""
        downPaymentText = ""
        date = calendar.startOfDay(for: now)
    }

    init(plan: PlannedPurchase, locale: Locale, now: Date = .now, calendar: Calendar = .current) {
        name = plan.name ?? ""
        payment = plan.payment
        priceText = plan.payment == .once ? Money(cents: plan.priceCents).inputText(locale: locale) : ""
        count = plan.installmentCount >= Int16(PurchasePlanner.minInstallments) ? Int(plan.installmentCount) : 12
        installmentText = plan.payment == .installments ? Money(cents: plan.installmentCents).inputText(locale: locale) : ""
        downPaymentText = plan.downPaymentCents > 0 ? Money(cents: plan.downPaymentCents).inputText(locale: locale) : ""
        date = plan.startDate ?? calendar.startOfDay(for: now)
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func amount(_ text: String, locale: Locale) -> Money? {
        Money(input: text, locale: locale)
    }

    private func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The numbers of the plan, if they are a real plan (the name does not matter for the verdict).
    func purchasePlan(locale: Locale) -> PurchasePlan? {
        switch payment {
        case .once:
            guard let price = amount(priceText, locale: locale), price.cents > 0 else { return nil }
            return PurchasePlan(priceCents: price.cents, payment: .once, downPaymentCents: 0, startDate: date)
        case .installments:
            guard let installment = amount(installmentText, locale: locale), installment.cents > 0,
                  (PurchasePlanner.minInstallments...PurchasePlanner.maxInstallments).contains(count) else { return nil }
            let down: Int64
            if isBlank(downPaymentText) {
                down = 0
            } else if let money = amount(downPaymentText, locale: locale) {
                down = money.cents
            } else {
                return nil
            }
            return PurchasePlan(
                priceCents: 0, payment: .installments(count: count, amountCents: installment.cents),
                downPaymentCents: down, startDate: date
            )
        }
    }

    /// The first thing that is wrong, if any.
    func problem(locale: Locale) -> Problem? {
        if trimmedName.isEmpty { return .missingName }
        switch payment {
        case .once:
            return purchasePlan(locale: locale) == nil ? .invalidPrice : nil
        case .installments:
            guard let installment = amount(installmentText, locale: locale), installment.cents > 0 else { return .invalidInstallment }
            if !isBlank(downPaymentText), amount(downPaymentText, locale: locale) == nil { return .invalidDownPayment }
            return nil
        }
    }

    /// Writes the draft on a new plan, or on `plan` if it is being edited. Does not save the context.
    @discardableResult
    func commit(
        editing plan: PlannedPurchase? = nil, in household: Household, context: NSManagedObjectContext,
        locale: Locale, calendar: Calendar = .current
    ) throws -> PlannedPurchase {
        if let problem = problem(locale: locale) { throw problem }
        guard let numbers = purchasePlan(locale: locale) else { throw Problem.invalidPrice }

        let plan = plan ?? PlannedPurchase(context: context)
        plan.name = trimmedName
        plan.startDate = calendar.startOfDay(for: date)
        plan.household = household
        switch numbers.payment {
        case .once:
            plan.payment = .once
            plan.priceCents = numbers.priceCents
            plan.installmentCount = 0
            plan.installmentCents = 0
            plan.downPaymentCents = 0
        case .installments(let count, let amountCents):
            plan.payment = .installments
            plan.installmentCount = Int16(count)
            plan.installmentCents = amountCents
            plan.downPaymentCents = numbers.downPaymentCents
            // The price of an installment plan is what will go out in the end.
            plan.priceCents = numbers.downPaymentCents + Int64(count) * amountCents
        }
        return plan
    }
}

/// What "Attiva" opens: the real movement, already filled in from the plan, to correct and send.
enum PlanActivation {
    enum Stage: Equatable {
        /// The purchase itself: all at once, or the installments as a recurring payment that ends after N of them.
        case main
        /// The down payment, as an expense of its own.
        case downPayment
    }

    /// True when, after the main movement, the down payment also has to be written.
    static func needsDownPayment(_ plan: PlannedPurchase) -> Bool {
        plan.payment == .installments && plan.downPaymentCents > 0
    }

    static func draft(
        for plan: PlannedPurchase, stage: Stage, household: Household, locale: Locale,
        now: Date = .now, calendar: Calendar = .current
    ) -> MovementDraft {
        var draft = MovementDraft(household: household, now: now, calendar: calendar)
        draft.kind = .expense
        draft.date = plan.startDate ?? calendar.startOfDay(for: now)
        let name = plan.name ?? ""

        switch (stage, plan.payment) {
        case (.main, .once):
            draft.amountText = Money(cents: plan.priceCents).inputText(locale: locale)
            draft.note = name
            draft.category = .shopping
        case (.main, .installments):
            draft.amountText = Money(cents: plan.installmentCents).inputText(locale: locale)
            draft.note = name
            draft.category = .finanziamenti
            draft.repeatFrequency = .monthly
            draft.repeatInterval = 1
            // "N payments, this one included": the end is saved as a date, the count is just how it is typed.
            draft.hasEndDate = true
            draft.endsByCount = true
            draft.paymentCount = max(PurchasePlanner.minInstallments, Int(plan.installmentCount))
            draft.autoBook = true
        case (.downPayment, _):
            draft.amountText = Money(cents: plan.downPaymentCents).inputText(locale: locale)
            draft.note = String(localized: "\(name) (anticipo)")
            draft.category = .finanziamenti
        }
        return draft
    }
}

//
//  PlansView.swift
//  billy
//

import CoreData
import SwiftUI

/// The planned purchases ("Pianificati"): spending the user is evaluating, that will really happen. They live apart
/// from the movements on purpose, and count for NOTHING (balance, Home, charts) until they are activated.
///
/// Activating means "I really bought it": the real movement opens already filled in from the plan, to correct what
/// changed (a discount, other installments) and send. Installments become a recurring payment that ends after N of
/// them; a down payment is written as an expense of its own, right after. Then the plan is gone.
///
/// Shown in a sheet from the "Pianificati" row of the Movements tab, which only exists while there is a plan.
struct PlansView: View {
    let household: Household
    /// Called after every change, so the caller can give feedback (haptics).
    var onChanged: () -> Void = {}

    @FetchRequest(sortDescriptors: [
        NSSortDescriptor(keyPath: \PlannedPurchase.startDate, ascending: true),
        NSSortDescriptor(keyPath: \PlannedPurchase.name, ascending: true),
    ], predicate: .inPersonalHousehold)
    private var plans: FetchedResults<PlannedPurchase>

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss

    private enum Sheet: Identifiable {
        case new
        case edit(PlannedPurchase)
        case activate(PlannedPurchase, PlanActivation.Stage)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let plan): "edit-" + plan.objectID.uriRepresentation().absoluteString
            case .activate(let plan, let stage): "activate-\(stage)-" + plan.objectID.uriRepresentation().absoluteString
            }
        }
    }

    @State private var sheet: Sheet?
    /// What to open once the sheet that is closing is gone: the form of the plan that asks to be activated, or the
    /// down payment after the purchase itself. A second sheet can't open while the first is still leaving.
    @State private var next: Sheet?
    /// The plan being activated: deleted when the last sheet of the activation is gone.
    @State private var activated: PlannedPurchase?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            list
                .navigationTitle("Pianificati")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Chiudi") { dismiss() }
                    }
                }
                .sheet(item: $sheet, onDismiss: sheetDismissed) { sheet in
                    switch sheet {
                    case .new:
                        PlanForm(household: household, onSaved: onChanged)
                    case .edit(let plan):
                        PlanForm(
                            household: household, editing: plan, onSaved: onChanged,
                            onActivate: { next = .activate($0, .main) }
                        )
                    case .activate(let plan, let stage):
                        MovementForm(
                            household: household,
                            prefill: PlanActivation.draft(for: plan, stage: stage, household: household, locale: AppLocale.italian),
                            onSaved: { saved(plan, stage: stage) }
                        )
                    }
                }
                .alert("Non posso eliminare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(verbatim: problem ?? "")
                }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 420)
        #endif
    }

    private var list: some View {
        List {
            Section {
                Button { sheet = .new } label: {
                    Label("Pianifica una spesa", systemImage: "plus.circle.fill")
                }
            } footer: {
                if plans.isEmpty {
                    Text("Una spesa pianificata non conta niente: serve a capire se regge. Quando la compri davvero la attivi e diventa un movimento.")
                } else {
                    Text("Scorri a destra per attivarla quando la compri, a sinistra per eliminarla.")
                }
            }
            .listRowBackground(Palette.card)

            if !plans.isEmpty {
                Section {
                    ForEach(plans) { plan in
                        Button { sheet = .edit(plan) } label: {
                            PlanRow(plan: plan, currencyCode: household.baseCurrencyCode)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading) {
                            Button("Attiva", systemImage: "checkmark.circle") { sheet = .activate(plan, .main) }
                                .tint(Palette.positive)
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Elimina", systemImage: "trash", role: .destructive) { delete(plan) }
                        }
                    }
                }
                .listRowBackground(Palette.card)
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
    }

    // MARK: Changes

    /// A movement of the activation was saved: the plan has done its job, whatever happens to the next sheet.
    private func saved(_ plan: PlannedPurchase, stage: PlanActivation.Stage) {
        onChanged()
        activated = plan
        if stage == .main, PlanActivation.needsDownPayment(plan) {
            next = .activate(plan, .downPayment)
        }
    }

    /// Runs when a sheet is gone: opens the one waiting, or, with nothing left to open, removes the activated plan.
    private func sheetDismissed() {
        if let pending = next {
            next = nil
            sheet = pending
        } else if let finished = activated {
            activated = nil
            delete(finished)
        }
    }

    private func delete(_ plan: PlannedPurchase) {
        context.delete(plan)
        do {
            try context.saveOrRollback()
            onChanged()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// One plan: name, how it is paid, and how much will go out in the end.
private struct PlanRow: View {
    @ObservedObject var plan: PlannedPurchase
    let currencyCode: String

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: plan.name ?? "")
                    .font(.body)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            AmountText(Money(cents: plan.totalCents, currencyCode: currencyCode))
                .font(.body.weight(.semibold))
                // The amount never gets cut: the name gives way.
                .fixedSize()
                .layoutPriority(1)
        }
        .contentShape(Rectangle())
    }

    private var summary: LocalizedStringKey {
        let day = (plan.startDate ?? .now).formatted(Date.FormatStyle().day().month(.wide).locale(locale))
        switch plan.payment {
        case .once:
            return "In una volta, il \(day)"
        case .installments:
            let rate = Money(cents: plan.installmentCents, currencyCode: currencyCode).formattedCompact(locale: locale)
            return "\(Int(plan.installmentCount)) rate da \(rate), la prima il \(day)"
        }
    }
}

//
//  GoalDetailView.swift
//  billy
//

import CoreData
import SwiftUI

/// One goal: how far it is, a way to put money aside (or take it back), and the history of what was put aside.
struct GoalDetailView: View {
    @ObservedObject var goal: Goal
    let household: Household
    var onChanged: () -> Void = {}
    /// Called right before the goal is deleted, so the screen showing it can step away from it.
    var onDeleting: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.locale) private var locale

    @State private var draft = DepositDraft()
    @State private var problem: String?
    @State private var isEditing = false
    @State private var confirmsDelete = false

    private var currencyCode: String { household.baseCurrencyCode }

    var body: some View {
        List {
            Section {
                GoalProgressBlock(
                    title: goal.name ?? "",
                    saved: Money(cents: status.savedCents, currencyCode: currencyCode),
                    target: Money(cents: status.targetCents, currencyCode: currencyCode),
                    message: GoalCopy.message(for: status, currencyCode: currencyCode, locale: locale)
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            putAsideSection
            historySection
            actionsSection
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(goal.name ?? "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $isEditing) {
            GoalForm(household: household, editing: goal, onSaved: onChanged)
        }
        .confirmationDialog("Eliminare l'obiettivo?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Elimina", role: .destructive, action: deleteGoal)
            Button("Annulla", role: .cancel) {}
        } message: {
            Text("Anche i versamenti che hai segnato spariscono. I soldi non si muovono: erano solo messi da parte sulla carta.")
        }
        .alert("Non posso salvare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: problem ?? "")
        }
    }

    private var status: GoalStatus {
        GoalMath.status(targetCents: goal.targetCents, savedCents: goal.totalSavedCents, deadline: goal.deadline, now: .now)
    }

    // MARK: Put aside

    private var putAsideSection: some View {
        Section {
            Picker("Cosa vuoi fare", selection: $draft.isWithdrawal) {
                Text("Metti da parte").tag(false)
                Text("Togli").tag(true)
            }
            .pickerStyle(.segmented)
            // On iPhone the segmented control fills the row, so its label is hidden; on Mac it needs the label.
            #if !os(macOS)
            .labelsHidden()
            #endif

            LabeledContent("Importo") {
                HStack(spacing: 4) {
                    TextField("0,00", text: $draft.amountText)
                        .multilineTextAlignment(.trailing)
                        // On Mac the field does not stretch: pin it against the currency symbol.
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .monospacedDigit()
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                    Text(verbatim: Money.currencySymbol(for: currencyCode, locale: locale))
                        .foregroundStyle(Palette.muted)
                }
                .font(.title3.weight(.semibold))
            }

            DatePicker("Quando", selection: $draft.date, in: ...Date.now, displayedComponents: .date)

            Button(draft.isWithdrawal ? "Togli" : "Metti da parte", action: addDeposit)
                .disabled(draft.amountText.trimmingCharacters(in: .whitespaces).isEmpty)
        } footer: {
            Text("I soldi restano dove sono: li segno solo come messi da parte, e non li conto tra quelli che puoi spendere.")
        }
        .listRowBackground(Palette.card)
    }

    // MARK: History

    private var historySection: some View {
        Section {
            if goal.savedCents > 0 {
                LabeledContent("Partenza") {
                    AmountText(Money(cents: goal.savedCents, currencyCode: currencyCode))
                }
            }
            let deposits = goal.sortedDeposits.reversed()
            if deposits.isEmpty, goal.savedCents == 0 {
                Text("Ancora niente: parti da zero.")
                    .foregroundStyle(Palette.muted)
            }
            ForEach(Array(deposits), id: \.objectID) { deposit in
                LabeledContent {
                    AmountText(Money(cents: deposit.amountCents, currencyCode: currencyCode), style: .signed)
                } label: {
                    Text(deposit.date ?? .distantPast, format: .dateTime.weekday(.abbreviated).day().month(.wide))
                }
                .swipeActions {
                    Button("Elimina", systemImage: "trash", role: .destructive) { delete(deposit) }
                }
            }
        } header: {
            Text("Versamenti")
        }
        .listRowBackground(Palette.card)
    }

    // MARK: Actions

    /// Buttons in the content, not in the toolbar: on iPhone the toolbar menu hides them (see the layout rules).
    private var actionsSection: some View {
        Section {
            Button("Modifica obiettivo", systemImage: "pencil") { isEditing = true }
            Button("Elimina obiettivo", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                .foregroundStyle(.red)
        }
        .listRowBackground(Palette.card)
    }

    // MARK: Changes

    private func addDeposit() {
        do {
            try draft.commit(to: goal, context: context, locale: locale)
            try context.saveOrRollback()
            // Ready for the next one, on the same side (put aside / take back), today.
            draft = DepositDraft()
            onChanged()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func delete(_ deposit: GoalDeposit) {
        context.delete(deposit)
        persist()
    }

    private func deleteGoal() {
        onDeleting()
        context.delete(goal)
        persist()
    }

    private func persist() {
        do {
            try context.saveOrRollback()
            onChanged()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// The words around a goal's progress.
enum GoalCopy {
    static func message(for status: GoalStatus, currencyCode: String, locale: Locale) -> LocalizedStringKey {
        func money(_ cents: Int64) -> String { Money(cents: cents, currencyCode: currencyCode).formattedCompact(locale: locale) }

        if status.isReached { return "Obiettivo raggiunto!" }
        if status.isLate { return "La scadenza è passata: mancano ancora \(money(status.remainingCents))." }
        if let monthly = status.monthlyNeededCents, let deadline = status.deadline {
            let day = deadline.formatted(Date.FormatStyle().day().month(.wide).locale(locale))
            return "Servono \(money(monthly)) al mese per arrivarci entro il \(day)."
        }
        return "Ancora \(money(status.remainingCents))."
    }
}

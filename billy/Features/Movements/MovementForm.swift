//
//  MovementForm.swift
//  billy
//

import CoreData
import SwiftUI

/// The one form of the app to write money down. It is the quick add sheet, and it is also used to:
/// - edit an existing movement (`editing`);
/// - create a recurring payment (a movement with a "Ripetizione", or `startsRepeating` from the Ricorrenze list);
/// - edit a recurring payment (`editingRule`).
///
/// A recurring payment is a movement that repeats, so there is no separate form for it. The amount field is
/// focused on open, so typing starts right away.
struct MovementForm: View {
    let household: Household
    let editing: Movement?
    let editingRule: RecurringRule?
    /// Opens a new item already repeating monthly, and without the "Mai" choice (used by the Ricorrenze list).
    let startsRepeating: Bool
    /// Called after a successful save, so the caller can give feedback (haptics).
    var onSaved: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var draft: MovementDraft
    @State private var problem: String?
    @State private var isNamingSubcategory = false
    @State private var newSubcategoryName = ""
    @FocusState private var amountFocused: Bool

    init(
        household: Household,
        editing: Movement? = nil,
        editingRule: RecurringRule? = nil,
        startsRepeating: Bool = false,
        prefill: MovementDraft? = nil,
        onSaved: @escaping () -> Void = {}
    ) {
        self.household = household
        self.editing = editing
        self.editingRule = editingRule
        self.startsRepeating = startsRepeating
        self.onSaved = onSaved

        var initial: MovementDraft
        if let editingRule {
            initial = MovementDraft(rule: editingRule)
        } else if let editing {
            initial = MovementDraft(movement: editing)
        } else if let prefill {
            // A new movement that starts already filled in (activating a planned purchase).
            initial = prefill
        } else {
            initial = MovementDraft(household: household)
            if startsRepeating { initial.repeatFrequency = .monthly }
        }
        _draft = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Tipo", selection: $draft.kind) {
                        ForEach(kinds, id: \.self) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    // On iPhone the segmented control already fills the row, so its label is hidden. On Mac it only
                    // takes the room it needs (no `frame` makes it wider, tried): with the label visible ("Tipo" on
                    // the left, the control against the right edge) the row is balanced, like the other rows.
                    #if !os(macOS)
                    .labelsHidden()
                    #endif
                }

                Section {
                    LabeledContent("Importo") {
                        HStack(spacing: 4) {
                            TextField("0,00", text: $draft.amountText)
                                .focused($amountFocused)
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
                    DatePicker(dateLabel, selection: $draft.date, displayedComponents: .date)
                }

                if draft.kind == .expense {
                    categorySection
                }

                Section("Conti") {
                    Picker(accountLabel, selection: $draft.account) {
                        ForEach(household.sortedAccounts) { account in
                            Text(verbatim: account.name ?? "").tag(Optional(account))
                        }
                    }
                    if draft.kind == .transfer {
                        Picker("A", selection: $draft.destinationAccount) {
                            Text("Scegli").tag(Account?.none)
                            ForEach(destinationChoices) { account in
                                Text(verbatim: account.name ?? "").tag(Optional(account))
                            }
                        }
                    }
                }

                Section {
                    TextField(noteLabel, text: $draft.note)
                    if household.sortedPeople.count > 1 {
                        Picker("Chi", selection: $draft.author) {
                            ForEach(household.sortedPeople) { person in
                                Text(verbatim: person.name ?? "").tag(Optional(person))
                            }
                        }
                    }
                }

                if canRepeat {
                    repetitionSection
                }

                if let rule = editing?.recurringRule {
                    Section {
                        Label("Registrato dalla ricorrenza «\(rule.name ?? "")»", systemImage: "repeat")
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva", action: save)
                }
            }
            .alert("Non posso salvare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: problem ?? "")
            }
            .alert("Nuova sottocategoria", isPresented: $isNamingSubcategory) {
                TextField("Nome", text: $newSubcategoryName)
                Button("Annulla", role: .cancel) {}
                Button("Aggiungi") {
                    let name = newSubcategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { draft.subcategory = .new(name) }
                }
            } message: {
                Text("Sarà una sottocategoria di \(String(localized: draft.category.title)).")
            }
            .task { if editing == nil && editingRule == nil { amountFocused = true } }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    // MARK: Sections

    private var categorySection: some View {
        Section("Categoria") {
            Picker("Categoria", selection: $draft.category) {
                ForEach(CategoryCode.categories(for: .expense), id: \.self) { category in
                    Label(category.title, systemImage: category.symbolName).tag(category)
                }
            }
            Picker("Sottocategoria", selection: $draft.subcategory) {
                Text("Nessuna").tag(MovementDraft.SubcategoryChoice.none)
                ForEach(household.subcategories(of: draft.category)) { subcategory in
                    Text(verbatim: subcategory.name ?? "").tag(MovementDraft.SubcategoryChoice.existing(subcategory))
                }
                if case .new(let name) = draft.subcategory {
                    Text(verbatim: name).tag(draft.subcategory)
                }
            }
            Button("Nuova sottocategoria…") {
                newSubcategoryName = ""
                isNamingSubcategory = true
            }
        }
    }

    /// "Mai" or how often it repeats; a repeating payment also gets its interval and an optional end date.
    private var repetitionSection: some View {
        Section {
            Picker("Ripeti", selection: $draft.repeatFrequency) {
                if !requiresRepeat {
                    Text("Mai").tag(RecurrenceFrequency?.none)
                }
                ForEach(RecurrenceFrequency.allCases, id: \.self) { frequency in
                    Text(frequency.title).tag(Optional(frequency))
                }
            }
            if let schedule = draft.schedule() {
                Stepper(value: $draft.repeatInterval, in: 1...60) {
                    Text(schedule.summary)
                }
                Picker("Finisce", selection: $draft.endChoice) {
                    Text("Mai").tag(MovementDraft.EndChoice.never)
                    Text("Dopo un numero di pagamenti").tag(MovementDraft.EndChoice.afterPayments)
                    Text("In una data").tag(MovementDraft.EndChoice.onDate)
                }
                endRows
                // An explicit choice, with what it means written right below.
                Toggle("Registra in automatico alla scadenza", isOn: $draft.autoBook)
            }
        } header: {
            Text("Ripetizione")
        } footer: {
            if draft.isRepeating {
                VStack(alignment: .leading, spacing: 6) {
                    if draft.autoBook {
                        Text("Alla data Billy scrive il movimento da solo, come se l'avessi già pagato, e il saldo lo conta. Se poi non lo paghi davvero, eliminalo dai movimenti.")
                    } else {
                        Text("Alla data Billy ti avvisa e aspetta che sia tu a registrarlo o a saltarlo. Finché non lo fai, il saldo non lo conta.")
                    }
                    if editingRule != nil {
                        Text("Cambiare la data sposta la prossima scadenza. I movimenti già registrati non cambiano.")
                    } else {
                        Text("Se la data è oggi o passata, il primo pagamento viene registrato subito.")
                    }
                }
            }
        }
    }

    /// The rows that depend on how it ends. Whichever way it is given, the other one is shown too: how many payments
    /// are left, or the date of the last, so there is nothing to look up elsewhere.
    @ViewBuilder
    private var endRows: some View {
        switch draft.endChoice {
        case .never:
            EmptyView()
        case .afterPayments:
            Stepper(value: $draft.paymentCount, in: 1...RecurrenceSchedule.maxPayments) {
                Text(paymentsLabel(draft.paymentCount))
            }
            if let last = draft.lastPaymentDate() {
                LabeledContent("L'ultimo è il") {
                    Text(last, format: .dateTime.day().month(.wide).year())
                }
            }
        case .onDate:
            DatePicker("Ultima scadenza", selection: $draft.endDate, in: draft.date..., displayedComponents: .date)
            if let count = draft.paymentsUntilEnd(), count >= 1 {
                LabeledContent("Pagamenti") {
                    Text(paymentsLabel(count))
                }
            }
        }
    }

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private func paymentsLabel(_ count: Int) -> LocalizedStringKey {
        count == 1 ? "Solo questo" : "\(count) pagamenti, questo compreso"
    }

    // MARK: Modes and labels

    /// Editing a recurring payment, or starting one from the Ricorrenze list: it must repeat.
    private var requiresRepeat: Bool { editingRule != nil || startsRepeating }

    /// Only spending and income can repeat, and an existing movement can't be turned into a rule here.
    /// Not in the common account: a rule there would be booked (and remembered) by both people's devices.
    private var canRepeat: Bool { editing == nil && draft.kind != .transfer && !household.isCommon }

    private var kinds: [MovementKind] {
        requiresRepeat ? [.expense, .income] : MovementKind.allCases
    }

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var title: LocalizedStringKey {
        if editingRule != nil { return "Modifica ricorrenza" }
        if editing != nil { return "Modifica movimento" }
        return startsRepeating ? "Nuova ricorrenza" : "Nuovo movimento"
    }

    private var dateLabel: LocalizedStringKey {
        if editingRule != nil { return "Prossima scadenza" }
        return draft.isRepeating ? "Data del pagamento" : "Data"
    }

    private var noteLabel: LocalizedStringKey { draft.isRepeating ? "Nome" : "Nota" }

    private var accountLabel: LocalizedStringKey { draft.kind == .transfer ? "Da" : "Conto" }

    private var currencyCode: String { draft.account?.currencyCode ?? household.baseCurrencyCode }

    /// Transfers only go to other accounts in the same currency.
    private var destinationChoices: [Account] {
        household.sortedAccounts.filter { $0 != draft.account && ($0.currencyCode ?? Money.defaultCurrencyCode) == currencyCode }
    }

    // MARK: Saving

    private func save() {
        do {
            let target: MovementDraft.Target = if let editingRule {
                .rule(editingRule)
            } else if let editing {
                .movement(editing)
            } else {
                .newItem
            }
            try draft.commit(target, in: household, context: context, locale: locale)
            try context.saveOrRollback()
            onSaved()

            // The first time there is a payment to be warned about, ask for permission (at a moment the user
            // understands why), then plan the reminders again.
            // An expense is warned about beforehand; an income is asked about on pay day (unless it books itself).
            let wantsReminder = draft.isRepeating && ReminderSettings.isEnabled()
                && (draft.kind == .expense || (draft.kind == .income && !draft.autoBook))
            Task {
                if wantsReminder { await ReminderAuthorization.requestIfNeeded() }
                NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
            }
            dismiss()
        } catch let error as MovementDraft.ValidationError {
            problem = String(localized: error.message)
        } catch {
            problem = error.localizedDescription
        }
    }
}

#if DEBUG

#Preview("MovementForm · nuovo") {
    MovementFormPreview(editingNote: nil)
        .previewScreen()
}

#Preview("MovementForm · modifica") {
    MovementFormPreview(editingNote: "Pizzeria")
        .previewScreen()
}

#Preview("MovementForm · ricorrenza") {
    MovementFormPreview(editingNote: nil, editingRuleNamed: "Affitto")
        .previewScreen()
}

private struct MovementFormPreview: View {
    let editingNote: String?
    var editingRuleNamed: String?
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if let household = try? context.currentHousehold() {
            MovementForm(
                household: household,
                editing: (household.movements as? Set<Movement>)?.first { $0.note == editingNote },
                editingRule: (household.recurringRules as? Set<RecurringRule>)?.first { $0.name == editingRuleNamed }
            )
        }
    }
}

#endif

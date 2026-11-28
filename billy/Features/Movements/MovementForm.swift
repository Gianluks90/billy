//
//  MovementForm.swift
//  billy
//

import CoreData
import SwiftUI

/// The quick add sheet: a native `Form` to write down an expense, an income or a transfer in a few taps,
/// also used to edit an existing movement. The amount field is focused on open, so typing starts right away.
struct MovementForm: View {
    let household: Household
    let editing: Movement?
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

    init(household: Household, editing: Movement? = nil, onSaved: @escaping () -> Void = {}) {
        self.household = household
        self.editing = editing
        self.onSaved = onSaved
        _draft = State(initialValue: editing.map { MovementDraft(movement: $0) } ?? MovementDraft(household: household))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Tipo", selection: $draft.kind) {
                        ForEach(MovementKind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section {
                    LabeledContent("Importo") {
                        HStack(spacing: 4) {
                            TextField("0,00", text: $draft.amountText)
                                .focused($amountFocused)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                            Text(verbatim: Money.currencySymbol(for: currencyCode, locale: locale))
                                .foregroundStyle(Palette.muted)
                        }
                        .font(.title3.weight(.semibold))
                    }
                    DatePicker("Data", selection: $draft.date, displayedComponents: .date)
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
                    TextField("Nota", text: $draft.note)
                    if household.sortedPeople.count > 1 {
                        Picker("Chi", selection: $draft.author) {
                            ForEach(household.sortedPeople) { person in
                                Text(verbatim: person.name ?? "").tag(Optional(person))
                            }
                        }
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
            .task { if editing == nil { amountFocused = true } }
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

    // MARK: Helpers

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var title: LocalizedStringKey { editing == nil ? "Nuovo movimento" : "Modifica movimento" }
    private var accountLabel: LocalizedStringKey { draft.kind == .transfer ? "Da" : "Conto" }

    private var currencyCode: String { draft.account?.currencyCode ?? household.baseCurrencyCode }

    /// Transfers only go to other accounts in the same currency.
    private var destinationChoices: [Account] {
        household.sortedAccounts.filter { $0 != draft.account && ($0.currencyCode ?? Money.defaultCurrencyCode) == currencyCode }
    }

    private func save() {
        do {
            // Validate first: a new movement is only created once the values are good.
            _ = try draft.validated(locale: locale)
            let movement = editing ?? Movement(context: context)
            try draft.apply(to: movement, in: household, context: context, locale: locale)
            try context.saveOrRollback()
            onSaved()
            dismiss()
        } catch let error as MovementDraft.ValidationError {
            problem = String(localized: error.message)
        } catch {
            problem = error.localizedDescription
        }
    }
}

#Preview("MovementForm · nuovo") {
    MovementFormPreview(editingNote: nil)
        .previewScreen()
}

#Preview("MovementForm · modifica") {
    MovementFormPreview(editingNote: "Pizzeria")
        .previewScreen()
}

private struct MovementFormPreview: View {
    let editingNote: String?
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if let household = try? context.currentHousehold() {
            MovementForm(
                household: household,
                editing: (household.movements as? Set<Movement>)?.first { $0.note == editingNote }
            )
        }
    }
}

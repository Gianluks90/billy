//
//  GoalForm.swift
//  billy
//

import CoreData
import SwiftUI

/// Creates or edits a goal: a name, how much to put aside, and (if you want) a date to arrive by.
/// A new goal starts from zero: the money is added later, from the detail screen.
struct GoalForm: View {
    let household: Household
    /// The goal being edited, or nil for a new one.
    var editing: Goal?
    var onSaved: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var draft: GoalDraft
    @State private var problem: String?
    @FocusState private var nameFocused: Bool

    init(household: Household, editing: Goal? = nil, onSaved: @escaping () -> Void = {}) {
        self.household = household
        self.editing = editing
        self.onSaved = onSaved
        _draft = State(initialValue: editing.map { GoalDraft(goal: $0, locale: AppLocale.italian) } ?? GoalDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Per esempio: Vacanza", text: $draft.name)
                        .focused($nameFocused)
                        .accessibilityLabel(Text("Nome"))

                    LabeledContent("Quanto") {
                        HStack(spacing: 4) {
                            TextField("0,00", text: $draft.targetText)
                                .multilineTextAlignment(.trailing)
                                // On Mac the field does not stretch: pin it against the currency symbol.
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .monospacedDigit()
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                            Text(verbatim: Money.currencySymbol(for: household.baseCurrencyCode, locale: locale))
                                .foregroundStyle(Palette.muted)
                        }
                        .font(.title3.weight(.semibold))
                    }
                } footer: {
                    Text("Un punto d'arrivo: una cifra da mettere da parte, per una spesa o semplicemente per risparmiare.")
                }
                .listRowBackground(Palette.card)

                Section {
                    Toggle("Ho una scadenza", isOn: $draft.hasDeadline.animation())
                    if draft.hasDeadline {
                        DatePicker("Entro il", selection: $draft.deadline, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                    }
                } footer: {
                    if draft.hasDeadline {
                        Text("Ti dirò quanto mettere da parte ogni mese per arrivarci in tempo.")
                    }
                }
                .listRowBackground(Palette.card)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(editing == nil ? "Nuovo obiettivo" : "Modifica obiettivo")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva", action: save)
                        .disabled(draft.problem(locale: locale) != nil)
                }
            }
            .alert("Non posso salvare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: problem ?? "")
            }
            .onAppear { if editing == nil { nameFocused = true } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 340)
        #endif
    }

    private func save() {
        do {
            try draft.commit(editing: editing, in: household, context: context, locale: locale)
            try context.saveOrRollback()
            onSaved()
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

#if DEBUG

#Preview("GoalForm") {
    let context = PersistenceController.preview.viewContext
    let household = (try? context.currentHousehold()) ?? Household(context: context)
    return GoalForm(household: household)
        .previewScreen()
}

#endif

//
//  AccountForm.swift
//  billy
//

import CoreData
import SwiftUI

/// Sheet to create an account or edit an existing one.
/// When editing, the balance field is the CURRENT balance: changing it reconciles the account.
struct AccountForm: View {
    let household: Household
    let editing: Account?
    /// Called after a successful save, so the caller can give feedback (haptics).
    var onSaved: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var draft: AccountDraft
    @State private var problem: String?
    @FocusState private var nameFocused: Bool

    init(household: Household, editing: Account? = nil, onSaved: @escaping () -> Void = {}) {
        self.household = household
        self.editing = editing
        self.onSaved = onSaved
        _draft = State(initialValue: editing.map { AccountDraft(account: $0) }
            ?? AccountDraft(currencyCode: household.baseCurrencyCode))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nome", text: $draft.name)
                        .focused($nameFocused)
                    Picker("Tipo", selection: $draft.kind) {
                        ForEach(AccountKind.allCases, id: \.self) { kind in
                            Label(kind.title, systemImage: kind.symbolName).tag(kind)
                        }
                    }
                }

                Section {
                    LabeledContent(balanceLabel) {
                        HStack(spacing: 4) {
                            TextField("0,00", text: $draft.balanceText)
                                .multilineTextAlignment(.trailing)
                                // On Mac the field does not stretch: pin it against the currency symbol.
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .monospacedDigit()
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                            Text(verbatim: Money.currencySymbol(for: draft.currencyCode, locale: locale))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    // The numeric keypad has no minus sign, so a negative balance is a switch.
                    Toggle("Saldo in rosso", isOn: $draft.isOverdrawn)
                } footer: {
                    if editing == nil {
                        Text("Quanto c'è adesso sul conto. Attiva «Saldo in rosso» se sei sotto zero, per esempio una carta con del debito.")
                    } else {
                        Text("Se il saldo non torna con quello reale, correggilo qui: i movimenti restano com'erano e Billy riallinea il punto di partenza.")
                    }
                }

                Section {
                    Toggle("Non contare nel liquido", isOn: $draft.isSavings)
                } footer: {
                    Text("I conti di risparmio non entrano nella cifra di quanto puoi spendere.")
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
            .onChange(of: draft.kind) { _, kind in
                // New savings accounts are left out of the liquid money by default; the user can still change it.
                if editing == nil { draft.isSavings = kind == .savings }
            }
            .alert("Non posso salvare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: problem ?? "")
            }
            .task { if editing == nil { nameFocused = true } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 400)
        #endif
    }

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var title: LocalizedStringKey { editing == nil ? "Nuovo conto" : "Modifica conto" }
    private var balanceLabel: LocalizedStringKey { editing == nil ? "Saldo iniziale" : "Saldo attuale" }

    private func save() {
        do {
            // Validate first: a new account is only created once the values are good.
            _ = try draft.validated(locale: locale)
            let account = editing ?? Account(context: context)
            if editing == nil { account.household = household }
            try draft.apply(to: account, locale: locale)
            try context.saveOrRollback()
            onSaved()
            dismiss()
        } catch let error as AccountDraft.ValidationError {
            problem = String(localized: error.message)
        } catch {
            problem = error.localizedDescription
        }
    }
}

#if DEBUG

#Preview("AccountForm · nuovo") {
    AccountFormPreview(editingAccountNamed: nil)
        .previewScreen()
}

#Preview("AccountForm · modifica") {
    AccountFormPreview(editingAccountNamed: "Conto principale")
        .previewScreen()
}

private struct AccountFormPreview: View {
    let editingAccountNamed: String?
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if let household = try? context.currentHousehold() {
            AccountForm(
                household: household,
                editing: household.sortedAccounts.first { $0.name == editingAccountNamed }
            )
        }
    }
}

#endif

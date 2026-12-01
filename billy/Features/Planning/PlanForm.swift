//
//  PlanForm.swift
//  billy
//

import CoreData
import SwiftUI

/// Plans a purchase: what, how it is paid (at once, or in installments) and when. The verdict appears under the
/// fields as the numbers are typed: no button to press. Saving keeps the plan, which counts for nothing until it
/// is activated, once the purchase is real.
///
/// There are no interests anywhere: the installment is whatever the lender said, this is just to get an idea.
struct PlanForm: View {
    let household: Household
    /// The plan being edited, or nil for a new one.
    var editing: PlannedPurchase?
    /// Called after a successful save, so the caller can give feedback (haptics).
    var onSaved: () -> Void = {}
    /// Set when editing: the purchase is real now, turn the plan into the movement. The form closes first.
    var onActivate: ((PlannedPurchase) -> Void)?

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    /// The cushion the user keeps aside (Settings).
    @AppStorage(CushionSettings.key) private var storedCushion = 0

    @State private var draft: PlanDraft
    @State private var problem: String?
    @State private var confirmsDelete = false

    /// The household's forecast WITHOUT the plan. Read once and again when the data changes, not at every key typed.
    @State private var base: ForecastInput?

    /// One state for all the fields, so the "Fine" button above the keyboard closes it whichever one it is.
    private enum Field: Hashable { case name, price, installment, downPayment }
    @FocusState private var focus: Field?

    init(
        household: Household, editing: PlannedPurchase? = nil, onSaved: @escaping () -> Void = {},
        onActivate: ((PlannedPurchase) -> Void)? = nil
    ) {
        self.household = household
        self.editing = editing
        self.onSaved = onSaved
        self.onActivate = onActivate
        _draft = State(initialValue: editing.map { PlanDraft(plan: $0, locale: AppLocale.italian) } ?? PlanDraft())
    }

    private var currencyCode: String { household.baseCurrencyCode }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Cosa vuoi comprare?", text: $draft.name)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = draft.payment == .once ? .price : .installment }
                        .accessibilityLabel(Text("Nome"))

                    Picker("Come paghi", selection: $draft.payment.animation()) {
                        Text("In una volta").tag(PlanPayment.once)
                        Text("A rate").tag(PlanPayment.installments)
                    }
                    .pickerStyle(.segmented)
                    // On iPhone the segmented control fills the row, so its label is hidden; on Mac it needs the label.
                    #if !os(macOS)
                    .labelsHidden()
                    #endif
                }
                .listRowBackground(Palette.card)

                numbersSection

                verdictSection

                if let editing, let onActivate {
                    Section {
                        Button("Ho comprato: attiva", systemImage: "checkmark.circle.fill") {
                            dismiss()
                            onActivate(editing)
                        }
                        Button("Elimina", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                            .foregroundStyle(.red)
                    } footer: {
                        Text("Attivare apre il movimento già compilato: correggi quello che è cambiato (sconti, rate) e invialo. Finché non lo fai, questa spesa non conta niente.")
                    }
                    .listRowBackground(Palette.card)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(editing == nil ? "Pianifica una spesa" : "Spesa pianificata")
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
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fine") { focus = nil }
                }
                #endif
            }
            .confirmationDialog("Eliminare questa spesa pianificata?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Elimina", role: .destructive, action: deletePlan)
                Button("Annulla", role: .cancel) {}
            }
            .alert("Non posso salvare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: problem ?? "")
            }
            .onAppear { if editing == nil { focus = .name } }
            .task {
                reload()
                // Any change to the data (a movement saved, a sync, an edit) makes the forecast stale.
                for await _ in NotificationCenter.default.notifications(named: .NSManagedObjectContextObjectsDidChange, object: context) {
                    reload()
                }
            }
            .onChange(of: scenePhase) {
                if scenePhase == .active { reload() }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    // MARK: Fields

    private var numbersSection: some View {
        Section {
            switch draft.payment {
            case .once:
                amountRow("Prezzo", text: $draft.priceText, field: .price)
            case .installments:
                Stepper(value: $draft.count, in: PurchasePlanner.minInstallments...PurchasePlanner.maxInstallments) {
                    LabeledContent("Numero di rate") {
                        Text("\(draft.count)")
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                }
                amountRow("Importo rata", text: $draft.installmentText, field: .installment)
                amountRow("Anticipo", text: $draft.downPaymentText, field: .downPayment, prompt: "Facoltativo")
            }
            DatePicker(
                draft.payment == .once ? "Quando" : "Prima rata", selection: $draft.date,
                in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date
            )
        }
        .listRowBackground(Palette.card)
    }

    private func amountRow(_ label: LocalizedStringKey, text: Binding<String>, field: Field, prompt: LocalizedStringKey = "0,00") -> some View {
        LabeledContent(label) {
            HStack(spacing: 4) {
                TextField(prompt, text: text)
                    .focused($focus, equals: field)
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
    }

    // MARK: Verdict

    private var answer: PlanAnswer? {
        guard let base, let plan = draft.purchasePlan(locale: locale) else { return nil }
        return PurchasePlanner.evaluate(
            plan, base: base, cushionCents: CushionSettings.cents(fromStored: storedCushion), now: .now
        )
    }

    @ViewBuilder
    private var verdictSection: some View {
        if let answer {
            Section {
                PlanVerdictCard(answer: answer, currencyCode: currencyCode)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        } else {
            Section {
                EmptyView()
            } footer: {
                Text("Scrivi i numeri e ti dico se regge. Guardo il tuo mese, con lo stipendio, le ricorrenze e le spese di sempre.")
            }
        }
    }

    private func reload() {
        base = ForecastSnapshot.input(for: household)
    }

    // MARK: Changes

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

    private func deletePlan() {
        guard let editing else { return }
        context.delete(editing)
        do {
            try context.saveOrRollback()
            onSaved()
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

#if DEBUG

#Preview("PlanForm") {
    let context = PersistenceController.preview.viewContext
    let household = (try? context.currentHousehold()) ?? Household(context: context)
    return PlanForm(household: household)
        .previewScreen()
}

#endif

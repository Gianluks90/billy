//
//  RecurrencesView.swift
//  billy
//

import CoreData
import SwiftUI
import UserNotifications

/// Recurring payments: what is due, what is coming, what is over, plus the reminder preferences.
/// Shown in a sheet from the Movements tab.
///
/// A payment that falls due is NOT written down by itself: the user confirms ("Registra") or skips ("Salta").
struct RecurrencesView: View {
    let household: Household
    var onChanged: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \RecurringRule.name, ascending: true)])
    private var rules: FetchedResults<RecurringRule>

    private enum Sheet: Identifiable {
        case new
        case edit(RecurringRule)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let rule): rule.objectID.uriRepresentation().absoluteString
            }
        }
    }

    @State private var sheet: Sheet?
    @State private var ruleToDelete: RecurringRule?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Group {
                if rules.isEmpty {
                    ContentUnavailableView {
                        Label("Nessuna ricorrenza", systemImage: "repeat")
                    } description: {
                        Text("Affitto, abbonamenti, rate, stipendio: scrivili una volta e Billy ti avvisa prima che scadano.")
                    } actions: {
                        Button("Aggiungi una ricorrenza") { sheet = .new }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                    }
                } else {
                    list
                }
            }
            .screenBackground()
            .navigationTitle("Ricorrenze")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nuova ricorrenza", systemImage: "plus") { sheet = .new }
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                // The same form as the quick add: a recurring payment is a movement that repeats.
                case .new:
                    MovementForm(household: household, startsRepeating: true, onSaved: onChanged)
                case .edit(let rule):
                    MovementForm(household: household, editingRule: rule, onSaved: onChanged)
                }
            }
            .confirmationDialog(
                "Eliminare la ricorrenza?",
                isPresented: Binding(get: { ruleToDelete != nil }, set: { if !$0 { ruleToDelete = nil } }),
                titleVisibility: .visible,
                presenting: ruleToDelete
            ) { rule in
                Button("Elimina", role: .destructive) { delete(rule) }
            } message: { _ in
                Text("I movimenti già registrati restano dove sono.")
            }
            .alert("Qualcosa non è andato", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: problem ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 520)
        #endif
    }

    // MARK: List

    private var list: some View {
        let today = Calendar.current.startOfDay(for: .now)
        return List {
            ruleSection("Da registrare", rules: dueRules(today: today), today: today)
            ruleSection("In arrivo", rules: upcomingRules(today: today), today: today)
            ruleSection("Concluse", rules: finishedRules, today: today)
            Section {
                ReminderSettingsRows()
            } header: {
                Text("Promemoria")
            }
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func ruleSection(_ title: LocalizedStringKey, rules: [RecurringRule], today: Date) -> some View {
        if !rules.isEmpty {
            Section(title) {
                ForEach(rules) { rule in
                    RuleRow(rule: rule, today: today, onBook: { book(rule) }, onSkip: { skip(rule) })
                        .listRowBackground(Palette.card)
                        .contentShape(Rectangle())
                        .onTapGesture { sheet = .edit(rule) }
                        .accessibilityAction(named: "Modifica") { sheet = .edit(rule) }
                        .swipeActions(edge: .trailing) {
                            Button("Elimina", systemImage: "trash", role: .destructive) { ruleToDelete = rule }
                            Button("Modifica", systemImage: "pencil") { sheet = .edit(rule) }
                                .tint(.gray)
                        }
                        .swipeActions(edge: .leading) {
                            if !rule.isFinished {
                                Button("Registra", systemImage: "checkmark") { book(rule) }
                                Button("Salta", systemImage: "forward") { skip(rule) }
                                    .tint(.gray)
                            }
                        }
                        .contextMenu {
                            if !rule.isFinished {
                                Button("Registra", systemImage: "checkmark") { book(rule) }
                                Button("Salta", systemImage: "forward") { skip(rule) }
                            }
                            Button("Modifica", systemImage: "pencil") { sheet = .edit(rule) }
                            Button("Elimina", systemImage: "trash", role: .destructive) { ruleToDelete = rule }
                        }
                }
            }
        }
    }

    // MARK: Data

    /// Due today or already late: waiting for the user's answer.
    private func dueRules(today: Date) -> [RecurringRule] {
        rules
            .filter { rule in rule.nextDueDate.map { Calendar.current.startOfDay(for: $0) <= today } ?? false }
            .sorted { ($0.nextDueDate ?? .distantFuture) < ($1.nextDueDate ?? .distantFuture) }
    }

    private func upcomingRules(today: Date) -> [RecurringRule] {
        rules
            .filter { rule in rule.nextDueDate.map { Calendar.current.startOfDay(for: $0) > today } ?? false }
            .sorted { ($0.nextDueDate ?? .distantFuture) < ($1.nextDueDate ?? .distantFuture) }
    }

    private var finishedRules: [RecurringRule] {
        rules.filter(\.isFinished)
    }

    private func book(_ rule: RecurringRule) {
        perform { try RecurrenceBooking.book(rule, in: context) }
    }

    private func skip(_ rule: RecurringRule) {
        perform { try RecurrenceBooking.skip(rule) }
    }

    private func delete(_ rule: RecurringRule) {
        perform { context.delete(rule) }
    }

    /// Runs a change, saves it and tells the reminders to plan again.
    private func perform(_ change: () throws -> some Any) {
        do {
            _ = try change()
            try context.saveOrRollback()
            onChanged()
            NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
        } catch {
            context.rollback()
            problem = error.localizedDescription
        }
    }
}

/// One rule: the movement-style row, and "Registra" / "Salta" right there when it is due.
private struct RuleRow: View {
    @ObservedObject var rule: RecurringRule
    let today: Date
    let onBook: () -> Void
    let onSkip: () -> Void

    private var daysUntilDue: Int? {
        rule.nextDueDate.map {
            Calendar.current.dateComponents([.day], from: today, to: Calendar.current.startOfDay(for: $0)).day ?? 0
        }
    }

    private var isDue: Bool { (daysUntilDue ?? 1) <= 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MovementRow(
                kind: rule.kind,
                category: rule.category,
                title: rule.name ?? "",
                subtitle: subtitle,
                amount: rule.amount
            )
            if isDue {
                HStack(spacing: 8) {
                    Button("Registra", action: onBook)
                        .buttonStyle(.borderedProminent)
                    Button("Salta", action: onSkip)
                        .buttonStyle(.bordered)
                }
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    /// "Ogni mese · Scade tra 3 giorni"
    private var subtitle: String {
        let summary = String(localized: rule.schedule.summary)
        guard let days = daysUntilDue else { return "\(summary) · \(String(localized: "Conclusa"))" }
        let status: String = switch days {
        case ..<(-1): String(localized: "In ritardo di \(-days) giorni")
        case -1: String(localized: "In ritardo di 1 giorno")
        case 0: String(localized: "Scade oggi")
        case 1: String(localized: "Scade domani")
        default: String(localized: "Scade tra \(days) giorni")
        }
        // A rule with an end says how many payments are left, this one included.
        let left = remainingPayments.map { count in
            " · " + (count == 1 ? String(localized: "Ultimo pagamento") : String(localized: "Ancora \(count) pagamenti"))
        } ?? ""
        // Automatic payments say so: they write themselves down on the due date.
        let automatic = rule.autoBook ? " · \(String(localized: "Automatica"))" : ""
        return "\(summary) · \(status)\(left)\(automatic)"
    }

    /// How many payments are left up to the end date (the next one included); nil if it never ends.
    private var remainingPayments: Int? {
        guard let next = rule.nextDueDate, let end = rule.endDate else { return nil }
        let count = rule.schedule.paymentCount(from: next, through: end)
        return count >= 1 ? count : nil
    }
}

/// The reminder preferences. They are personal and live in `UserDefaults`, not in the shared data.
private struct ReminderSettingsRows: View {
    @AppStorage(ReminderSettings.enabledKey) private var isEnabled = ReminderSettings.defaultEnabled
    @AppStorage(ReminderSettings.leadDaysKey) private var leadDays = ReminderSettings.defaultLeadDays

    @State private var permission: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Toggle("Avvisami prima delle scadenze", isOn: $isEnabled)
            .task { permission = await SystemNotificationCenter().authorizationStatus() }
            .onChange(of: isEnabled) { _, enabled in
                Task {
                    if enabled { permission = await ReminderAuthorization.requestIfNeeded() }
                    NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
                }
            }
        if isEnabled {
            Picker("Quando", selection: $leadDays) {
                ForEach(ReminderSettings.leadDayOptions, id: \.self) { days in
                    Text(label(forDays: days)).tag(days)
                }
            }
            .onChange(of: leadDays) {
                NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
            }
        }
        if isEnabled, permission == .denied {
            Label("Le notifiche di Billy sono spente nelle impostazioni di sistema: attivale per ricevere i promemoria.", systemImage: "bell.slash")
                .font(.footnote)
                .foregroundStyle(Palette.muted)
        }
    }

    private func label(forDays days: Int) -> LocalizedStringKey {
        switch days {
        case 0: "Il giorno stesso, alle 9"
        case 1: "1 giorno prima, alle 9"
        default: "\(days) giorni prima, alle 9"
        }
    }
}

#Preview("RecurrencesView") {
    RecurrencesViewPreview()
        .previewScreen()
}

private struct RecurrencesViewPreview: View {
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if let household = try? context.currentHousehold() {
            RecurrencesView(household: household)
        }
    }
}

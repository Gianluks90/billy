//
//  MovementsView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Movements tab: the list grouped by day, with an account filter, quick add and account management.
///
/// Layout: a `NavigationStack` with the list.
/// - iPhone (compact width) and Mac: tapping a row pushes the detail, with the back button. On the Mac the
///   window can be narrow, and a side panel would leave the list a sliver (see the step 6a screenshot).
/// - iPad (regular width): the detail sits at the side, in the native `.inspector` panel. When the window
///   gets narrow (split view, Stage Manager) the size class becomes compact and it switches to push by itself.
///
/// It is NOT a `NavigationSplitView` on purpose: this tab already lives inside the app's own sidebar
/// (`TabView` + `.sidebarAdaptable`), and on Mac a split view nested there merges with the outer one and shifts
/// the detail to the right by the width of the list.
struct MovementsView: View {
    @FetchRequest(sortDescriptors: [], predicate: .personalHouseholds)
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Movement.date, ascending: false)], predicate: .inPersonalHousehold)
    private var movements: FetchedResults<Movement>

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Account.name, ascending: true)], predicate: .inPersonalHousehold)
    private var accounts: FetchedResults<Account>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var recurringRules: FetchedResults<RecurringRule>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var plannedPurchases: FetchedResults<PlannedPurchase>

    /// Only to redraw the "Conto in comune" row when it appears (a created or accepted account).
    @FetchRequest(sortDescriptors: [], predicate: NSPredicate(format: "kindRaw == %@", HouseholdKind.common.rawValue))
    private var commonHouseholds: FetchedResults<Household>

    @Environment(\.managedObjectContext) private var context
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.locale) private var locale
    /// Opens the new movement form (owned by `RootView`).
    @Environment(\.newMovement) private var newMovement

    private enum Sheet: Identifiable {
        case newMovement
        case editMovement(Movement)
        case accounts
        case recurrences
        case plans
        case planned
        case common

        var id: String {
            switch self {
            case .common: "common"
            case .newMovement: "new"
            case .editMovement(let movement): movement.objectID.uriRepresentation().absoluteString
            case .accounts: "accounts"
            case .recurrences: "recurrences"
            case .plans: "plans"
            case .planned: "planned"
            }
        }
    }

    /// The movement shown in the side panel (iPad, regular width).
    @State private var selection: NSManagedObjectID?
    /// The pushed screens (iPhone and Mac).
    @State private var path: [NSManagedObjectID] = []
    @State private var accountFilter: Account?
    @State private var sheet: Sheet?
    @State private var problem: String?
    /// Bumped after each successful save: drives the haptic confirmation.
    @State private var savedCount = 0

    /// Regular width on iPad: detail at the side. Never on Mac (there the size class is nil, so it would be
    /// always on, even in a narrow window): the detail is pushed instead.
    private var showsSideDetail: Bool {
        #if os(macOS)
        false
        #else
        horizontalSizeClass != .compact
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Movimenti")
                .navigationDestination(for: NSManagedObjectID.self) { id in
                    detail(for: id)
                }
        }
        .inspector(isPresented: .constant(showsSideDetail)) {
            detail(for: selection)
                .inspectorColumnWidth(min: 320, ideal: 400, max: 520)
        }
        .sensoryFeedback(.success, trigger: savedCount)
        .sheet(item: $sheet) { sheet in
            if case .common = sheet {
                CommonAccountView()
            } else if let household = households.first {
                switch sheet {
                case .common:
                    EmptyView()
                case .newMovement:
                    MovementForm(household: household, onSaved: { savedCount += 1 })
                case .editMovement(let movement):
                    MovementForm(household: household, editing: movement, onSaved: { savedCount += 1 })
                case .accounts:
                    AccountsView(household: household, onChanged: { savedCount += 1 })
                case .recurrences:
                    RecurrencesView(household: household, onChanged: { savedCount += 1 })
                case .plans:
                    PlansView(household: household, onChanged: { savedCount += 1 })
                case .planned:
                    PlannedMovementsView(household: household, account: accountFilter, onChanged: { savedCount += 1 })
                }
            }
        }
        .alert("Non posso eliminare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: problem ?? "")
        }
        // A filtered account that was deleted must not keep filtering.
        .onChange(of: accounts.count) {
            if let accountFilter, accountFilter.isDeleted || accountFilter.managedObjectContext == nil {
                self.accountFilter = nil
            }
        }
    }

    // MARK: List

    @ViewBuilder
    private var content: some View {
        if households.isEmpty {
            ContentUnavailableView(
                "Benvenuto",
                systemImage: "hand.wave",
                description: Text("Comincia dalla Home: dimmi come ti chiami e poi aggiungi il primo conto.")
            )
            .screenBackground()
        } else if accounts.isEmpty {
            ContentUnavailableView {
                Label("Prima serve un conto", systemImage: "creditcard")
            } description: {
                Text("I movimenti stanno dentro un conto: aggiungine uno per cominciare.")
            } actions: {
                Button("Aggiungi un conto") { sheet = .accounts }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            }
            .screenBackground()
        } else {
            list
                .toolbar { toolbar }
        }
    }

    /// The list is always there once there is an account, even with no movements: the entries to accounts and
    /// recurring payments at the top must stay reachable.
    private var list: some View {
        // Selection only drives the side panel: when rows push (iPhone, Mac) it must stay out of the way.
        List(selection: showsSideDetail ? $selection : nil) {
            Section {
                ManageRow(
                    symbolName: AccountKind.bank.symbolName,
                    tint: AccountKind.bank.tintRGB,
                    title: "Conti",
                    subtitle: accountsSubtitle,
                    badge: 0
                ) { sheet = .accounts }
                ManageRow(
                    symbolName: "repeat",
                    tint: CategoryCode.abbonamenti.tintRGB,
                    title: "Ricorrenze",
                    subtitle: recurrencesSubtitle,
                    badge: dueRecurrenceCount
                ) { sheet = .recurrences }
                ManageRow(
                    symbolName: "person.2.fill",
                    tint: CategoryCode.casa.tintRGB,
                    title: "Conto in comune",
                    subtitle: commonSubtitle,
                    badge: 0
                ) { sheet = .common }
                // Only while there is a plan: they are created from the Obiettivi tab, and count for nothing until
                // they are activated.
                if !plannedPurchases.isEmpty {
                    ManageRow(
                        symbolName: "checklist",
                        tint: CategoryCode.svago.tintRGB,
                        title: "Pianificati",
                        subtitle: plansSubtitle,
                        badge: 0
                    ) { sheet = .plans }
                }
                // Only while there is something planned: a single one-off in the future is not a recurrence.
                if !plannedMovements.isEmpty {
                    ManageRow(
                        symbolName: "calendar.badge.clock",
                        tint: CategoryCode.altro.tintRGB,
                        title: "Futuri",
                        subtitle: plannedSubtitle,
                        badge: 0
                    ) { sheet = .planned }
                }
            }
            .listRowBackground(Palette.card)

            if happenedMovements.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Nessun movimento", systemImage: "list.bullet")
                            .font(.headline)
                        Text(emptyDescription)
                            .foregroundStyle(Palette.muted)
                        Button("Aggiungi un movimento") { sheet = .newMovement }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                    }
                    .padding(.vertical, 8)
                }
                .listRowBackground(Palette.card)
            }

            ForEach(daySections) { section in
                Section {
                    ForEach(section.movements) { movement in
                        row(for: movement)
                            .listRowBackground(Palette.card)
                            .swipeActions {
                                Button("Elimina", systemImage: "trash", role: .destructive) { delete(movement) }
                            }
                    }
                } header: {
                    Text(section.day, format: .dateTime.weekday(.wide).day().month(.wide))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
    }

    /// At the side: a selectable row. Compact: a row that pushes the detail.
    @ViewBuilder
    private func row(for movement: Movement) -> some View {
        if showsSideDetail {
            MovementListRow(movement: movement)
                .tag(movement.objectID)
        } else {
            NavigationLink(value: movement.objectID) {
                MovementListRow(movement: movement)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // On iPhone and iPad the "+" is next to the tab bar. The Mac has no such button: it stays here, next to the
        // filter (⌘N works from every page, via the File menu).
        #if os(macOS)
        ToolbarItem(placement: .primaryAction) {
            Button("Nuovo movimento", systemImage: "plus") { newMovement.perform() }
        }
        #endif
        // A filter, not a way into the accounts (that is the "Conti" row): the icon is filled while it is active.
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("Mostra i movimenti di", selection: $accountFilter) {
                    Text("Tutti i conti").tag(Account?.none)
                    ForEach(accounts) { account in
                        Text(verbatim: account.name ?? "").tag(Optional(account))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(
                    "Filtra per conto",
                    systemImage: accountFilter == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
                )
            }
        }
    }

    // MARK: Detail

    @ViewBuilder
    private func detail(for id: NSManagedObjectID?) -> some View {
        if let id, let movement = movements.first(where: { $0.objectID == id }) {
            MovementDetailView(
                movement: movement,
                onEdit: { sheet = .editMovement(movement) },
                onDelete: { delete(movement) }
            )
        } else {
            ContentUnavailableView("Scegli un movimento", systemImage: "list.bullet")
                .screenBackground()
        }
    }

    // MARK: Data

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var emptyDescription: LocalizedStringKey {
        accountFilter == nil ? "Scrivi la prima spesa o la prima entrata." : "Questo conto non ha ancora movimenti."
    }

    private var accountsSubtitle: LocalizedStringResource {
        switch accounts.count {
        case 1: "1 conto"
        case let count: "\(count) conti"
        }
    }

    private var recurrencesSubtitle: LocalizedStringResource {
        switch recurringRules.count {
        case 0: "Affitto, abbonamenti, rate: aggiungi la prima"
        case 1: "1 ricorrenza"
        case let count: "\(count) ricorrenze"
        }
    }

    /// "con Anna" once somebody joined, otherwise what the account is for.
    private var commonSubtitle: LocalizedStringResource {
        guard let household = commonHouseholds.first else {
            return "Dividi le spese con un'altra persona"
        }
        let others = CommonAccount.otherNames(in: household)
        return others.isEmpty
            ? "Invita una persona"
            : "Con \(others.formatted(.list(type: .and)))"
    }

    private var plansSubtitle: LocalizedStringResource {
        switch plannedPurchases.count {
        case 1: "1 spesa in valutazione"
        case let count: "\(count) spese in valutazione"
        }
    }

    /// Recurring payments waiting for the user's answer (due today or late).
    private var dueRecurrenceCount: Int {
        recurringRules.filter { $0.isDue() }.count
    }

    private struct DaySection: Identifiable {
        let day: Date
        let movements: [Movement]
        var id: Date { day }
    }

    /// Movements of the chosen account (as source or destination), or all of them.
    private var filteredMovements: [Movement] {
        guard let accountFilter else { return Array(movements) }
        return movements.filter { $0.account == accountFilter || $0.destinationAccount == accountFilter }
    }

    /// What has happened up to today: the day list. Planned movements live in their own "Futuri" screen.
    private var happenedMovements: [Movement] {
        filteredMovements.filter { !$0.isPlanned() }
    }

    /// Dated after today, nearest first.
    private var plannedMovements: [Movement] {
        filteredMovements
            .filter { $0.isPlanned() }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    /// "1 movimento, il 2 dicembre" / "3 movimenti, il prossimo il 2 dicembre".
    private var plannedSubtitle: LocalizedStringResource {
        let planned = plannedMovements
        let next = planned.first?.date?.formatted(.dateTime.day().month(.wide).locale(locale)) ?? ""
        switch planned.count {
        case 1: return "1 movimento, il \(next)"
        case let count: return "\(count) movimenti, il prossimo il \(next)"
        }
    }

    /// The movements that have happened, grouped by calendar day, newest first (they already come sorted by date).
    private var daySections: [DaySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: happenedMovements) { calendar.startOfDay(for: $0.date ?? .distantPast) }
        return grouped
            .map { DaySection(day: $0.key, movements: $0.value) }
            .sorted { $0.day > $1.day }
    }

    private func delete(_ movement: Movement) {
        let id = movement.objectID
        if selection == id { selection = nil }
        path.removeAll { $0 == id }
        context.delete(movement)
        do {
            try context.saveOrRollback()
            savedCount += 1
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// An entry at the top of the list to a management screen (accounts, recurring payments). A number in the
/// accent color means "something is waiting for you" (payments due, to be written down).
private struct ManageRow: View {
    let symbolName: String
    let tint: RGB
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    let badge: Int
    let action: () -> Void

    @Environment(ThemeStore.self) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CategoryIcon(symbolName: symbolName, tint: tint, label: title)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                if badge > 0 {
                    Text("\(badge)")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(theme.onAccentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(theme.accentColor, in: .capsule)
                        .accessibilityLabel(Text("\(badge) da registrare"))
                }

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One row: reads the movement when it changes, passes plain values to the design system row.
private struct MovementListRow: View {
    @ObservedObject var movement: Movement

    var body: some View {
        MovementRow(
            kind: movement.kind,
            category: movement.category,
            title: movement.displayTitle,
            subtitle: movement.displaySubtitle,
            amount: movement.amount
        )
    }
}

#if DEBUG

#Preview("MovementsView") {
    MovementsView()
        .previewScreen()
}

#endif

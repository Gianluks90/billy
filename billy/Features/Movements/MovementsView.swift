//
//  MovementsView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Movements tab: the list grouped by day, with an account filter, quick add and account management.
///
/// Layout: a `NavigationStack` with the list.
/// - iPhone (compact width): tapping a row pushes the detail.
/// - iPad and Mac (regular width): the detail sits at the side, in the native `.inspector` panel.
///
/// It is NOT a `NavigationSplitView` on purpose: this tab already lives inside the app's own sidebar
/// (`TabView` + `.sidebarAdaptable`), and on Mac a split view nested there merges with the outer one and shifts
/// the detail to the right by the width of the list.
struct MovementsView: View {
    @FetchRequest(sortDescriptors: [])
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Movement.date, ascending: false)])
    private var movements: FetchedResults<Movement>

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Account.name, ascending: true)])
    private var accounts: FetchedResults<Account>

    @Environment(\.managedObjectContext) private var context
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private enum Sheet: Identifiable {
        case newMovement
        case editMovement(Movement)
        case accounts

        var id: String {
            switch self {
            case .newMovement: "new"
            case .editMovement(let movement): movement.objectID.uriRepresentation().absoluteString
            case .accounts: "accounts"
            }
        }
    }

    /// The movement shown in the side panel (regular width).
    @State private var selection: NSManagedObjectID?
    /// The pushed screens (compact width).
    @State private var path: [NSManagedObjectID] = []
    @State private var accountFilter: Account?
    @State private var sheet: Sheet?
    @State private var problem: String?
    /// Bumped after each successful save: drives the haptic confirmation.
    @State private var savedCount = 0

    /// Regular width, and always on Mac (where the size class is nil): detail at the side.
    private var showsSideDetail: Bool { horizontalSizeClass != .compact }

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
            if let household = households.first {
                switch sheet {
                case .newMovement:
                    MovementForm(household: household, onSaved: { savedCount += 1 })
                case .editMovement(let movement):
                    MovementForm(household: household, editing: movement, onSaved: { savedCount += 1 })
                case .accounts:
                    AccountsView(household: household, onChanged: { savedCount += 1 })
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
        } else if filteredMovements.isEmpty {
            ContentUnavailableView {
                Label("Nessun movimento", systemImage: "list.bullet")
            } description: {
                Text(emptyDescription)
            } actions: {
                Button("Aggiungi un movimento") { sheet = .newMovement }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            }
            .screenBackground()
            .toolbar { toolbar }
        } else {
            list
                .toolbar { toolbar }
        }
    }

    private var list: some View {
        List(selection: $selection) {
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
        ToolbarItem(placement: .primaryAction) {
            Button("Nuovo movimento", systemImage: "plus") { sheet = .newMovement }
                .keyboardShortcut("n", modifiers: .command)
        }
        ToolbarItem(placement: .secondaryAction) {
            Button("Conti", systemImage: "creditcard") { sheet = .accounts }
        }
        ToolbarItem(placement: .secondaryAction) {
            Picker("Conto", selection: $accountFilter) {
                Text("Tutti i conti").tag(Account?.none)
                ForEach(accounts) { account in
                    Text(verbatim: account.name ?? "").tag(Optional(account))
                }
            }
            .pickerStyle(.menu)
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

    /// The movements grouped by calendar day, newest first (they already come sorted by date).
    private var daySections: [DaySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredMovements) { calendar.startOfDay(for: $0.date ?? .distantPast) }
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

#Preview("MovementsView") {
    MovementsView()
        .previewScreen()
}

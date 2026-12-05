//
//  PlannedMovementsView.swift
//  billy
//

import CoreData
import SwiftUI

/// The movements dated after today: planned, not happened yet, so they don't count in any total until their day.
/// Shown in a sheet from the "Futuri" row of the Movements tab, which only exists while there is something here.
/// They live apart from the others on purpose: the main list is what has happened.
struct PlannedMovementsView: View {
    let household: Household
    /// The account the Movements tab is filtered on, if any: the planned ones follow the same filter.
    var account: Account?
    var onChanged: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Movement.date, ascending: true)], predicate: .inPersonalHousehold)
    private var movements: FetchedResults<Movement>

    @State private var editing: Movement?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    ContentUnavailableView(
                        "Nessun movimento futuro",
                        systemImage: "calendar.badge.clock",
                        description: Text("Un movimento con una data futura compare qui e conta solo dal suo giorno.")
                    )
                } else {
                    list
                }
            }
            .screenBackground()
            .navigationTitle("Futuri")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
            }
            .sheet(item: $editing) { movement in
                MovementForm(household: household, editing: movement, onSaved: onChanged)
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
            ForEach(days) { day in
                Section {
                    ForEach(day.movements) { movement in
                        PlannedRow(movement: movement)
                            .listRowBackground(Palette.card)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = movement }
                            .accessibilityAction(named: "Modifica") { editing = movement }
                            .swipeActions {
                                Button("Elimina", systemImage: "trash", role: .destructive) { delete(movement) }
                            }
                            .contextMenu {
                                Button("Modifica", systemImage: "pencil") { editing = movement }
                                Button("Elimina", systemImage: "trash", role: .destructive) { delete(movement) }
                            }
                    }
                } header: {
                    Text(day.day, format: .dateTime.weekday(.wide).day().month(.wide))
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: Data

    private struct Day: Identifiable {
        let day: Date
        let movements: [Movement]
        var id: Date { day }
    }

    /// The planned movements (of the filtered account, if any) grouped by day, the nearest day first.
    private var days: [Day] {
        let calendar = Calendar.current
        let planned = movements.filter { movement in
            movement.isPlanned() && (account.map { movement.account == $0 || movement.destinationAccount == $0 } ?? true)
        }
        return Dictionary(grouping: planned) { calendar.startOfDay(for: $0.date ?? .distantFuture) }
            .map { Day(day: $0.key, movements: $0.value) }
            .sorted { $0.day < $1.day }
    }

    private func delete(_ movement: Movement) {
        context.delete(movement)
        do {
            try context.saveOrRollback()
            onChanged()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// One row: reads the movement when it changes, passes plain values to the design system row.
private struct PlannedRow: View {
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

#Preview("PlannedMovementsView") {
    PlannedMovementsViewPreview()
        .previewScreen()
}

/// A context of its own with the sample data and two planned movements, so the preview shows something
/// without touching the shared sample store.
private struct PlannedMovementsViewPreview: View {
    private let context: NSManagedObjectContext
    private let household: Household

    init() {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        _ = try? coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let household = PreviewData.populate(context)

        let account = household.sortedAccounts.first
        for (days, cents, note) in [(5, 4_500, "Ultima rata del frigorifero"), (21, 12_000, "Assicurazione")] {
            let movement = Movement(context: context)
            movement.kind = .expense
            movement.amountCents = Int64(cents)
            movement.category = .finanziamenti
            movement.note = note
            movement.date = Calendar.current.date(byAdding: .day, value: days, to: .now)
            movement.account = account
            movement.household = household
        }
        self.context = context
        self.household = household
    }

    var body: some View {
        PlannedMovementsView(household: household)
            .environment(\.managedObjectContext, context)
    }
}

#endif

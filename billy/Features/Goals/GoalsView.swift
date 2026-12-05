//
//  GoalsView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Obiettivi tab: goals are finish lines ("put aside 3.000 for the holiday", "save 5.000 this year"). Each one
/// is a counter that starts from zero and that the person raises (or lowers) as they go. A goal does not have to
/// be a purchase.
///
/// A `NavigationStack` with the list; tapping a goal pushes its detail. Like the Movements tab it is NOT a split
/// view: the tab already lives inside the app's sidebar.
struct GoalsView: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Goal.name, ascending: true)], predicate: .inPersonalHousehold)
    private var goals: FetchedResults<Goal>

    @FetchRequest(sortDescriptors: [], predicate: .personalHouseholds)
    private var households: FetchedResults<Household>

    @Environment(\.managedObjectContext) private var context
    @Environment(\.locale) private var locale

    private enum Sheet: Identifiable {
        case newGoal
        case newPlan

        var id: String {
            switch self {
            case .newGoal: "new-goal"
            case .newPlan: "new-plan"
            }
        }
    }

    @State private var path: [NSManagedObjectID] = []
    @State private var sheet: Sheet?
    /// Bumped after each change: drives the haptic confirmation.
    @State private var changeCount = 0

    private var household: Household? { households.first }
    private var currencyCode: String { household?.baseCurrencyCode ?? Money.defaultCurrencyCode }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Obiettivi")
                .navigationDestination(for: NSManagedObjectID.self) { id in
                    if let household, let goal = goals.first(where: { $0.objectID == id }) {
                        GoalDetailView(
                            goal: goal, household: household,
                            onChanged: { changeCount += 1 },
                            onDeleting: { path.removeAll() }
                        )
                    }
                }
        }
        .sensoryFeedback(.success, trigger: changeCount)
        .sheet(item: $sheet) { sheet in
            if let household {
                switch sheet {
                case .newGoal:
                    GoalForm(household: household, onSaved: { changeCount += 1 })
                case .newPlan:
                    PlanForm(household: household, onSaved: { changeCount += 1 })
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if household == nil {
            ContentUnavailableView(
                "Benvenuto",
                systemImage: "target",
                description: Text("Comincia dalla Home: dimmi come ti chiami e poi aggiungi il primo conto.")
            )
            .screenBackground()
        } else {
            list
        }
    }

    private var list: some View {
        List {
            Section {
                Button { sheet = .newGoal } label: {
                    Label("Nuovo obiettivo", systemImage: "plus.circle.fill")
                }
                Button { sheet = .newPlan } label: {
                    Label("Pianifica una spesa", systemImage: "calendar.badge.clock")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if goals.isEmpty {
                        Text("Un obiettivo è un punto d'arrivo: «metto da parte 3.000 per le vacanze», «risparmio 5.000 entro dicembre». Parti da zero e lo alzi quando metti da parte qualcosa.")
                    }
                    Text("Pianificare una spesa ti dice se regge, anche a rate. Non conta niente finché non la attivi: la ritrovi in Movimenti, sotto «Pianificati».")
                }
            }
            .listRowBackground(Palette.card)

            if !goals.isEmpty {
                Section {
                    ForEach(sortedGoals) { goal in
                        Button { path.append(goal.objectID) } label: {
                            GoalCard(goal: goal, currencyCode: currencyCode)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
    }

    /// Goals still to reach first (the one with the nearest deadline on top, those without a deadline after),
    /// then the ones already reached.
    private var sortedGoals: [Goal] {
        goals.sorted { lhs, rhs in
            let lhsDone = lhs.totalSavedCents >= lhs.targetCents && lhs.targetCents > 0
            let rhsDone = rhs.totalSavedCents >= rhs.targetCents && rhs.targetCents > 0
            if lhsDone != rhsDone { return !lhsDone }
            let lhsDate = lhs.deadline ?? .distantFuture, rhsDate = rhs.deadline ?? .distantFuture
            if lhsDate != rhsDate { return lhsDate < rhsDate }
            return (lhs.name ?? "") < (rhs.name ?? "")
        }
    }
}

/// A goal in the list: re-reads the goal when it changes and passes plain values to the design system block.
private struct GoalCard: View {
    @ObservedObject var goal: Goal
    let currencyCode: String

    @Environment(\.locale) private var locale

    var body: some View {
        let status = GoalMath.status(
            targetCents: goal.targetCents, savedCents: goal.totalSavedCents, deadline: goal.deadline, now: .now
        )
        GoalProgressBlock(
            title: goal.name ?? "",
            saved: Money(cents: status.savedCents, currencyCode: currencyCode),
            target: Money(cents: status.targetCents, currencyCode: currencyCode),
            message: GoalCopy.message(for: status, currencyCode: currencyCode, locale: locale)
        )
        .contentShape(Rectangle())
    }
}

#if DEBUG

#Preview("GoalsView") {
    GoalsView()
        .previewScreen()
}

#endif

//
//  HomeView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Home tab. Three states: first launch (ask the name), no accounts yet, and the living Home.
struct HomeView: View {
    // Like live queries on the database: the Home refreshes when the data changes. Accounts and movements are
    // watched too (not only the household), so adding or editing them updates the figures right away.
    // TODO(step 7): also watch goals when they become editable.
    @FetchRequest(sortDescriptors: [], animation: .default)
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [])
    private var accounts: FetchedResults<Account>

    @FetchRequest(sortDescriptors: [])
    private var movements: FetchedResults<Movement>

    @FetchRequest(sortDescriptors: [])
    private var recurringRules: FetchedResults<RecurringRule>

    /// Opens the Charts tab (the tabs live in `RootView`).
    var onShowCharts: () -> Void = {}

    @State private var showsRecurrences = false

    var body: some View {
        // Reading the results makes the dependency explicit: any insert, delete or edit re-evaluates the Home.
        let _ = (accounts.count, movements.count, recurringRules.count)

        Group {
            if let household = households.first {
                if accounts.isEmpty {
                    HomeNoAccounts(household: household)
                } else {
                    HomeContent(
                        snapshot: HomeSnapshot(household: household),
                        onShowRecurrences: { showsRecurrences = true },
                        onShowCharts: onShowCharts
                    )
                }
            } else {
                OnboardingView()
            }
        }
        .screenBackground()
        // Opened from the "In arrivo" block: the same screen as the Ricorrenze row of the Movimenti tab.
        .sheet(isPresented: $showsRecurrences) {
            if let household = households.first {
                RecurrencesView(household: household)
            }
        }
    }
}

/// The household exists but has no accounts yet: invite the user to add the first one.
struct HomeNoAccounts: View {
    let household: Household

    @State private var isAddingAccount = false
    @State private var savedCount = 0

    var body: some View {
        ContentUnavailableView {
            Label("Aggiungi il tuo primo conto", systemImage: "creditcard")
        } description: {
            Text("Una carta, un conto in banca, i contanti o i risparmi: da qui Billy può cominciare a raccontarti la giornata.")
        } actions: {
            Button("Aggiungi un conto") { isAddingAccount = true }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
        .sensoryFeedback(.success, trigger: savedCount)
        .sheet(isPresented: $isAddingAccount) {
            AccountForm(household: household, onSaved: { savedCount += 1 })
        }
    }
}

#Preview("Home · chiaro · viola") {
    HomeView().previewScreen(accent: .violet, appearance: .light)
}

#Preview("Home · scuro · viola") {
    HomeView().previewScreen(accent: .violet, appearance: .dark)
}

#Preview("Home · chiaro · arancio") {
    HomeView().previewScreen(accent: .orange, appearance: .light)
}

#Preview("Home · scuro · lime") {
    HomeView().previewScreen(accent: .lime, appearance: .dark)
}

#Preview("Home · schermo largo (iPad/Mac)", traits: .fixedLayout(width: 1024, height: 768)) {
    HomeView().previewScreen(accent: .pink, appearance: .light)
}

#Preview("Home · larghezza iPhone", traits: .fixedLayout(width: 393, height: 1000)) {
    HomeView().previewScreen(accent: .violet, appearance: .light)
}

#Preview("Home · nessun conto") {
    HomeNoAccountsPreview()
        .previewScreen()
}

private struct HomeNoAccountsPreview: View {
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if let household = try? context.currentHousehold() {
            HomeNoAccounts(household: household)
        }
    }
}

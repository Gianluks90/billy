//
//  HomeView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Home tab. Two states: Billy's welcome (first launch, until it is finished) and the living Home.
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

    /// Billy's welcome is running (see `OnboardingView`): it keeps the screen until the user finishes it.
    @AppStorage(OnboardingProgress.inProgressKey) private var onboardingInProgress = false

    @State private var showsRecurrences = false
    @State private var showsPlanned = false
    @State private var showsSettings = false

    #if os(macOS)
    // On the Mac the settings are the standard window (also ⌘,), not a sheet.
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        // Reading the results makes the dependency explicit: any insert, delete or edit re-evaluates the Home.
        let _ = (accounts.count, movements.count, recurringRules.count)

        Group {
            // The welcome also covers a household that has no accounts yet (it starts from the account question).
            if let household = households.first, !accounts.isEmpty, !onboardingInProgress {
                HomeContent(
                    snapshot: HomeSnapshot(household: household),
                    onShowRecurrences: { showsRecurrences = true },
                    onShowPlanned: { showsPlanned = true },
                    onShowCharts: onShowCharts,
                    onShowSettings: {
                        #if os(macOS)
                        openSettings()
                        #else
                        showsSettings = true
                        #endif
                    }
                )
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
        // From the user's dot in the header. Only on iPhone and iPad: the Mac has its own settings window.
        .sheet(isPresented: $showsSettings) {
            SettingsView(onDone: { showsSettings = false })
        }
        // A planned movement in "In arrivo" opens the same screen as the Programmati row of the Movimenti tab.
        .sheet(isPresented: $showsPlanned) {
            if let household = households.first {
                PlannedMovementsView(household: household)
            }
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

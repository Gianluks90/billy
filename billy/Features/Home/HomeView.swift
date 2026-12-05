//
//  HomeView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Home tab. Two states: Billy's welcome (first launch, until it is finished) and the living Home.
struct HomeView: View {
    // Like live queries on the database: the Home refreshes when the data changes. Accounts, movements and rules are
    // watched too (not only the household), so adding or removing them updates the figures right away; changes
    // INSIDE an object (a photo, a goal's deposits) come through `dataVersion`, below.
    @FetchRequest(sortDescriptors: [], predicate: .personalHouseholds, animation: .default)
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var accounts: FetchedResults<Account>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var movements: FetchedResults<Movement>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var recurringRules: FetchedResults<RecurringRule>

    @Environment(\.managedObjectContext) private var context

    /// Bumped at every change of the data. A `@FetchRequest` only redraws the screen when an object is added or
    /// removed, NOT when a field of one changes (a new photo, a deposit for a goal...): so the Home also listens to
    /// the context itself. It shows figures from all over the data, so redrawing at every change is what it needs.
    @State private var dataVersion = 0

    /// Opens the Charts tab (the tabs live in `RootView`).
    var onShowCharts: () -> Void = {}

    /// Billy's welcome is running (see `OnboardingView`): it keeps the screen until the user finishes it.
    @AppStorage(OnboardingProgress.inProgressKey) private var onboardingInProgress = false

    /// The cushion the user keeps aside (Settings): it lowers what the sentence says can be spent.
    @AppStorage(CushionSettings.key) private var storedCushion = 0

    @State private var showsRecurrences = false
    @State private var showsPlanned = false
    @State private var showsSettings = false

    #if os(macOS)
    // On the Mac the settings are the standard window (also ⌘,), not a sheet.
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        // Reading the results makes the dependency explicit: any insert, delete or edit re-evaluates the Home.
        let _ = (accounts.count, movements.count, recurringRules.count, dataVersion)

        Group {
            // The welcome also covers a household that has no accounts yet (it starts from the account question).
            if let household = households.first, !accounts.isEmpty, !onboardingInProgress {
                HomeContent(
                    snapshot: HomeSnapshot(household: household, cushionCents: CushionSettings.cents(fromStored: storedCushion)),
                    onShowRecurrences: { showsRecurrences = true },
                    onShowPlanned: { showsPlanned = true },
                    onShowCharts: onShowCharts,
                    onNudgeAnswer: { nudge, answer in answerNudge(nudge, answer, in: household) },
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
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSManagedObjectContextObjectsDidChange, object: context) {
                dataVersion += 1
            }
        }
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
        // A planned movement in "In arrivo" opens the same screen as the Futuri row of the Movimenti tab.
        .sheet(isPresented: $showsPlanned) {
            if let household = households.first {
                PlannedMovementsView(household: household)
            }
        }
    }

    /// What the user answered to Billy's question about the spending. The Home redraws by itself afterwards
    /// (a saved rule, or a remembered answer through `dataVersion`).
    private func answerNudge(_ nudge: Exaggeration, _ answer: ExaggerationAnswer, in household: Household) {
        do {
            try ExaggerationActions.apply(answer, to: nudge, household: household, context: context)
        } catch {
            // Nothing was saved: the question simply stays where it is.
        }
        // A remembered answer (kept in UserDefaults) changes no object, so the Home is told to look again.
        dataVersion += 1
    }
}

#if DEBUG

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

#endif

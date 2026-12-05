//
//  RootView.swift
//  billy
//

import CoreData
import SwiftUI

/// The app's navigation: the native `TabView`. On iPhone it is the tab bar; with `.sidebarAdaptable`
/// it becomes a sidebar on iPad and Mac. No custom bar on purpose.
///
/// The "+" next to the tabs is quick add, reachable from every page: the tab bar and, beside it, a separate round
/// button (like the compose button next to the search pill in Messages). It is a tab with the `prominent` role, which
/// is what makes the system draw it as that separate button. It is not a page: a tap on it takes the user to the
/// Movements tab and opens the form there (see `tabSelection`). On the Mac there is no such tab (see below).
struct RootView: View {
    private enum AppTab: Hashable {
        case home, movements, charts, goals
        /// Not a page: the "+" button (see the type's comment).
        case add
    }

    /// The selected tab, kept here so the Home can send the user to the Charts.
    @State private var selection: AppTab = .home
    @State private var showsNewMovement = false
    /// Bumped after each successful save: drives the haptic confirmation.
    @State private var savedCount = 0

    @FetchRequest(sortDescriptors: [], predicate: .personalHouseholds)
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var accounts: FetchedResults<Account>

    /// Billy's welcome is running: the Home keeps the screen, so there is nothing to add yet.
    @AppStorage(OnboardingProgress.inProgressKey) private var onboardingInProgress = false

    /// A movement needs a household and at least one account, and the welcome must be over.
    private var canAddMovement: Bool {
        !households.isEmpty && !accounts.isEmpty && !onboardingInProgress
    }

    /// Everything a tab tap goes through. The "+" is not a page, so it lands on Movements and opens the form.
    /// It must end on a REAL page: refusing the selection (leaving it where it was) made the system select the
    /// "+" tab for a moment and then bounce back, and the page flickered.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selection },
            set: { newValue in
                if newValue == .add {
                    selection = .movements
                    showsNewMovement = true
                } else {
                    selection = newValue
                }
            }
        )
    }

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView(onShowCharts: { selection = .charts })
            }
            Tab("Movimenti", systemImage: "list.bullet", value: AppTab.movements) {
                MovementsView()
            }
            Tab("Dati", systemImage: "chart.bar.xaxis", value: AppTab.charts) {
                ChartsView()
            }
            Tab("Obiettivi", systemImage: "target", value: AppTab.goals) {
                GoalsView()
            }
            // The settings are not a tab: they open from the user's dot on the Home (on the Mac, the usual
            // window: Billy > Settings, or ⌘,; see `billyApp`).
            // Not on the Mac: there the "+" is in the toolbar of Movements, and ⌘N is in the File menu.
            #if !os(macOS)
            if canAddMovement {
                Tab("Nuovo movimento", systemImage: "plus", value: AppTab.add, role: .prominent) {
                    Color.clear
                }
            }
            #endif
        }
        .tabViewStyle(.sidebarAdaptable)
        .sheet(isPresented: $showsNewMovement) {
            if let household = households.first {
                MovementForm(household: household, onSaved: { savedCount += 1 })
            }
        }
        .sensoryFeedback(.success, trigger: savedCount)
        // One action for everyone: the Mac toolbar button (environment) and the ⌘N menu item (focused value, nil
        // while there is nothing to add to: the item turns gray).
        .environment(\.newMovement, NewMovementAction { showsNewMovement = true })
        .focusedSceneValue(\.newMovement, canAddMovement ? NewMovementAction { showsNewMovement = true } : nil)
        #if os(macOS)
        // Below this the sidebar and the content squash each other. Only the Mac has resizable windows
        // like this: on iPad the system decides the size (split view, Stage Manager).
        .frame(minWidth: Self.minWindowWidth, minHeight: Self.minWindowHeight)
        #endif
    }

    #if os(macOS)
    private static let minWindowWidth: CGFloat = 650
    private static let minWindowHeight: CGFloat = 560
    #endif
}

#if DEBUG

#Preview("RootView · iPhone") {
    let store = EntitlementStore()
    return RootView()
        .environment(store)
        .environment(PurchaseObserver(entitlements: store))
        .previewScreen(accent: .violet, appearance: .light)
}

#endif

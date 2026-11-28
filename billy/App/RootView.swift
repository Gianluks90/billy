//
//  RootView.swift
//  billy
//

import SwiftUI

/// The app's navigation: the native `TabView`. On iPhone it is the tab bar; with `.sidebarAdaptable`
/// it becomes a sidebar on iPad and Mac. No custom bar on purpose.
struct RootView: View {
    private enum AppTab: Hashable {
        case home, movements, charts, goals, settings
    }

    /// The selected tab, kept here so the Home can send the user to the Charts.
    @State private var selection: AppTab = .home

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                HomeView(onShowCharts: { selection = .charts })
            }
            Tab("Movimenti", systemImage: "list.bullet", value: AppTab.movements) {
                MovementsView()
            }
            Tab("Grafici", systemImage: "chart.bar.xaxis", value: AppTab.charts) {
                ChartsView()
            }
            Tab("Obiettivi", systemImage: "target", value: AppTab.goals) {
                PlaceholderTab(title: "Obiettivi", systemImage: "target")
            }
            // On the Mac the settings are the usual window (Billy > Settings, or ⌘,): see `billyApp`.
            #if !os(macOS)
            Tab("Impostazioni", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
            #endif
        }
        .tabViewStyle(.sidebarAdaptable)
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

#Preview("RootView · iPhone") {
    let store = EntitlementStore()
    return RootView()
        .environment(store)
        .environment(PurchaseObserver(entitlements: store))
        .previewScreen(accent: .violet, appearance: .light)
}

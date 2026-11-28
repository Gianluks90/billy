//
//  RootView.swift
//  billy
//

import SwiftUI

/// The app's navigation: the native `TabView`. On iPhone it is the tab bar; with `.sidebarAdaptable`
/// it becomes a sidebar on iPad and Mac. No custom bar on purpose.
struct RootView: View {
    var body: some View {
        TabView {
            Tab("Home", systemImage: "house.fill") {
                HomeView()
            }
            Tab("Movimenti", systemImage: "list.bullet") {
                MovementsView()
            }
            Tab("Grafici", systemImage: "chart.bar.xaxis") {
                PlaceholderTab(title: "Grafici", systemImage: "chart.bar.xaxis")
            }
            Tab("Obiettivi", systemImage: "target") {
                PlaceholderTab(title: "Obiettivi", systemImage: "target")
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

#Preview("RootView · iPhone") {
    RootView().previewScreen(accent: .violet, appearance: .light)
}

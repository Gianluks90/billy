//
//  SettingsView.swift
//  billy
//

import SwiftUI

extension EnvironmentValues {
    /// How the data is stored in THIS run (the app sets it at launch; the user's choice may differ until restart).
    @Entry var activeStorageMode: StorageMode = .local
}

/// The settings: where the data lives and the Plus plan. More arrives with the style settings and the backup.
struct SettingsView: View {
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(\.activeStorageMode) private var activeMode

    /// The user's choice, in the same `UserDefaults` key that `StorageSettings` reads at launch.
    @AppStorage(StorageSettings.key) private var requestedRaw = StorageMode.local.rawValue

    private var requested: StorageMode { StorageMode(rawValue: requestedRaw) ?? .local }
    private var syncUnlocked: Bool { entitlements.isUnlocked(.iCloudSync) }

    var body: some View {
        NavigationStack {
            Form {
                dataSection
                plusSection
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Impostazioni")
        }
    }

    // MARK: Data

    private var dataSection: some View {
        Section {
            Toggle("Sincronizza con iCloud", isOn: syncBinding)
                .disabled(!syncUnlocked)
        } header: {
            Text("I tuoi dati")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(syncFooter)
                if requested != activeMode, syncUnlocked || requested == .local {
                    Text("Il cambiamento vale dalla prossima apertura di Billy.")
                }
            }
        }
        .listRowBackground(Palette.card)
    }

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var syncFooter: LocalizedStringKey {
        syncUnlocked
            ? "I dati stanno sempre anche su questo dispositivo. Con iCloud si sincronizzano tra i tuoi dispositivi."
            : "Per ora i tuoi dati stanno solo su questo dispositivo. La sincronizzazione tra dispositivi fa parte di Billy Plus."
    }

    private var syncBinding: Binding<Bool> {
        Binding(
            get: { requested == .iCloud && syncUnlocked },
            set: { requestedRaw = ($0 ? StorageMode.iCloud : StorageMode.local).rawValue }
        )
    }

    // MARK: Plus

    private var plusSection: some View {
        Section {
            LabeledContent("Il tuo piano") {
                Text(entitlements.plan == .plus ? "Billy Plus" : "Gratuito")
            }
            #if DEBUG
            // Until StoreKit exists: lets us try the Plus features. Not compiled into Release builds.
            Toggle("Plus attivo (solo test)", isOn: Binding(
                get: { entitlements.plan == .plus },
                set: { entitlements.setPlan($0 ? .plus : .free) }
            ))
            #endif
        } header: {
            Text("Billy Plus")
        }
        .listRowBackground(Palette.card)
    }
}

#Preview("Impostazioni · gratuito") {
    SettingsView()
        .environment(EntitlementStore())
        .previewScreen()
}

#Preview("Impostazioni · Plus") {
    let store = EntitlementStore()
    store.setPlan(.plus)
    return SettingsView()
        .environment(store)
        .previewScreen()
}

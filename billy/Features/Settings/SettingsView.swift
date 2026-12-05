//
//  SettingsView.swift
//  billy
//

import CloudKit
import CoreData
import StoreKit
import SwiftUI
import UniformTypeIdentifiers

extension EnvironmentValues {
    /// How the data is stored in THIS run (the app sets it at launch; the user's choice may differ until restart).
    @Entry var activeStorageMode: StorageMode = .local

    /// The store with the user's own data. Export and import work on this one only: with iCloud on there is also
    /// a shared store, which holds what other people shared with us. `nil` = a single-store stack (previews, tests).
    @Entry var privateStore: NSPersistentStore? = nil
}

/// The settings: where the data lives, the backup (always free) and the Plus plan. More arrives with the style settings.
struct SettingsView: View {
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(PurchaseObserver.self) private var purchases
    @Environment(\.activeStorageMode) private var activeMode
    @Environment(\.managedObjectContext) private var context
    @Environment(\.privateStore) private var privateStore

    // Backup: what is being exported, and the file waiting for the user's "yes" before it replaces the data.
    @State private var exportItem: BackupExport?
    @State private var exportType: UTType = .json
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingImport: PendingImport?

    // Plus: the store sheet and the offer code sheet.
    @State private var showsPlus = false
    @State private var isRedeemingCode = false

    /// The one message the screen can show at a time (a view can only have one `.alert`).
    @State private var notice: Notice?

    /// Whether this device can use iCloud. Read when the screen opens (never at launch) and again if the account
    /// changes while the app is open. Previews pass a fixed value so they never talk to CloudKit.
    @State private var iCloudStatus: ICloudStatus
    private let fixedICloudStatus: ICloudStatus?

    /// Set when the screen is shown as a sheet (from the user's dot on the Home): adds the "Fine" button.
    /// Nil in the Mac settings window, which closes with its own button.
    private let onDone: (() -> Void)?

    init(iCloudStatus: ICloudStatus? = nil, onDone: (() -> Void)? = nil) {
        self.onDone = onDone
        fixedICloudStatus = iCloudStatus
        _iCloudStatus = State(initialValue: iCloudStatus ?? .checking)
    }

    /// A backup that has been read and checked, but not imported yet.
    private struct PendingImport {
        var data: Data
        var summary: ImportSummary
    }

    private struct Notice {
        var title: LocalizedStringResource
        var text: String

        static func backup(_ text: String) -> Notice { Notice(title: "Copia di sicurezza", text: text) }
        static func plus(_ text: String) -> Notice { Notice(title: "Billy Plus", text: text) }
    }

    /// The user's choice, in the same `UserDefaults` key that `StorageSettings` reads at launch.
    @AppStorage(StorageSettings.key) private var requestedRaw = StorageMode.local.rawValue

    private var requested: StorageMode { StorageMode(rawValue: requestedRaw) ?? .local }
    private var syncUnlocked: Bool { entitlements.isUnlocked(.iCloudSync) }

    var body: some View {
        NavigationStack {
            Form {
                ProfileSettingsSection()
                BillySettingsSection()
                ReminderSettingsSection()
                CushionSettingsSection()
                dataSection
                backupSection
                plusSection
            }
            // Grouped on every platform: on the Mac the default style puts the labels in a column on the left
            // and the sections lose their boxes (the text ends up crushed, see the step 6a screenshot).
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Impostazioni")
            .toolbar {
                if let onDone {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fine", action: onDone)
                    }
                }
            }
            .fileExporter(
                isPresented: $isExporting,
                item: exportItem,
                contentTypes: [exportType],
                defaultFilename: exportFileName
            ) { result in
                exportItem = nil
                switch result {
                case .success: notice = .backup(String(localized: "Copia salvata."))
                case .failure(let error): notice = .backup(error.localizedDescription)
                }
            } onCancellation: {
                exportItem = nil
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                readBackup(result)
            }
            .confirmationDialog(
                "Sostituire tutti i dati?",
                isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                titleVisibility: .visible,
                presenting: pendingImport
            ) { pending in
                Button("Sostituisci i miei dati", role: .destructive) { runImport(pending) }
                Button("Annulla", role: .cancel) {}
            } message: { pending in
                Text("La copia contiene \(pending.summary.accounts) conti, \(pending.summary.movements) movimenti e \(pending.summary.recurringRules) ricorrenze. Quello che c'è ora in Billy viene cancellato e non si può recuperare.")
            }
            .alert(
                notice.map { Text($0.title) } ?? Text(verbatim: ""),
                isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
                presenting: notice
            ) { _ in
                Button("OK") {}
            } message: { notice in
                Text(notice.text)
            }
            .sheet(isPresented: $showsPlus) { PlusView() }
            // A code redeemed from this sheet hands its transaction to US, right here (only codes redeemed
            // outside the app, or by someone who already owns something, come through `Transaction.updates`).
            .offerCodeRedemption(options: [], isPresented: $isRedeemingCode) { result in
                switch result {
                case .success(let verification):
                    Task { await purchases.handle(verification) }
                case .failure(let error):
                    reportRedemptionFailure(error)
                    // The sheet can report an error even though the payment went through (seen in the Xcode
                    // test environment): read what the user owns anyway, so the app never stays out of date.
                    Task { await purchases.refresh() }
                }
            }
            // The plan is up to date every time the settings are opened, whatever happened in the meantime.
            .task { await purchases.refresh() }
            // The iCloud status: now, and again whenever the user signs in or out while the app is open.
            .task {
                guard fixedICloudStatus == nil else { return }
                iCloudStatus = await ICloudStatus.current()
                for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged) {
                    iCloudStatus = await ICloudStatus.current()
                }
            }
            // Whatever the user did (bought, redeemed a code, restored), the sheet closes by itself once Plus is on.
            .onChange(of: entitlements.plan) { _, plan in
                if plan == .plus { showsPlus = false }
            }
            // A failed restore is reported once.
            .onChange(of: purchases.problem) { _, problem in
                guard let problem else { return }
                notice = .plus(problem)
                purchases.clearProblem()
            }
        }
    }

    // MARK: Backup

    private var backupSection: some View {
        Section {
            Button("Esporta tutto (JSON)", systemImage: "square.and.arrow.up") { export(.json) }
            Button("Esporta i movimenti (CSV)", systemImage: "tablecells") { export(.commaSeparatedText) }
            Button("Importa una copia…", systemImage: "square.and.arrow.down") { isImporting = true }
        } header: {
            Text("Copia di sicurezza")
        } footer: {
            Text("Il file JSON contiene tutto e si può reimportare, anche su un altro dispositivo. Il CSV è solo per i fogli di calcolo. Esportare e importare è sempre gratis.")
        }
        .listRowBackground(Palette.card)
    }

    /// Base name only: the save dialog adds the extension of the chosen type.
    private var exportFileName: String {
        URL(filePath: DataBackup.suggestedFileName(extension: "json")).deletingPathExtension().lastPathComponent
    }

    private func export(_ type: UTType) {
        do {
            let data = type == .json
                ? try DataBackup.exportJSON(from: context, store: privateStore)
                : try DataBackup.exportCSV(from: context, store: privateStore)
            exportType = type
            exportItem = BackupExport(data: data)
            isExporting = true
        } catch {
            notice = .backup(error.localizedDescription)
        }
    }

    /// Reads the chosen file and checks it. Nothing changes yet: the user confirms first.
    private func readBackup(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            // Files picked outside the app's sandbox need explicit permission for the time we read them.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            pendingImport = PendingImport(data: data, summary: try DataBackup.inspect(data))
        } catch {
            notice = .backup(error.localizedDescription)
        }
    }

    private func runImport(_ pending: PendingImport) {
        do {
            let summary = try DataBackup.importJSON(pending.data, into: context, store: privateStore)
            notice = .backup(String(localized: "Fatto: \(summary.accounts) conti e \(summary.movements) movimenti ripristinati."))
        } catch {
            notice = .backup(error.localizedDescription)
        }
    }

    // MARK: Data

    private var dataSection: some View {
        Section {
            Toggle("Sincronizza con iCloud", isOn: syncBinding)
                .disabled(!syncUnlocked)
            LabeledContent("Account iCloud") {
                iCloudStatusText
                    // The symbol is part of the text: VoiceOver should just say the words.
                    .accessibilityLabel(Text(verbatim: iCloudStatusTitle))
            }
        } header: {
            Text("I tuoi dati")
        } footer: {
            dataFooter
        }
        .listRowBackground(Palette.card)
    }

    /// The footer of the data section: the paragraphs that apply, as ONE `Text`. A stack of texts in a section
    /// footer made the card grow with empty space under its rows (seen on the iPhone).
    private var dataFooter: Text {
        var paragraphs: [Text] = [Text(syncFooter)]
        if requested != activeMode, syncUnlocked || requested == .local {
            paragraphs.append(Text("Il cambiamento vale dalla prossima apertura di Billy."))
        }
        // Only when the user actually wants the sync: otherwise "not signed in" is just information.
        if requested == .iCloud, syncUnlocked, let note = iCloudNote {
            paragraphs.append(Text(note))
            paragraphs.append(Text("Intanto i dati restano su questo dispositivo, e si sincronizzeranno appena iCloud sarà disponibile."))
        }
        return paragraphs.dropFirst().reduce(paragraphs[0]) { Text("\($0)\n\n\($1)") }
    }

    /// The status in words, and a symbol next to them: never just a color.
    private var iCloudStatusTitle: String {
        switch iCloudStatus {
        case .checking: String(localized: "Controllo…")
        case .available: String(localized: "Connesso")
        case .noAccount: String(localized: "Non connesso")
        case .restricted: String(localized: "Limitato")
        case .temporarilyUnavailable: String(localized: "Non disponibile ora")
        case .unknown: String(localized: "Non so")
        }
    }

    private var iCloudStatusSymbol: String? {
        switch iCloudStatus {
        case .checking: nil
        case .available: "checkmark.icloud"
        case .noAccount: "icloud.slash"
        case .restricted: "lock.icloud"
        case .temporarilyUnavailable: "exclamationmark.icloud"
        case .unknown: "questionmark.circle"
        }
    }

    /// Symbol and words as ONE `Text`. A `Label` (or a spinner) inside a `LabeledContent` made this row about
    /// 180 pt tall on the iPhone, with empty space under the text: a plain `Text`, like the plan row, doesn't.
    private var iCloudStatusText: Text {
        guard let symbol = iCloudStatusSymbol else { return Text(verbatim: iCloudStatusTitle) }
        return Text("\(Image(systemName: symbol)) \(iCloudStatusTitle)")
    }

    // Typed as LocalizedStringKey so the literals are translatable (a switch of literals would become plain Strings).
    private var iCloudNote: LocalizedStringKey? {
        switch iCloudStatus {
        case .checking, .available: nil
        case .noAccount: "Su questo dispositivo non hai fatto l'accesso a iCloud: entra dalle impostazioni di sistema."
        case .restricted: "iCloud è limitato su questo dispositivo (controlli parentali o profilo di gestione)."
        case .temporarilyUnavailable: "iCloud non è disponibile in questo momento. Riprova tra poco."
        case .unknown: "Non riesco a controllare lo stato di iCloud."
        }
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
            if entitlements.plan == .plus {
                // Subscribers manage (or cancel) the subscription in their Apple account; the one-time
                // purchase has nothing to manage, so this is only a way out for the first kind.
                Link("Gestisci l'abbonamento", destination: Self.subscriptionsURL)
            } else {
                Button("Scopri Billy Plus", systemImage: "sparkles") { showsPlus = true }
            }
            Button("Ho un codice", systemImage: "gift") { isRedeemingCode = true }
            Button("Ripristina gli acquisti", systemImage: "arrow.clockwise") {
                Task { await purchases.restore() }
            }
            .disabled(purchases.isRestoring)
            #if DEBUG
            // Lets us try the Plus features without buying. Not compiled into Release builds.
            Toggle("Plus attivo (solo test)", isOn: Binding(
                get: { entitlements.debugPlan == .plus },
                set: { entitlements.setDebugPlan($0 ? .plus : .free) }
            ))
            #endif
        } header: {
            Text("Billy Plus")
        } footer: {
            Text("Plus sblocca la sincronizzazione con iCloud. Tutto il resto, copia di sicurezza compresa, è gratis. Hai un codice di un amico? Usa «Ho un codice».")
        }
        .listRowBackground(Palette.card)
    }

    /// Closing the sheet is not a failure: nothing to say. Anything else gets a sentence in Italian instead of
    /// StoreKit's raw English text (the technical detail is only added in DEBUG builds, to help us find the cause).
    private func reportRedemptionFailure(_ error: any Error) {
        if let storeError = error as? StoreKitError, case .userCancelled = storeError { return }
        var text = String(localized: "Non sono riuscito a riscattare il codice. Riprova tra poco: se hai già Billy Plus, non serve.")
        #if DEBUG
        text += "\n\n\(error)"
        #endif
        notice = .plus(text)
    }

    private static let subscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!
}

#if DEBUG

#Preview("Impostazioni · gratuito") {
    let store = EntitlementStore()
    return SettingsView(iCloudStatus: .available)
        .environment(store)
        .environment(PurchaseObserver(entitlements: store))
        .previewScreen()
}

#Preview("Impostazioni · Plus") {
    let store = EntitlementStore()
    store.applyPurchases(.plus)
    return SettingsView(iCloudStatus: .noAccount)
        .environment(store)
        .environment(PurchaseObserver(entitlements: store))
        .previewScreen()
}

#endif

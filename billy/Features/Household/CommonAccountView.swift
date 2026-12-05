//
//  CommonAccountView.swift
//  billy
//

import CloudKit
import CoreData
import SwiftUI

/// The common account: accounts and movements shared with ONE other person, kept apart from the personal ones.
/// Opened from the "Conto in comune" row at the top of the Movements list.
///
/// It is its own graph (a second household), so nothing in it counts for the Home sentence, the charts or the
/// forecast: those stay about the user's own money.
struct CommonAccountView: View {
    @FetchRequest(
        sortDescriptors: [],
        predicate: NSPredicate(format: "kindRaw == %@", HouseholdKind.common.rawValue)
    )
    private var households: FetchedResults<Household>

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \Movement.date, ascending: false)],
        predicate: NSPredicate(format: "household.kindRaw == %@", HouseholdKind.common.rawValue)
    )
    private var movements: FetchedResults<Movement>

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.activeStorageMode) private var storageMode
    @Environment(\.privateStore) private var privateStore

    private enum Sheet: Identifiable {
        case newMovement
        case editMovement(Movement)
        case accounts
        case invite(CommonSharing.Invitation)

        var id: String {
            switch self {
            case .newMovement: "new"
            case .editMovement(let movement): movement.objectID.uriRepresentation().absoluteString
            case .accounts: "accounts"
            case .invite(let invitation): invitation.id.uuidString
            }
        }
    }

    @State private var sheet: Sheet?
    @State private var problem: String?
    @State private var isWorking = false
    @State private var savedCount = 0

    /// Both people can write here: the account only makes sense with iCloud on (the share is a CloudKit thing).
    private var canShare: Bool { storageMode == .iCloud }

    private var household: Household? { households.first }

    var body: some View {
        NavigationStack {
            Group {
                if let household {
                    content(for: household)
                } else {
                    intro
                }
            }
            .screenBackground()
            .navigationTitle("Conto in comune")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
                if let household, !household.sortedAccounts.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Nuovo movimento", systemImage: "plus") { sheet = .newMovement }
                    }
                }
            }
            .sheet(item: $sheet) { sheet in
                sheetContent(sheet)
            }
            .alert("Qualcosa non va", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: problem ?? "")
            }
            .sensoryFeedback(.success, trigger: savedCount)
            // Whoever accepted an invitation finds only the other person in it: add themselves.
            .task(id: household?.objectID) {
                guard let household else { return }
                _ = try? await CommonAccount.ensureMyPerson(in: household, context: context)
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    // MARK: Before there is one

    private var intro: some View {
        ContentUnavailableView {
            Label("Un conto in due", systemImage: "person.2")
        } description: {
            if canShare {
                Text("Crea un conto in comune e invita una persona: vedrete entrambi gli stessi movimenti, e ognuno resta riconoscibile. I tuoi soldi personali non si mischiano.")
            } else {
                Text("Il conto in comune si sincronizza con iCloud: attiva la sincronizzazione (Billy Plus) dalle Impostazioni e poi torna qui.")
            }
        } actions: {
            if canShare {
                Button("Crea il conto in comune") { create() }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(isWorking)
            }
        }
    }

    // MARK: Once there is one

    private func content(for household: Household) -> some View {
        List {
            Section {
                ForEach(household.sortedPeople) { person in
                    PersonRow(person: person, isMe: person.userRecordID != nil && person.userRecordID == CurrentUser.recordName)
                }
                if canShare {
                    Button {
                        invite(household)
                    } label: {
                        Label(
                            household.sortedPeople.count > 1 ? "Gestisci chi partecipa" : "Invita una persona",
                            systemImage: "person.badge.plus"
                        )
                    }
                    .disabled(isWorking)
                }
            } header: {
                Text("Persone")
            } footer: {
                if !canShare {
                    Text("La sincronizzazione con iCloud è spenta: il conto in comune non si aggiorna finché non la riaccendi.")
                } else if household.sortedPeople.count < 2 {
                    Text("Chi riceve l'invito deve avere Billy e usare iCloud.")
                }
            }
            .listRowBackground(Palette.card)

            Section {
                Button { sheet = .accounts } label: {
                    HStack {
                        Label("Conti", systemImage: "creditcard")
                        Spacer(minLength: 8)
                        Text(accountsSubtitle(household))
                            .foregroundStyle(Palette.muted)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.muted)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listRowBackground(Palette.card)

            if household.sortedAccounts.isEmpty {
                Section {
                    Text("Aggiungi un conto per cominciare a scrivere le spese in comune.")
                        .foregroundStyle(Palette.muted)
                }
                .listRowBackground(Palette.card)
            } else if movements.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Nessun movimento", systemImage: "list.bullet")
                            .font(.headline)
                        Text("Scrivi la prima spesa in comune: la vedrà anche l'altra persona.")
                            .foregroundStyle(Palette.muted)
                        Button("Aggiungi un movimento") { sheet = .newMovement }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                    }
                    .padding(.vertical, 8)
                }
                .listRowBackground(Palette.card)
            }

            ForEach(daySections) { section in
                Section {
                    ForEach(section.movements) { movement in
                        Button { sheet = .editMovement(movement) } label: {
                            CommonMovementRow(movement: movement)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Palette.card)
                        .swipeActions {
                            Button("Elimina", systemImage: "trash", role: .destructive) { delete(movement) }
                        }
                    }
                } header: {
                    Text(section.day, format: .dateTime.weekday(.wide).day().month(.wide))
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        if let household {
            switch sheet {
            case .newMovement:
                MovementForm(household: household, onSaved: { savedCount += 1 })
            case .editMovement(let movement):
                MovementForm(household: household, editing: movement, onSaved: { savedCount += 1 })
            case .accounts:
                AccountsView(household: household, onChanged: { savedCount += 1 })
            case .invite(let invitation):
                #if os(macOS)
                EmptyView()
                #else
                CloudSharingSheet(invitation: invitation, title: household.name ?? CommonAccount.defaultName)
                    .ignoresSafeArea()
                #endif
            }
        }
    }

    // MARK: Data

    private struct DaySection: Identifiable {
        let day: Date
        let movements: [Movement]
        var id: Date { day }
    }

    /// Newest day first (the movements already come sorted by date).
    private var daySections: [DaySection] {
        let calendar = Calendar.current
        return Dictionary(grouping: movements) { calendar.startOfDay(for: $0.date ?? .distantPast) }
            .map { DaySection(day: $0.key, movements: $0.value) }
            .sorted { $0.day > $1.day }
    }

    private func accountsSubtitle(_ household: Household) -> LocalizedStringResource {
        switch household.sortedAccounts.count {
        case 1: "1 conto"
        case let count: "\(count) conti"
        }
    }

    // MARK: Actions

    private func create() {
        isWorking = true
        Task {
            defer { isWorking = false }
            // Know who I am BEFORE writing the creator's person, so it carries the account from the start.
            await CurrentUser.refresh()
            do {
                try CommonAccount.createIfNeeded(in: context, privateStore: privateStore)
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    /// Asks CloudKit for the invitation (it may take a moment) and shows the system sharing screen.
    private func invite(_ household: Household) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                await CurrentUser.refresh()
                let invitation = try await CommonSharing.invitation(for: household)
                #if os(macOS)
                CommonSharing.present(invitation)
                #else
                sheet = .invite(invitation)
                #endif
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func delete(_ movement: Movement) {
        context.delete(movement)
        do {
            try context.saveOrRollback()
            savedCount += 1
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A person of the common account: badge and name, with "tu" for the person using this device.
private struct PersonRow: View {
    @ObservedObject var person: Person
    let isMe: Bool

    var body: some View {
        HStack(spacing: 12) {
            AuthorBadge(initial: person.initial ?? "", colorHex: person.colorHex ?? "", photoData: person.photoData)
            Text(verbatim: person.name ?? "")
            if isMe {
                Text("tu")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
            }
        }
    }
}

/// One movement: reads it when it changes (the subtitle carries the author, the point of this screen).
private struct CommonMovementRow: View {
    @ObservedObject var movement: Movement

    var body: some View {
        MovementRow(
            kind: movement.kind,
            category: movement.category,
            title: movement.displayTitle,
            subtitle: movement.displaySubtitle,
            amount: movement.amount
        )
        .contentShape(Rectangle())
    }
}

// MARK: Alerts for invitations that arrive from outside

private struct InvitationAlerts: ViewModifier {
    @State private var inbox = InvitationInbox.shared

    func body(content: Content) -> some View {
        content.alert(
            title,
            isPresented: Binding(get: { inbox.notice != nil }, set: { if !$0 { inbox.notice = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message)
        }
    }

    private var title: LocalizedStringKey {
        switch inbox.notice {
        case .needsICloud: "Hai un invito"
        case .joined: "Sei dentro"
        case .failed: "Invito non accettato"
        case nil: ""
        }
    }

    private var message: LocalizedStringKey {
        switch inbox.notice {
        case .needsICloud:
            "Per entrare nel conto in comune serve la sincronizzazione con iCloud: attivala dalle Impostazioni (Billy Plus), poi apri di nuovo l'invito."
        case .joined:
            "Il conto in comune arriva tra un momento: lo trovi in cima ai Movimenti."
        case .failed(let reason):
            "\(reason)"
        case nil:
            ""
        }
    }
}

extension View {
    /// Tells the user what happened when they opened an invitation to the common account.
    func invitationAlerts() -> some View {
        modifier(InvitationAlerts())
    }
}

#if !os(macOS)
import UIKit

/// The system screen to invite people and manage who is in (UIKit: SwiftUI has no native view for it).
/// `UIViewControllerRepresentable` is the bridge that lets a UIKit screen live inside SwiftUI, like a web
/// component wrapper in Angular.
private struct CloudSharingSheet: UIViewControllerRepresentable {
    let invitation: CommonSharing.Invitation
    let title: String

    func makeCoordinator() -> Coordinator { Coordinator(title: title) }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: invitation.share, container: invitation.container)
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let title: String

        init(title: String) { self.title = title }

        func itemTitle(for csc: UICloudSharingController) -> String? { title }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            // The system screen already shows the error; nothing else to do here.
        }
    }
}
#endif

#if DEBUG

#Preview("CommonAccountView") {
    CommonAccountView()
        .previewScreen()
}

#endif

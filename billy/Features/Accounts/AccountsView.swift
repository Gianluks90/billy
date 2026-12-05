//
//  AccountsView.swift
//  billy
//

import CoreData
import SwiftUI

/// Manage the accounts: list with balances, add, edit (tap) and delete (swipe).
/// Shown in a sheet from the Movements tab.
struct AccountsView: View {
    let household: Household
    var onChanged: () -> Void = {}

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss

    // Only the accounts of THIS household: the personal list and the common one use the same screen.
    @FetchRequest private var accounts: FetchedResults<Account>

    init(household: Household, onChanged: @escaping () -> Void = {}) {
        self.household = household
        self.onChanged = onChanged
        _accounts = FetchRequest(
            sortDescriptors: [NSSortDescriptor(keyPath: \Account.name, ascending: true)],
            predicate: .inHousehold(household)
        )
    }

    private enum Sheet: Identifiable {
        case new
        case edit(Account)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let account): account.objectID.uriRepresentation().absoluteString
            }
        }
    }

    @State private var sheet: Sheet?
    @State private var accountToDelete: Account?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Group {
                if accounts.isEmpty {
                    ContentUnavailableView {
                        Label("Nessun conto", systemImage: "creditcard")
                    } description: {
                        Text("Aggiungi il primo conto: una carta, un conto in banca, i contanti o i risparmi.")
                    } actions: {
                        Button("Aggiungi un conto") { sheet = .new }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                    }
                } else {
                    list
                }
            }
            .screenBackground()
            .navigationTitle("Conti")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nuovo conto", systemImage: "plus") { sheet = .new }
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .new:
                    AccountForm(household: household, onSaved: onChanged)
                case .edit(let account):
                    AccountForm(household: household, editing: account, onSaved: onChanged)
                }
            }
            .confirmationDialog(
                "Eliminare il conto?",
                isPresented: Binding(get: { accountToDelete != nil }, set: { if !$0 { accountToDelete = nil } }),
                titleVisibility: .visible,
                presenting: accountToDelete
            ) { account in
                Button("Elimina conto e movimenti", role: .destructive) { delete(account) }
            } message: { account in
                Text(deletionMessage(for: account))
            }
            .alert("Non posso eliminare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: problem ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }

    private var list: some View {
        List {
            Section {
                ForEach(accounts) { account in
                    Button { sheet = .edit(account) } label: {
                        AccountListRow(account: account)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Palette.card)
                    .swipeActions {
                        Button("Elimina", systemImage: "trash", role: .destructive) { accountToDelete = account }
                    }
                }
            } footer: {
                Text("Tocca un conto per modificarlo o correggerne il saldo. Scorri per eliminarlo.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    /// What deleting the account takes with it, in plain words.
    private func deletionMessage(for account: Account) -> LocalizedStringKey {
        let movements = account.outgoingMovements?.count ?? 0
        let transfersIn = (account.incomingMovements as? Set<Movement>)?.filter { $0.kind == .transfer }.count ?? 0
        switch (movements, transfersIn) {
        case (0, 0): return "Il conto verrà eliminato."
        case (_, 0): return "Verranno eliminati anche i suoi \(movements) movimenti. Non si può annullare."
        case (0, _): return "I \(transfersIn) trasferimenti arrivati su questo conto resteranno, senza conto di destinazione. Non si può annullare."
        default: return "Verranno eliminati anche i suoi \(movements) movimenti; i \(transfersIn) trasferimenti arrivati qui resteranno, senza conto di destinazione. Non si può annullare."
        }
    }

    private func delete(_ account: Account) {
        context.delete(account)
        do {
            try context.saveOrRollback()
            onChanged()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Reads the account when it changes (edits, new movements) and shows its row.
private struct AccountListRow: View {
    @ObservedObject var account: Account

    var body: some View {
        AccountRow(
            kind: account.kind,
            name: account.name ?? "",
            balance: account.balance,
            isSavings: account.isSavings
        )
        .contentShape(Rectangle())
    }
}

#if DEBUG

#Preview("AccountsView") {
    AccountsViewPreview()
        .previewScreen()
}

private struct AccountsViewPreview: View {
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if let household = try? context.currentHousehold() {
            AccountsView(household: household)
        }
    }
}

#endif

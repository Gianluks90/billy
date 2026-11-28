//
//  MovementDetailView.swift
//  billy
//

import CoreData
import SwiftUI

/// All the details of one movement, with edit and delete.
struct MovementDetailView: View {
    // NSManagedObject is the one kind of model that uses ObservableObject: the view refreshes after an edit.
    @ObservedObject var movement: Movement
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var confirmingDelete = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        if movement.kind == .transfer {
                            CategoryIcon(symbolName: movement.kind.symbolName, tint: MovementKind.transferTintRGB, label: movement.kind.title)
                        } else {
                            CategoryIcon(movement.category)
                        }
                        Text(movement.kind.title)
                            .font(.headline)
                            .foregroundStyle(Palette.muted)
                    }
                    AmountText(displayedAmount, style: movement.kind == .transfer ? .plain : .signed)
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.clear)
            }

            Section {
                if movement.kind != .transfer {
                    LabeledContent("Categoria") {
                        Text(movement.category.title)
                    }
                    if let subcategory = movement.subcategory?.name, !subcategory.isEmpty {
                        LabeledContent("Sottocategoria", value: subcategory)
                    }
                }
                LabeledContent(accountLabel, value: movement.account?.name ?? "—")
                if movement.kind == .transfer {
                    LabeledContent("A", value: movement.destinationAccount?.name ?? "—")
                }
                if let date = movement.date {
                    LabeledContent("Data") {
                        Text(date, format: .dateTime.weekday(.wide).day().month(.wide).year())
                    }
                }
                if let author = movement.author?.name, !author.isEmpty {
                    LabeledContent("Chi", value: author)
                }
            }
            .listRowBackground(Palette.card)

            if let note = movement.note, !note.isEmpty {
                Section("Nota") {
                    Text(verbatim: note)
                }
                .listRowBackground(Palette.card)
            }

            // Actions live in the content, not in the toolbar: this view is shown both pushed (iPhone) and in the
            // side panel (iPad, Mac), where toolbar items are not reliable.
            Section {
                Button("Modifica movimento", action: onEdit)
                // macOS does not color the destructive role by itself.
                Button("Elimina movimento", role: .destructive) { confirmingDelete = true }
                    .foregroundStyle(.red)
            }
            .listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle(Text(verbatim: movement.displayTitle))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .confirmationDialog("Eliminare il movimento?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Elimina", role: .destructive, action: onDelete)
        } message: {
            Text("Non si può annullare.")
        }
    }

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var accountLabel: LocalizedStringKey { movement.kind == .transfer ? "Da" : "Conto" }

    /// Transfers show the plain amount; the others show it with the sign of their kind.
    private var displayedAmount: Money {
        movement.kind == .transfer ? movement.amount : movement.signedAmount
    }
}

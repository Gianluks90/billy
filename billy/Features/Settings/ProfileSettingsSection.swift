//
//  ProfileSettingsSection.swift
//  billy
//

import CoreData
import PhotosUI
import SwiftUI

extension PhotosPickerItem {
    /// What the photo picker chose, as the small square JPEG that is saved (see `ProfilePhoto`). Nil if it can't be read.
    func profilePhotoData() async -> Data? {
        guard let data = try? await loadTransferable(type: Data.self) else { return nil }
        // Off the main actor: decoding a big photo is the heavy part.
        return await Task.detached { ProfilePhoto.prepare(data) }.value
    }
}

/// "Il tuo profilo", the first section of the settings: the photo that the people sharing an account with you see
/// next to what you did. Without one there is the initial on the person's color, as ever.
///
/// The photo is saved on the person, in the household, so it reaches the other people of a shared account like any
/// other data. The photo picker needs no permission: the app only receives the photo that was chosen.
struct ProfileSettingsSection: View {
    @FetchRequest(sortDescriptors: [], predicate: .personalHouseholds)
    private var households: FetchedResults<Household>

    var body: some View {
        // TODO(step 6): this is the person of the CloudKit user record, not "the first by name".
        if let person = households.first?.currentPerson {
            ProfileRows(person: person)
        }
    }
}

private struct ProfileRows: View {
    @ObservedObject var person: Person

    @Environment(\.managedObjectContext) private var context

    @State private var pickerItem: PhotosPickerItem?
    @State private var problem: String?

    var body: some View {
        Section {
            HStack(spacing: 16) {
                AuthorBadge(initial: person.initial ?? "", colorHex: person.colorHex ?? "", photoData: person.photoData, diameter: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: person.name ?? "")
                        .font(.headline)
                    PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                        Label(person.photoData == nil ? "Scegli una foto" : "Cambia foto", systemImage: "photo")
                    }
                }
            }
            if person.photoData != nil {
                Button("Togli la foto", systemImage: "trash", role: .destructive) { removePhoto() }
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Il tuo profilo")
        } footer: {
            Text("La foto la vede chi condivide un conto con te. La tengo piccola e quadrata, così viaggia leggera.")
        }
        .listRowBackground(Palette.card)
        .task(id: pickerItem) {
            guard let item = pickerItem else { return }
            defer { pickerItem = nil }
            guard let data = await item.profilePhotoData() else {
                problem = String(localized: "Non riesco a leggere questa foto. Prova con un'altra.")
                return
            }
            person.photoData = data
            save()
        }
        .alert("Non posso salvare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: problem ?? "")
        }
    }

    private func removePhoto() {
        person.photoData = nil
        save()
    }

    private func save() {
        do {
            try context.saveOrRollback()
        } catch {
            problem = error.localizedDescription
        }
    }
}

#if DEBUG

#Preview("Profilo") {
    Form { ProfileSettingsSection() }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .previewScreen()
}

#endif

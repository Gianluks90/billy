//
//  CushionSettingsSection.swift
//  billy
//

import SwiftUI

/// The cushion, as a section of the settings: the money to keep aside, that Billy never counts as spendable.
/// Personal, so it lives in `UserDefaults` (see `CushionSettings`).
struct CushionSettingsSection: View {
    @AppStorage(CushionSettings.key) private var stored = 0

    /// What is in the field. It is saved as it is typed, as soon as it reads as an amount; an empty field is zero.
    @State private var text = ""
    @FocusState private var isFocused: Bool

    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            LabeledContent("Cuscinetto") {
                HStack(spacing: 4) {
                    TextField("0", text: $text)
                        .focused($isFocused)
                        .multilineTextAlignment(.trailing)
                        // On Mac the field does not stretch: pin it against the currency symbol.
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .monospacedDigit()
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .onChange(of: text) { save() }
                    Text(verbatim: Money.currencySymbol(for: Money.defaultCurrencyCode, locale: locale))
                        .foregroundStyle(Palette.muted)
                }
            }
        } header: {
            Text("Soldi da parte")
        } footer: {
            Text("Quanto vuoi tenere sempre da parte. Non lo conto tra i soldi che puoi spendere, e «Posso permettermelo?» non lo lascia toccare.")
        }
        .listRowBackground(Palette.card)
        .onAppear { text = fieldText(forStored: stored) }
        // Leaving the field with something that doesn't read as an amount (e.g. "12,345") shows what is saved.
        .onChange(of: isFocused) {
            if !isFocused { text = fieldText(forStored: stored) }
        }
    }

    private func fieldText(forStored stored: Int) -> String {
        let cents = CushionSettings.cents(fromStored: stored)
        return cents == 0 ? "" : Money(cents: cents).inputText(locale: locale)
    }

    /// Saves the field when it reads as an amount; an empty field means no cushion. Anything else is left alone
    /// (the person is probably still typing).
    private func save() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            stored = 0
        } else if let money = Money(input: trimmed, locale: locale), money.cents <= Int64(Int.max) {
            stored = Int(money.cents)
        }
    }
}

#if DEBUG

#Preview("Cuscinetto") {
    Form { CushionSettingsSection() }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .previewScreen()
}

#endif

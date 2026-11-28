//
//  OnboardingView.swift
//  billy
//

import CoreData
import SwiftUI

/// First launch: ask the name, then create the household and the user's person.
struct OnboardingView: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(ThemeStore.self) private var theme

    @State private var name = ""
    @State private var problem: String?
    @FocusState private var nameFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Wordmark()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Ciao! Come ti chiami?")
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    Text("Billy ti darà del tu e userà il tuo nome nelle sue frasi.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                }

                BlockCard {
                    TextField("Il tuo nome", text: $name)
                        .font(.title3)
                        .focused($nameFocused)
                        .submitLabel(.go)
                        .onSubmit(start)
                        #if os(iOS)
                        .textContentType(.givenName)
                        #endif
                }

                Button(action: start) {
                    Text("Inizia")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(trimmedName.isEmpty)
            }
            .padding(Metrics.screenPadding)
            .frame(maxWidth: Metrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.bg.ignoresSafeArea())
        .alert("Non posso continuare", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: problem ?? "")
        }
        .task { nameFocused = true }
    }

    private func start() {
        guard !trimmedName.isEmpty else { return }
        do {
            try HouseholdSetup.createIfNeeded(userName: trimmedName, colorHex: theme.accent.hexString, in: context)
        } catch {
            problem = error.localizedDescription
        }
    }
}

#Preview("OnboardingView") {
    OnboardingView()
        .previewScreen()
}

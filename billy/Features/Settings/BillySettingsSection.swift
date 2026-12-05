//
//  BillySettingsSection.swift
//  billy
//

import CoreData
import SwiftUI

/// How Billy talks, and what it keeps an eye on. Personal choices: the tone lives in `UserDefaults` (see `ThemeStore`).
struct BillySettingsSection: View {
    @Environment(ThemeStore.self) private var theme
    @Environment(\.managedObjectContext) private var context
    @Environment(\.locale) private var locale

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \ExaggerationRule.categoryCode, ascending: true)],
        predicate: .inPersonalHousehold
    )
    private var rules: FetchedResults<ExaggerationRule>

    var body: some View {
        @Bindable var theme = theme

        Section {
            Picker("Tono di Billy", selection: $theme.tone) {
                ForEach(BillyTone.allCases) { tone in
                    Text(tone.title).tag(tone)
                }
            }
            // The notifications already planned were written in the old tone: plan them again.
            .onChange(of: theme.tone) {
                NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(theme.tone.summary)
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                // A real sentence in this tone, to see the difference without leaving the settings.
                Text(verbatim: example)
                    .font(.subheadline.italic())
            }
        } header: {
            Text("Billy")
        } footer: {
            Text("Il tono cambia le parole, mai i numeri.")
        }

        if !watchedRules.isEmpty {
            Section {
                ForEach(watchedRules) { rule in
                    WatchedRow(rule: rule)
                        .swipeActions {
                            Button("Smetti", systemImage: "eye.slash", role: .destructive) { stopWatching(rule) }
                        }
                        .contextMenu {
                            Button("Smetti di osservarlo", systemImage: "eye.slash", role: .destructive) { stopWatching(rule) }
                        }
                }
            } header: {
                Text("Sotto osservazione")
            } footer: {
                Text("Billy ti avvisa quando una di queste supera la soglia. Scorri per smettere.")
            }
        }
    }

    private var watchedRules: [ExaggerationRule] {
        rules.filter(\.isActive)
    }

    private var example: String {
        BillyVoice.message(
            for: .exaggeration(
                subject: String(localized: CategoryCode.cibo.title),
                spent: Money(cents: 18_600, currencyCode: Money.defaultCurrencyCode).formattedCompact(locale: locale),
                usual: Money(cents: 9_000, currencyCode: Money.defaultCurrencyCode).formattedCompact(locale: locale)
            ),
            tone: theme.tone
        )
    }

    private func stopWatching(_ rule: ExaggerationRule) {
        rule.isActive = false
        try? context.saveOrRollback()
    }
}

/// "Cibo · € 60 a settimana".
private struct WatchedRow: View {
    @ObservedObject var rule: ExaggerationRule
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(symbolName: rule.category.symbolName, tint: rule.category.tintRGB, label: rule.category.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.category.title)
                Text(verbatim: summary)
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    private var summary: String {
        let amount = Money(cents: rule.thresholdCents, currencyCode: Money.defaultCurrencyCode).formattedCompact(locale: locale)
        switch rule.period {
        case .week: return String(localized: "Soglia \(amount) a settimana")
        case .month: return String(localized: "Soglia \(amount) al mese")
        }
    }
}

#if DEBUG

#Preview("BillySettingsSection") {
    Form { BillySettingsSection() }
        .previewScreen()
}

#endif

//
//  HomeContent.swift
//  billy
//

import SwiftUI

/// The Home layout: header, living sentence, then the blocks.
/// One column on iPhone; on iPad and Mac the blocks flow into an adaptive grid with a ~700 pt maximum width.
///
/// The texts here are the "friendly" tone written by hand. TODO(step 8): they come from `BillyVoice`.
struct HomeContent: View {
    let snapshot: HomeSnapshot
    /// Called when the user taps the next payment: the Home opens the recurring payments.
    var onShowRecurrences: () -> Void = {}
    /// Called when the user taps a planned movement in "In arrivo": the Home opens the Futuri.
    var onShowPlanned: () -> Void = {}
    /// Called when the user taps "Questo mese": the app opens the Charts tab.
    var onShowCharts: () -> Void = {}
    /// Called when the user taps their dot: the settings open.
    var onShowSettings: () -> Void = {}

    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HomeHeader(people: snapshot.people, onShowSettings: onShowSettings)

                VStack(alignment: .leading, spacing: 8) {
                    Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                    LivingSentence(sentence)
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 320), spacing: Metrics.blockSpacing, alignment: .top)],
                    alignment: .center,
                    spacing: Metrics.blockSpacing
                ) {
                    if let nudge = snapshot.nudge {
                        NudgeCard(
                            message: "\(nudge.subject): \(nudge.amount.formattedCompact(locale: locale)) questa settimana, il doppio del solito. Non starai esagerando?",
                            primaryTitle: "Tienilo d'occhio",
                            secondaryTitle: "Sto bene così",
                            primaryAction: {}, // TODO(step 8): create the exaggeration rule
                            secondaryAction: {} // TODO(step 8): snooze until the next period
                        )
                    }

                    HomeStats(
                        total: snapshot.total,
                        accountCount: snapshot.accountCount,
                        nextDue: snapshot.nextDue,
                        onShowRecurrences: onShowRecurrences,
                        onShowPlanned: onShowPlanned
                    )

                    // Income and spending so far this month: the overall picture, and the way into the charts.
                    Button(action: onShowCharts) {
                        StatBlock(
                            label: "Questo mese",
                            value: snapshot.monthNet,
                            caption: "\(snapshot.monthIncome.formattedCompact(locale: locale)) entrate, \(snapshot.monthExpenses.formattedCompact(locale: locale)) spese",
                            showsDisclosure: true
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Apre i dati")

                    if let goal = snapshot.goal {
                        GoalProgressBlock(
                            title: goal.name,
                            saved: goal.saved,
                            target: goal.target,
                            message: "Ci sei quasi, \(snapshot.userName): \(goal.percent)%"
                        )
                    }
                }
            }
            .padding(Metrics.screenPadding)
            .frame(maxWidth: Metrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    /// One localizable string with the figures between `**`, so translators can reorder the words.
    /// Four cases: the pay cycle (adds up or not), waiting for the pay to be written down, or no main income (the
    /// accounts up to the end of the month).
    private var sentence: String {
        let name = snapshot.userName
        let short = snapshot.leftInPeriod.cents < 0
        let missing = Money(cents: -snapshot.leftInPeriod.cents, currencyCode: snapshot.leftInPeriod.currencyCode)
            .formattedCompact(locale: locale)
        let spend = snapshot.spendToday.formattedCompact(locale: locale)
        let left = snapshot.leftInPeriod.formattedCompact(locale: locale)

        switch snapshot.period {
        case .waitingForPay:
            if name.isEmpty {
                return String(localized: "La paga di questo mese non è ancora registrata. Appena arriva, ti dico quanto ti avanza.", comment: "Home sentence while the pay is due and not written down yet.")
            }
            return String(localized: "Ciao \(name), la paga di questo mese non è ancora registrata. Appena arriva, ti dico quanto ti avanza.", comment: "Home sentence while the pay is due and not written down yet. The first value is the user's name.")

        case .untilPayDay(let payDay):
            let day = payDay.formatted(Date.FormatStyle().day().month(.wide).locale(locale))
            if short {
                if name.isEmpty {
                    return String(localized: "Occhio: con quello che è già previsto, per arrivare al \(day) mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the pay does not last until the next pay day. First the next pay day (a date), then the bold figure: how much is missing.")
                }
                return String(localized: "Occhio, \(name): con quello che è già previsto, per arrivare al \(day) mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the pay does not last until the next pay day. The user's name, then the next pay day (a date), then the bold figure: how much is missing.")
            }
            if name.isEmpty {
                return String(localized: "Tutto a posto. Oggi puoi spendere fino a **\(spend)** e dello stipendio ti restano **\(left)** fino al \(day).", comment: "Home sentence. The bold figures are today's budget and what is left of the pay; then the next pay day (a date).")
            }
            return String(localized: "Tutto a posto, \(name). Oggi puoi spendere fino a **\(spend)** e dello stipendio ti restano **\(left)** fino al \(day).", comment: "Home sentence. The user's name, then today's budget and what is left of the pay (bold), then the next pay day (a date).")

        case .untilEndOfMonth:
            if short {
                if name.isEmpty {
                    return String(localized: "Occhio: con quello che è già previsto, a fine mese mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the month does not add up. The bold figure is how much is missing at the end of the month.")
                }
                return String(localized: "Occhio, \(name): con quello che è già previsto, a fine mese mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the month does not add up. First is the user's name, then the bold figure: how much is missing at the end of the month.")
            }
            if name.isEmpty {
                return String(localized: "Tutto a posto. Oggi puoi spendere fino a **\(spend)** e a fine mese ti restano **\(left)**.", comment: "Home sentence. The two bold figures are today's budget and what is left at the end of the month.")
            }
            return String(localized: "Tutto a posto, \(name). Oggi puoi spendere fino a **\(spend)** e a fine mese ti restano **\(left)**.", comment: "Home sentence. First is the user's name, then today's budget and what is left at the end of the month (the two figures between ** are highlighted).")
        }
    }
}

/// Wordmark on the left, the people of the household on the right. The people are one button: it opens the settings.
private struct HomeHeader: View {
    let people: [HomeSnapshot.PersonBadge]
    let onShowSettings: () -> Void

    var body: some View {
        HStack {
            Wordmark()

            Spacer()

            Button(action: onShowSettings) {
                // Overlapping avatars, each with a ring in the background color to separate them.
                HStack(spacing: -10) {
                    ForEach(people) { person in
                        AuthorBadge(initial: person.initial, colorHex: person.colorHex, photoData: person.photoData)
                            .overlay(Circle().strokeBorder(Palette.bg, lineWidth: 3))
                    }
                }
                // At least a finger wide, even with a single small avatar.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Impostazioni"))
            .accessibilityValue(Text(verbatim: people.map(\.name).formatted()))
        }
    }
}

/// "Totale" and "In arrivo" side by side; stacked at accessibility text sizes.
private struct HomeStats: View {
    let total: Money
    let accountCount: Int
    let nextDue: HomeSnapshot.NextDue?
    let onShowRecurrences: () -> Void
    let onShowPlanned: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Metrics.blockSpacing))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Metrics.blockSpacing))

        layout {
            StatBlock(label: "Totale", value: total, caption: "su \(accountCount) conti")
            if let nextDue {
                // The way into the recurring payments. A late one changes the label: it is waiting for an answer.
                Button(action: nextDue.source == .planned ? onShowPlanned : onShowRecurrences) {
                    StatBlock(
                        label: label(for: nextDue),
                        value: nextDue.amount,
                        caption: caption(for: nextDue),
                        fill: .soft,
                        showsDisclosure: true
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint(nextDue.source == .planned ? "Apre i movimenti futuri" : "Apre le ricorrenze")
            }
        }
    }

    /// "In arrivo", or "Da registrare" once it is due or late.
    private func label(for nextDue: HomeSnapshot.NextDue) -> LocalizedStringKey {
        nextDue.daysUntil > 0 ? "In arrivo" : "Da registrare"
    }

    private func caption(for nextDue: HomeSnapshot.NextDue) -> LocalizedStringKey {
        switch nextDue.daysUntil {
        case ..<(-1): "\(nextDue.name), in ritardo di \(-nextDue.daysUntil) giorni"
        case -1: "\(nextDue.name), in ritardo di 1 giorno"
        case 0: "\(nextDue.name), oggi"
        case 1: "\(nextDue.name), domani"
        default: "\(nextDue.name), tra \(nextDue.daysUntil) giorni"
        }
    }
}

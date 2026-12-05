//
//  HomeContent.swift
//  billy
//

import SwiftUI

/// The Home layout: header, living sentence, then the blocks.
/// One column on iPhone; on iPad and Mac the blocks flow into an adaptive grid with a ~700 pt maximum width.
///
/// The words come from `BillyVoice`, in the tone the user chose (Settings).
struct HomeContent: View {
    let snapshot: HomeSnapshot
    /// Called when the user taps the next payment: the Home opens the recurring payments.
    var onShowRecurrences: () -> Void = {}
    /// Called when the user taps a planned movement in "In arrivo": the Home opens the Futuri.
    var onShowPlanned: () -> Void = {}
    /// Called when the user taps "Questo mese": the app opens the Charts tab.
    var onShowCharts: () -> Void = {}
    /// Called when the user answers what Billy noticed about the spending.
    var onNudgeAnswer: (Exaggeration, ExaggerationAnswer) -> Void = { _, _ in }
    /// Called when the user taps their dot: the settings open.
    var onShowSettings: () -> Void = {}

    @Environment(\.locale) private var locale
    @Environment(ThemeStore.self) private var theme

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
                        nudgeCard(for: nudge)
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
                            message: LocalizedStringKey(BillyVoice.message(
                                for: .goalProgress(goal: goal.name, percent: goal.percent, userName: snapshot.userName),
                                tone: theme.tone
                            ))
                        )
                    }
                }
            }
            .padding(Metrics.screenPadding)
            .frame(maxWidth: Metrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    /// Billy's nudge about the spending: the question, in the chosen tone, and the answers that fit it.
    @ViewBuilder
    private func nudgeCard(for nudge: Exaggeration) -> some View {
        let subject = nudge.subcategory ?? String(localized: nudge.category.title)
        let spent = Money(cents: nudge.spentCents, currencyCode: nudge.currencyCode).formattedCompact(locale: locale)

        switch nudge.kind {
        case .suggestion:
            let usual = Money(cents: nudge.usualCents ?? 0, currencyCode: nudge.currencyCode).formattedCompact(locale: locale)
            NudgeCard(
                message: BillyVoice.message(for: .exaggeration(subject: subject, spent: spent, usual: usual), tone: theme.tone),
                primaryTitle: "Tienilo d'occhio",
                secondaryTitle: "Sto bene così",
                tertiaryTitle: "È una settimana speciale",
                primaryAction: { onNudgeAnswer(nudge, .watch) },
                secondaryAction: { onNudgeAnswer(nudge, .fine) },
                tertiaryAction: { onNudgeAnswer(nudge, .special) }
            )
        case .overThreshold:
            let threshold = Money(cents: nudge.thresholdCents ?? 0, currencyCode: nudge.currencyCode).formattedCompact(locale: locale)
            NudgeCard(
                message: BillyVoice.message(
                    for: .overThreshold(subject: subject, spent: spent, threshold: threshold, period: nudge.period),
                    tone: theme.tone
                ),
                primaryTitle: "Ho capito",
                secondaryTitle: "Smetti di osservarlo",
                primaryAction: { onNudgeAnswer(nudge, .acknowledge) },
                secondaryAction: { onNudgeAnswer(nudge, .stopWatching) }
            )
        }
    }

    /// One localizable string with the figures between `**`, so translators can reorder the words. The words are
    /// `BillyVoice`'s (tone included); here only the figures are prepared.
    private var sentence: String {
        let name = snapshot.userName
        let missing = Money(cents: -snapshot.leftInPeriod.cents, currencyCode: snapshot.leftInPeriod.currencyCode)
            .formattedCompact(locale: locale)
        let spend = snapshot.spendToday.formattedCompact(locale: locale)
        let left = snapshot.leftInPeriod.formattedCompact(locale: locale)
        let short = snapshot.leftInPeriod.cents < 0

        let line: HomeLine = switch snapshot.period {
        case .waitingForPay:
            .waitingForPay(name: name)
        case .untilPayDay(let payDay):
            short
                ? .shortUntilPayDay(name: name, missing: missing, day: payDay.formatted(Date.FormatStyle().day().month(.wide).locale(locale)))
                : .untilPayDay(name: name, spend: spend, left: left, day: payDay.formatted(Date.FormatStyle().day().month(.wide).locale(locale)))
        case .untilEndOfMonth:
            short
                ? .shortUntilEndOfMonth(name: name, missing: missing)
                : .untilEndOfMonth(name: name, spend: spend, left: left)
        }
        return BillyVoice.message(for: .home(line), tone: theme.tone)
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

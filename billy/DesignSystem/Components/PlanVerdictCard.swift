//
//  PlanVerdictCard.swift
//  billy
//

import SwiftUI

/// The answer for a planned purchase. Paid at once it is the usual balance verdict (`AffordVerdictCard`); paid in
/// installments it speaks in months: how much is left each month before and after the installment, and when it ends.
struct PlanVerdictCard: View {
    let answer: PlanAnswer
    var currencyCode = Money.defaultCurrencyCode

    var body: some View {
        switch answer {
        case .once(let once):
            AffordVerdictCard(answer: once, currencyCode: currencyCode)
        case .installments(let installments):
            InstallmentsVerdictCard(answer: installments, currencyCode: currencyCode)
        }
    }
}

private struct InstallmentsVerdictCard: View {
    let answer: InstallmentsAnswer
    let currencyCode: String

    @Environment(\.locale) private var locale

    var body: some View {
        BlockCard {
            VStack(alignment: .leading, spacing: 14) {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: symbolName)
                        .foregroundStyle(tint)
                }
                .font(.system(.title2, design: .rounded, weight: .heavy))

                Text(sentence)
                    .font(.body)

                if answer.wasAlreadyShort {
                    Text("Anche senza la rata il tuo mese chiude in perdita: in media mancano \(money(-answer.marginBeforeCents)).")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                }

                VStack(alignment: .leading, spacing: 10) {
                    row("Ti avanza al mese", before: answer.marginBeforeCents, after: answer.marginAfterCents)
                    LabeledContent("Totale da pagare") {
                        AmountText(Money(cents: answer.totalCents, currencyCode: currencyCode))
                            .fontWeight(.semibold)
                    }
                    LabeledContent("Ultima rata") {
                        Text(answer.lastDate, format: .dateTime.day().month(.wide).year())
                            .fontWeight(.semibold)
                    }
                }
                .font(.subheadline)

                if answer.cushionCents > 0 {
                    Text("Il tuo cuscinetto è \(money(answer.cushionCents)).")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func money(_ cents: Int64) -> String {
        Money(cents: cents, currencyCode: currencyCode).formattedCompact(locale: locale)
    }

    /// "Ti avanza al mese: € 720 → € 520", with the words for VoiceOver.
    private func row(_ label: LocalizedStringKey, before: Int64, after: Int64) -> some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                AmountText(Money(cents: before, currencyCode: currencyCode))
                    .foregroundStyle(Palette.muted)
                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
                AmountText(Money(cents: after, currencyCode: currencyCode))
                    .fontWeight(.semibold)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Prima \(money(before)), dopo \(money(after))"))
        }
    }

    // MARK: Verdict

    private var title: LocalizedStringKey {
        switch answer.verdict {
        case .go: "Via libera"
        case .tight: "Si può, ma stretta"
        case .no: "Meglio aspettare"
        }
    }

    private var symbolName: String {
        switch answer.verdict {
        case .go: "checkmark.circle.fill"
        case .tight: "exclamationmark.triangle.fill"
        case .no: "xmark.octagon.fill"
        }
    }

    private var tint: Color {
        switch answer.verdict {
        case .go: Palette.positive
        case .tight: Palette.caution
        case .no: Palette.negative
        }
    }

    /// One localizable string with the figure between `**` (bold), so translators can reorder the words.
    private var sentence: AttributedString {
        let markup = sentenceMarkup
        return (try? AttributedString(markdown: markup)) ?? AttributedString(markup.replacingOccurrences(of: "**", with: ""))
    }

    private var sentenceMarkup: String {
        let worst = answer.worstMonthAfterCents
        switch answer.verdict {
        case .go:
            return String(localized: "Via libera! Anche nel mese peggiore ti avanzano **\(money(worst))** dopo la rata.", comment: "Installments verdict, green. The bold figure is what is left in the worst month.")
        case .tight where worst >= 0:
            return String(localized: "Si può, ma ti avanza pochissimo: nel mese peggiore **\(money(worst))**.", comment: "Installments verdict, yellow, with very little left. The bold figure is what is left in the worst month.")
        case .tight:
            return String(localized: "Si può, ma consumi i risparmi: nel mese peggiore ti mancano **\(money(-worst))**, e il saldo regge fino all'ultima rata.", comment: "Installments verdict, yellow, savings are used. The bold figure is how much is missing in the worst month.")
        case .no:
            let day = answer.lowest.date.formatted(Date.FormatStyle().day().month(.wide).locale(locale))
            return String(localized: "Meglio aspettare: il \(day) il saldo scenderebbe a **\(money(answer.lowest.balanceCents))**.", comment: "Installments verdict, red. First a date, then the bold figure: the lowest balance.")
        }
    }
}

#if DEBUG

#Preview("PlanVerdictCard") {
    func installments(_ verdict: AffordVerdict, worst: Int64, lowest: Int64) -> PlanAnswer {
        .installments(InstallmentsAnswer(
            verdict: verdict, count: 12, installmentCents: 8_500, downPaymentCents: 0, totalCents: 102_000,
            firstDate: .now, lastDate: Calendar.current.date(byAdding: .month, value: 11, to: .now) ?? .now,
            marginBeforeCents: 72_000, marginAfterCents: 63_500, worstMonthAfterCents: worst,
            lowest: ForecastDay(date: .now, balanceCents: lowest), cushionCents: 20_000
        ))
    }
    return ScrollView {
        VStack(spacing: Metrics.blockSpacing) {
            PlanVerdictCard(answer: installments(.go, worst: 55_000, lowest: 90_000))
            PlanVerdictCard(answer: installments(.tight, worst: -8_000, lowest: 30_000))
            PlanVerdictCard(answer: installments(.no, worst: -30_000, lowest: -18_000))
        }
    }
    .previewCanvas()
}

#endif

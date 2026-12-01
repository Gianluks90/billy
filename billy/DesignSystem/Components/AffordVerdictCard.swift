//
//  AffordVerdictCard.swift
//  billy
//

import SwiftUI

/// The answer to "Posso permettermelo?": the verdict in words and symbol (never only a color), one sentence with
/// the figure that matters, and the lowest point of the balance at 3, 6 and 12 months.
struct AffordVerdictCard: View {
    let answer: AffordAnswer
    var currencyCode = Money.defaultCurrencyCode

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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

                VStack(alignment: .leading, spacing: 8) {
                    Text("Il punto più basso del saldo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.muted)
                    horizonsRow
                }

                if answer.cushionCents > 0 {
                    Text("Il tuo cuscinetto è \(Money(cents: answer.cushionCents, currencyCode: currencyCode).formattedCompact(locale: locale)).")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                }
            }
        }
        .accessibilityElement(children: .contain)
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
        func money(_ cents: Int64) -> String { Money(cents: cents, currencyCode: currencyCode).formattedCompact(locale: locale) }
        func day(_ date: Date) -> String { date.formatted(Date.FormatStyle().day().month(.wide).locale(locale)) }

        switch answer.verdict {
        case .go:
            return String(localized: "Via libera! Nei prossimi 12 mesi il saldo non scende sotto **\(money(answer.lowest.balanceCents))**.", comment: "Affordability verdict, green. The bold figure is the lowest balance of the next year.")
        case .tight:
            return String(localized: "Si può, ma è stretta: il \(day(answer.lowest.date)) il saldo scende a **\(money(answer.lowest.balanceCents))**.", comment: "Affordability verdict, yellow. First a date, then the bold figure: the lowest balance.")
        case .no where answer.wasAlreadyShort:
            let without = answer.lowestWithoutPurchase
            return String(localized: "I prossimi mesi sono già stretti: il \(day(without.date)) il saldo scende a **\(money(without.balanceCents))** anche senza questo acquisto.", comment: "Affordability verdict, red, when the balance was already too low without the purchase. A date, then the bold figure.")
        case .no:
            return String(localized: "Meglio aspettare: il \(day(answer.lowest.date)) il saldo scenderebbe a **\(money(answer.lowest.balanceCents))**.", comment: "Affordability verdict, red. First a date, then the bold figure: the lowest balance.")
        }
    }

    // MARK: Horizons

    /// 3, 6 and 12 months side by side; stacked at accessibility text sizes.
    private var horizonsRow: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

        return layout {
            ForEach(answer.horizons, id: \.months) { horizon in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(horizon.months) mesi")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                    AmountText(Money(cents: horizon.lowest.balanceCents, currencyCode: currencyCode))
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

#if DEBUG

#Preview("AffordVerdictCard") {
    func answer(_ verdict: AffordVerdict, lowest: Int64) -> AffordAnswer {
        let day = ForecastDay(date: .now, balanceCents: lowest)
        return AffordAnswer(
            verdict: verdict, priceCents: 50_000, cushionCents: 20_000,
            horizons: [3, 6, 12].map { AffordHorizon(months: $0, lowest: day) },
            lowest: day, lowestWithoutPurchase: ForecastDay(date: .now, balanceCents: lowest + 50_000)
        )
    }
    return VStack(spacing: Metrics.blockSpacing) {
        AffordVerdictCard(answer: answer(.go, lowest: 420_000))
        AffordVerdictCard(answer: answer(.tight, lowest: 25_000))
        AffordVerdictCard(answer: answer(.no, lowest: -18_000))
    }
    .previewCanvas()
}

#endif

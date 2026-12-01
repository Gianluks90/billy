//
//  LivingSentence.swift
//  billy
//

import SwiftUI

/// The Home's living sentence: big text where the key figures are highlighted as accent chips.
///
/// Pass ONE string with the figures between `**`: the whole sentence stays a single localizable
/// string, so translators can reorder the words.
/// `"Oggi puoi spendere fino a **€ 42** e a fine mese ti restano **€ 516**."`
struct LivingSentence: View {
    let markup: String

    /// Width of the space between words; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var wordSpacing: CGFloat = 10

    init(_ markup: String) {
        self.markup = markup
    }

    var body: some View {
        FlowLayout(spacing: wordSpacing, lineSpacing: 4) {
            ForEach(Token.parse(markup)) { token in
                TokenView(token: token)
                    .flowLeadingSpace(token.hasLeadingSpace)
            }
        }
        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
        .frame(maxWidth: .infinity, alignment: .leading)
        // The words are laid out one by one: VoiceOver should read the sentence as a whole.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: markup.replacingOccurrences(of: "**", with: "")))
    }
}

extension LivingSentence {
    /// A piece of the sentence that can't be split across lines: a word, or a highlighted figure
    /// together with the punctuation stuck to it.
    struct Token: Identifiable, Equatable {
        struct Run: Equatable {
            let text: String
            let isHighlighted: Bool
        }

        let id: Int
        let runs: [Run]
        let hasLeadingSpace: Bool

        /// Splits `**`-marked text into tokens.
        static func parse(_ markup: String) -> [Token] {
            var tokens: [Token] = []
            var runs: [Run] = []
            var spacePending = false
            var currentHasLeadingSpace = false

            func append(_ run: Run) {
                if runs.isEmpty {
                    currentHasLeadingSpace = spacePending
                    spacePending = false
                }
                runs.append(run)
            }
            func flush() {
                guard !runs.isEmpty else { return }
                tokens.append(Token(id: tokens.count, runs: runs, hasLeadingSpace: currentHasLeadingSpace))
                runs = []
            }

            for (index, part) in markup.components(separatedBy: "**").enumerated() {
                if index % 2 == 1 {
                    append(Run(text: part, isHighlighted: true))
                    continue
                }
                var word = ""
                for character in part {
                    if character.isWhitespace {
                        if !word.isEmpty { append(Run(text: word, isHighlighted: false)); word = "" }
                        flush()
                        spacePending = true
                    } else {
                        word.append(character)
                    }
                }
                if !word.isEmpty { append(Run(text: word, isHighlighted: false)) }
            }
            flush()
            return tokens
        }
    }
}

private struct TokenView: View {
    let token: LivingSentence.Token

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(token.runs.enumerated()), id: \.offset) { _, run in
                if run.isHighlighted {
                    Chip(text: run.text)
                } else {
                    Text(verbatim: run.text)
                }
            }
        }
    }
}

/// A highlighted figure: accent background, readable text on top.
private struct Chip: View {
    let text: String

    @Environment(ThemeStore.self) private var theme

    var body: some View {
        Text(verbatim: text)
            .foregroundStyle(theme.onAccentColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background(theme.accentColor, in: .rect(cornerRadius: Metrics.chipRadius, style: .continuous))
    }
}

#if DEBUG

#Preview("LivingSentence") {
    LivingSentence("Tutto a posto, Gian. Oggi puoi spendere fino a **€ 42** e a fine mese ti restano **€ 516**.")
        .previewCanvas()
}

#endif

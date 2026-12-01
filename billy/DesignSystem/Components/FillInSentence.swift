//
//  FillInSentence.swift
//  billy
//

import SwiftUI

/// A sentence with blanks to complete, like Billy's welcome: "Lo chiamo {name} e adesso ci sono {balance}."
///
/// Pass ONE string with the blanks between braces: the whole sentence stays a single localizable string, so
/// translators can reorder the words (same idea as `LivingSentence` and its `**`). For each blank the closure
/// gets its key and returns the field to show there (`BlankTextField`, `BlankMenu`...).
/// Punctuation stuck to a blank (`{balance}.`) stays glued to it.
struct FillInSentence<Field: View>: View {
    let template: String
    let field: (String) -> Field

    /// Width of the space between words; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .title2) private var wordSpacing: CGFloat = 7

    init(_ template: String, @ViewBuilder field: @escaping (String) -> Field) {
        self.template = template
        self.field = field
    }

    var body: some View {
        FlowLayout(spacing: wordSpacing, lineSpacing: 12) {
            ForEach(SentenceToken.parse(template)) { token in
                switch token.piece {
                case .word(let word):
                    Text(verbatim: word)
                case .blank(let key, let prefix, let suffix):
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        if !prefix.isEmpty { Text(verbatim: prefix) }
                        field(key)
                        if !suffix.isEmpty { Text(verbatim: suffix) }
                    }
                }
            }
        }
        .font(.system(.title2, design: .rounded, weight: .semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A piece of a sentence that can't be split across lines: a word, or a blank with the punctuation around it.
nonisolated struct SentenceToken: Identifiable, Equatable, Sendable {
    enum Piece: Equatable, Sendable {
        case word(String)
        case blank(key: String, prefix: String, suffix: String)
    }

    let id: Int
    let piece: Piece

    /// Splits a template into words and blanks.
    static func parse(_ template: String) -> [SentenceToken] {
        template.split(whereSeparator: \.isWhitespace).enumerated().map { index, chunk in
            let text = String(chunk)
            guard let open = text.firstIndex(of: "{"), let close = text[open...].firstIndex(of: "}") else {
                return SentenceToken(id: index, piece: .word(text))
            }
            return SentenceToken(id: index, piece: .blank(
                key: String(text[text.index(after: open)..<close]),
                prefix: String(text[..<open]),
                suffix: String(text[text.index(after: close)...])
            ))
        }
    }
}

// MARK: Blanks

/// The look of a blank: a soft rounded chip, so it reads as "something to fill in".
private struct BlankChip: ViewModifier {
    @Environment(ThemeStore.self) private var theme
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(theme.softColor(for: colorScheme), in: .rect(cornerRadius: Metrics.chipRadius, style: .continuous))
    }
}

/// A text blank that is as wide as what it holds: the placeholder while empty, the text while typing.
/// (Inside a sentence a field can't just take all the width.) An invisible copy of the text decides the size
/// and the field sits on top of it, so the width is the real width of the characters, not a guess.
struct BlankTextField: View {
    let placeholder: String
    @Binding var text: String
    /// Shown before the text, for example a currency symbol.
    var leading: String?

    /// The most it grows to before it scrolls inside, so it never gets wider than a line.
    private let maxWidth: CGFloat = 300

    init(_ placeholder: String, text: Binding<String>, leading: String? = nil) {
        self.placeholder = placeholder
        _text = text
        self.leading = leading
    }

    var body: some View {
        HStack(spacing: 4) {
            if let leading { Text(verbatim: leading).foregroundStyle(Palette.muted) }
            // The trailing space leaves room for the cursor.
            Text(verbatim: (text.isEmpty ? placeholder : text) + " ")
                .lineLimit(1)
                .frame(maxWidth: maxWidth, alignment: .leading)
                .hidden()
                .overlay { TextField(placeholder, text: $text) }
        }
        .blankChip()
    }
}

/// A blank to choose from a short list (a menu). Shows the current choice with a small chevron.
struct BlankMenu<Value: Hashable>: View {
    /// What VoiceOver calls the blank ("Giorno", "Tipo di conto").
    let name: LocalizedStringKey
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String

    var body: some View {
        Menu {
            Picker(name, selection: $selection) {
                ForEach(options, id: \.self) { option in
                    Text(verbatim: title(option)).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                // The ink color, not the accent: the accent on its own soft background is too faint.
                Text(verbatim: title(selection))
                    .foregroundStyle(Palette.ink)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
            .blankChip()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(name)
        .accessibilityValue(Text(verbatim: title(selection)))
    }
}

extension View {
    /// Dresses a field as a blank of a `FillInSentence`.
    func blankChip() -> some View {
        modifier(BlankChip())
    }
}

#if DEBUG

#Preview("FillInSentence") {
    FillInSentencePreview()
        .previewScreen()
}

private struct FillInSentencePreview: View {
    @State private var name = ""
    @State private var balance = "1.250"
    @State private var day = 27

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            FillInSentence("Come ti chiamo? {name}") { _ in
                BlankTextField("Il tuo nome", text: $name)
            }
            FillInSentence("Ricevo lo stipendio di circa {balance}, ogni mese il giorno {day}.") { key in
                switch key {
                case "balance": BlankTextField("0,00", text: $balance, leading: "€")
                case "day": BlankMenu(name: "Giorno", selection: $day, options: Array(1...31)) { String($0) }
                default: EmptyView()
                }
            }
        }
        .padding()
    }
}

#endif

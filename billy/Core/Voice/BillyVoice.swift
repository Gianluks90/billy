//
//  BillyVoice.swift
//  billy
//

import Foundation

/// How Billy talks. The tone changes the words, never the numbers or the logic.
nonisolated enum BillyTone: String, CaseIterable, Identifiable, Sendable {
    case amichevole
    case neutro
    case tosto

    var id: String { rawValue }

    /// Where the choice is saved (`UserDefaults`): the notifications, which are written outside the interface,
    /// read it from here too.
    static let storageKey = "theme.tone"

    /// The saved choice, or the friendly tone.
    static func stored(in defaults: UserDefaults = .standard) -> BillyTone {
        defaults.string(forKey: storageKey).flatMap(BillyTone.init(rawValue:)) ?? .amichevole
    }

    var title: LocalizedStringResource {
        switch self {
        case .amichevole: "Amichevole"
        case .neutro: "Neutro"
        case .tosto: "Tosto"
        }
    }

    /// One line to understand the difference, for the picker.
    var summary: LocalizedStringResource {
        switch self {
        case .amichevole: "Caloroso e leggero. Il predefinito."
        case .neutro: "Solo i fatti, senza giri di parole."
        case .tosto: "Diretto, con un po' di grinta. Mai cattivo."
        }
    }
}

/// The sentence of the Home, in its five situations. Figures arrive already formatted (they depend on the language).
nonisolated enum HomeLine: Equatable, Sendable {
    /// The pay is due and not written down yet.
    case waitingForPay(name: String)
    /// Pay cycle that adds up: what can be spent today, what is left of the pay, until which day.
    case untilPayDay(name: String, spend: String, left: String, day: String)
    /// Pay cycle that does not add up: how much is missing to reach the next pay day.
    case shortUntilPayDay(name: String, missing: String, day: String)
    /// No main income: the accounts up to the end of the month.
    case untilEndOfMonth(name: String, spend: String, left: String)
    case shortUntilEndOfMonth(name: String, missing: String)
}

/// What Billy has to say.
nonisolated enum BillyEvent: Equatable, Sendable {
    /// A category went far above what is usual (no rule yet).
    case exaggeration(subject: String, spent: String, usual: String)
    /// The user's own threshold was passed.
    case overThreshold(subject: String, spent: String, threshold: String, period: ExaggerationPeriod)
    /// A goal that is on its way.
    case goalProgress(goal: String, percent: Int, userName: String)
    case home(HomeLine)
    /// A reminder some days before an expense falls due (0 = today).
    case expenseReminder(name: String, amount: String, daysBefore: Int)
    /// The title and the body of the notification of a pay day (or of the day after, if still not written down).
    case payDayTitle(followUp: Bool)
    case payDay(name: String, usualAmount: String, followUp: Bool)
    /// The answer typed in the notification could not be read as an amount.
    case amountNotUnderstood
}

/// Builds the words of every event for the chosen tone.
///
/// Rules: never blame, never lecture about essential spending, short sentences, no emoji. The friendly tone is the
/// reference; the other two say the same thing with other words.
/// The figures between `**` are the highlighted ones (see `LivingSentence`).
nonisolated enum BillyVoice {
    static func message(for event: BillyEvent, tone: BillyTone) -> String {
        switch event {
        case .exaggeration(let subject, let spent, let usual):
            exaggeration(subject: subject, spent: spent, usual: usual, tone: tone)
        case .overThreshold(let subject, let spent, let threshold, let period):
            overThreshold(subject: subject, spent: spent, threshold: threshold, period: period, tone: tone)
        case .goalProgress(let goal, let percent, let userName):
            goalProgress(goal: goal, percent: percent, userName: userName, tone: tone)
        case .home(let line):
            home(line, tone: tone)
        case .expenseReminder(let name, let amount, let daysBefore):
            expenseReminder(name: name, amount: amount, daysBefore: daysBefore, tone: tone)
        case .payDayTitle(let followUp):
            payDayTitle(followUp: followUp, tone: tone)
        case .payDay(let name, let usual, let followUp):
            payDay(name: name, usual: usual, followUp: followUp, tone: tone)
        case .amountNotUnderstood:
            amountNotUnderstood(tone: tone)
        }
    }

    // MARK: Reminders

    /// The name is whatever the user typed ("Affitto"), so the text can't put an article in front of it.
    private static func expenseReminder(name: String, amount: String, daysBefore: Int, tone: BillyTone) -> String {
        switch tone {
        case .amichevole:
            switch daysBefore {
            case 0: String(localized: "Psst, \(name) (\(amount)) scade oggi.", comment: "Reminder: first is the name of the payment, second its amount.")
            case 1: String(localized: "Psst, \(name) (\(amount)) scade domani.", comment: "Reminder: first is the name of the payment, second its amount.")
            default: String(localized: "Psst, \(name) (\(amount)) arriva tra \(daysBefore) giorni.", comment: "Reminder: first is the name of the payment, second its amount, third the number of days left.")
            }
        case .neutro:
            switch daysBefore {
            case 0: String(localized: "\(name) di \(amount) in scadenza oggi.", comment: "Reminder, neutral tone: name, amount.")
            case 1: String(localized: "\(name) di \(amount) in scadenza domani.", comment: "Reminder, neutral tone: name, amount.")
            default: String(localized: "\(name) di \(amount) in scadenza tra \(daysBefore) giorni.", comment: "Reminder, neutral tone: name, amount, days left.")
            }
        case .tosto:
            switch daysBefore {
            case 0: String(localized: "\(name) da \(amount) scade oggi. Non farlo aspettare.", comment: "Reminder, tough tone: name, amount.")
            case 1: String(localized: "\(name) da \(amount) scade domani. Fatti trovare pronto.", comment: "Reminder, tough tone: name, amount.")
            default: String(localized: "\(name) da \(amount) tra \(daysBefore) giorni. Fatti trovare pronto.", comment: "Reminder, tough tone: name, amount, days left.")
            }
        }
    }

    private static func payDayTitle(followUp: Bool, tone: BillyTone) -> String {
        switch (tone, followUp) {
        case (.amichevole, false): String(localized: "È giorno di paga")
        case (.amichevole, true): String(localized: "Ieri era giorno di paga")
        case (.neutro, false): String(localized: "Giorno di paga", comment: "Notification title, neutral tone.")
        case (.neutro, true): String(localized: "Paga di ieri non registrata", comment: "Notification title the day after, neutral tone.")
        case (.tosto, false): String(localized: "Paga: registrala", comment: "Notification title, tough tone.")
        case (.tosto, true): String(localized: "La paga di ieri aspetta ancora", comment: "Notification title the day after, tough tone.")
        }
    }

    private static func payDay(name: String, usual: String, followUp: Bool, tone: BillyTone) -> String {
        switch (tone, followUp) {
        case (.amichevole, false):
            String(localized: "Quando registriamo \(name)? Di solito sono \(usual).", comment: "Pay day: first is the name of the income, second its usual amount.")
        case (.amichevole, true):
            String(localized: "\(name) non è ancora registrato. Di solito sono \(usual): lo facciamo adesso?", comment: "Pay day follow-up: first is the name of the income, second its usual amount.")
        case (.neutro, false):
            String(localized: "\(name): importo abituale \(usual). Registralo.", comment: "Pay day, neutral tone: name of the income, usual amount.")
        case (.neutro, true):
            String(localized: "\(name) non è ancora registrato. Importo abituale \(usual).", comment: "Pay day follow-up, neutral tone: name of the income, usual amount.")
        case (.tosto, false):
            String(localized: "\(name) è arrivato? Registralo: di solito \(usual).", comment: "Pay day, tough tone: name of the income, usual amount.")
        case (.tosto, true):
            String(localized: "\(name) non è ancora registrato. Di solito \(usual): fallo adesso.", comment: "Pay day follow-up, tough tone: name of the income, usual amount.")
        }
    }

    private static func amountNotUnderstood(tone: BillyTone) -> String {
        switch tone {
        case .amichevole: String(localized: "Non ho capito l'importo. Apri Billy e registralo da lì.")
        case .neutro: String(localized: "Importo non valido. Apri Billy per registrarlo.", comment: "Notification, neutral tone.")
        case .tosto: String(localized: "Importo non valido. Riprova da Billy.", comment: "Notification, tough tone.")
        }
    }

    // MARK: Exaggerations

    private static func exaggeration(subject: String, spent: String, usual: String, tone: BillyTone) -> String {
        switch tone {
        case .amichevole:
            String(localized: "\(subject): \(spent) questa settimana, di solito sono \(usual). Non starai esagerando?", comment: "Billy notices a category far above the usual. Category, amount this week, usual amount.")
        case .neutro:
            String(localized: "\(subject): \(spent) questa settimana, la tua media è \(usual).", comment: "Same, neutral tone.")
        case .tosto:
            String(localized: "\(subject): \(spent) in una settimana, di solito \(usual). Stai sforando: ti fermi o lo tieni d'occhio?", comment: "Same, tough tone.")
        }
    }

    private static func overThreshold(
        subject: String, spent: String, threshold: String, period: ExaggerationPeriod, tone: BillyTone
    ) -> String {
        switch (tone, period) {
        case (.amichevole, .week):
            String(localized: "\(subject): \(spent) questa settimana, oltre i \(threshold) che ti eri dato. Come va?", comment: "Over the user's weekly threshold. Category, spent, threshold.")
        case (.amichevole, .month):
            String(localized: "\(subject): \(spent) questo mese, oltre i \(threshold) che ti eri dato. Come va?", comment: "Over the user's monthly threshold. Category, spent, threshold.")
        case (.neutro, .week):
            String(localized: "\(subject): \(spent) questa settimana. La soglia di \(threshold) è superata.", comment: "Over the weekly threshold, neutral tone.")
        case (.neutro, .month):
            String(localized: "\(subject): \(spent) questo mese. La soglia di \(threshold) è superata.", comment: "Over the monthly threshold, neutral tone.")
        case (.tosto, .week):
            String(localized: "\(subject): \(spent) in una settimana. La soglia era \(threshold): l'hai sforata.", comment: "Over the weekly threshold, tough tone.")
        case (.tosto, .month):
            String(localized: "\(subject): \(spent) in un mese. La soglia era \(threshold): l'hai sforata.", comment: "Over the monthly threshold, tough tone.")
        }
    }

    // MARK: Goals

    private static func goalProgress(goal: String, percent: Int, userName: String, tone: BillyTone) -> String {
        let remaining = max(0, 100 - percent)
        switch tone {
        case .amichevole:
            if percent >= 60 {
                return userName.isEmpty
                    ? String(localized: "Ci sei quasi: \(goal) al \(percent)%!", comment: "Goal close to the target. Goal name, percent.")
                    : String(localized: "Ci sei quasi, \(userName): \(goal) al \(percent)%!", comment: "Goal close to the target. User name, goal name, percent.")
            }
            return userName.isEmpty
                ? String(localized: "Bel passo: \(goal) al \(percent)%.", comment: "Goal on its way. Goal name, percent.")
                : String(localized: "Bel passo, \(userName): \(goal) al \(percent)%.", comment: "Goal on its way. User name, goal name, percent.")
        case .neutro:
            return String(localized: "\(goal): \(percent)% raggiunto.", comment: "Goal progress, neutral tone.")
        case .tosto:
            return String(localized: "\(goal): \(percent)%. Manca ancora il \(remaining)%: non mollare.", comment: "Goal progress, tough tone. Goal name, percent, percent still missing.")
        }
    }

    // MARK: The sentence of the Home

    private static func home(_ line: HomeLine, tone: BillyTone) -> String {
        switch tone {
        case .amichevole: friendlyHome(line)
        case .neutro: neutralHome(line)
        case .tosto: toughHome(line)
        }
    }

    private static func friendlyHome(_ line: HomeLine) -> String {
        switch line {
        case .waitingForPay(let name):
            if name.isEmpty {
                return String(localized: "La paga di questo mese non è ancora registrata. Appena arriva, ti dico quanto ti avanza.", comment: "Home sentence while the pay is due and not written down yet.")
            }
            return String(localized: "Ciao \(name), la paga di questo mese non è ancora registrata. Appena arriva, ti dico quanto ti avanza.", comment: "Home sentence while the pay is due and not written down yet. The first value is the user's name.")

        case .shortUntilPayDay(let name, let missing, let day):
            if name.isEmpty {
                return String(localized: "Occhio: con quello che è già previsto, per arrivare al \(day) mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the pay does not last until the next pay day. First the next pay day (a date), then the bold figure: how much is missing.")
            }
            return String(localized: "Occhio, \(name): con quello che è già previsto, per arrivare al \(day) mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the pay does not last until the next pay day. The user's name, then the next pay day (a date), then the bold figure: how much is missing.")

        case .untilPayDay(let name, let spend, let left, let day):
            if name.isEmpty {
                return String(localized: "Tutto a posto. Oggi puoi spendere fino a **\(spend)** e dello stipendio ti restano **\(left)** fino al \(day).", comment: "Home sentence. The bold figures are today's budget and what is left of the pay; then the next pay day (a date).")
            }
            return String(localized: "Tutto a posto, \(name). Oggi puoi spendere fino a **\(spend)** e dello stipendio ti restano **\(left)** fino al \(day).", comment: "Home sentence. The user's name, then today's budget and what is left of the pay (bold), then the next pay day (a date).")

        case .shortUntilEndOfMonth(let name, let missing):
            if name.isEmpty {
                return String(localized: "Occhio: con quello che è già previsto, a fine mese mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the month does not add up. The bold figure is how much is missing at the end of the month.")
            }
            return String(localized: "Occhio, \(name): con quello che è già previsto, a fine mese mancano **\(missing)**. Per oggi meglio andarci piano.", comment: "Home sentence when the month does not add up. First is the user's name, then the bold figure: how much is missing at the end of the month.")

        case .untilEndOfMonth(let name, let spend, let left):
            if name.isEmpty {
                return String(localized: "Tutto a posto. Oggi puoi spendere fino a **\(spend)** e a fine mese ti restano **\(left)**.", comment: "Home sentence. The two bold figures are today's budget and what is left at the end of the month.")
            }
            return String(localized: "Tutto a posto, \(name). Oggi puoi spendere fino a **\(spend)** e a fine mese ti restano **\(left)**.", comment: "Home sentence. First is the user's name, then today's budget and what is left at the end of the month (the two figures between ** are highlighted).")
        }
    }

    private static func neutralHome(_ line: HomeLine) -> String {
        switch line {
        case .waitingForPay:
            String(localized: "Paga di questo mese non ancora registrata. Appena la scrivi, calcolo quanto ti avanza.", comment: "Home sentence while the pay is due and not written down, neutral tone.")
        case .shortUntilPayDay(_, let missing, let day):
            String(localized: "Fino al \(day) mancano **\(missing)**. Per oggi: vai piano.", comment: "Home sentence, pay cycle does not add up, neutral tone. Next pay day, then the missing figure.")
        case .untilPayDay(_, let spend, let left, let day):
            String(localized: "Oggi disponibili **\(spend)**. Fino al \(day): **\(left)**.", comment: "Home sentence, neutral tone. Today's budget, what is left of the pay, next pay day.")
        case .shortUntilEndOfMonth(_, let missing):
            String(localized: "A fine mese mancano **\(missing)**. Per oggi: vai piano.", comment: "Home sentence, month does not add up, neutral tone.")
        case .untilEndOfMonth(_, let spend, let left):
            String(localized: "Oggi disponibili **\(spend)**. A fine mese: **\(left)**.", comment: "Home sentence, neutral tone. Today's budget, what is left at the end of the month.")
        }
    }

    private static func toughHome(_ line: HomeLine) -> String {
        switch line {
        case .waitingForPay:
            String(localized: "La paga di questo mese non è registrata. Scrivila, poi parliamo di budget.", comment: "Home sentence while the pay is due and not written down, tough tone.")
        case .shortUntilPayDay(_, let missing, let day):
            String(localized: "Per arrivare al \(day) mancano **\(missing)**. Oggi stringi.", comment: "Home sentence, pay cycle does not add up, tough tone. Next pay day, then the missing figure.")
        case .untilPayDay(_, let spend, let left, let day):
            String(localized: "Budget di oggi: **\(spend)**. Non toccare i **\(left)** fino al \(day).", comment: "Home sentence, tough tone. Today's budget, what is left of the pay, next pay day.")
        case .shortUntilEndOfMonth(_, let missing):
            String(localized: "A fine mese mancano **\(missing)**. Oggi stringi.", comment: "Home sentence, month does not add up, tough tone.")
        case .untilEndOfMonth(_, let spend, let left):
            String(localized: "Budget di oggi: **\(spend)**. Non toccare i **\(left)** di fine mese.", comment: "Home sentence, tough tone. Today's budget, what is left at the end of the month.")
        }
    }
}

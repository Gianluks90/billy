//
//  BillyVoiceTests.swift
//  billyTests
//

import Foundation
import Testing
@testable import billy

/// The tone changes the words, never the numbers.
struct BillyVoiceTests {
    private let events: [BillyEvent] = [
        .exaggeration(subject: "Cibo", spent: "€ 186", usual: "€ 90"),
        .overThreshold(subject: "Cibo", spent: "€ 186", threshold: "€ 150", period: .week),
        .overThreshold(subject: "Cibo", spent: "€ 186", threshold: "€ 150", period: .month),
        .goalProgress(goal: "Vacanza", percent: 62, userName: "Gian"),
        .goalProgress(goal: "Vacanza", percent: 12, userName: ""),
        .home(.waitingForPay(name: "Gian")),
        .home(.untilPayDay(name: "Gian", spend: "€ 42", left: "€ 516", day: "10 dicembre")),
        .home(.shortUntilPayDay(name: "Gian", missing: "€ 80", day: "10 dicembre")),
        .home(.untilEndOfMonth(name: "Gian", spend: "€ 42", left: "€ 516")),
        .home(.shortUntilEndOfMonth(name: "Gian", missing: "€ 80")),
    ]

    @Test func everyEventSpeaksInEveryTone() {
        for event in events {
            for tone in BillyTone.allCases {
                #expect(!BillyVoice.message(for: event, tone: tone).isEmpty)
            }
        }
    }

    @Test func theThreeTonesUseDifferentWords() {
        for event in events {
            let texts = Set(BillyTone.allCases.map { BillyVoice.message(for: event, tone: $0) })
            // The waiting-for-pay sentence has no figures to keep apart, but it must still change with the tone.
            #expect(texts.count == 3)
        }
    }

    @Test func theFiguresNeverChangeWithTheTone() {
        let figures: [(BillyEvent, [String])] = [
            (.exaggeration(subject: "Cibo", spent: "€ 186", usual: "€ 90"), ["€ 186", "€ 90"]),
            (.overThreshold(subject: "Cibo", spent: "€ 186", threshold: "€ 150", period: .week), ["€ 186", "€ 150"]),
            (.home(.untilPayDay(name: "Gian", spend: "€ 42", left: "€ 516", day: "10 dicembre")), ["€ 42", "€ 516", "10 dicembre"]),
            (.home(.shortUntilPayDay(name: "Gian", missing: "€ 80", day: "10 dicembre")), ["€ 80", "10 dicembre"]),
            (.home(.untilEndOfMonth(name: "Gian", spend: "€ 42", left: "€ 516")), ["€ 42", "€ 516"]),
            (.home(.shortUntilEndOfMonth(name: "Gian", missing: "€ 80")), ["€ 80"]),
        ]
        for (event, expected) in figures {
            for tone in BillyTone.allCases {
                let text = BillyVoice.message(for: event, tone: tone)
                for figure in expected {
                    #expect(text.contains(figure), "\(tone): \(text)")
                }
            }
        }
    }

    @Test func theHomeFiguresAreHighlightedInEveryTone() {
        let line = HomeLine.untilPayDay(name: "Gian", spend: "€ 42", left: "€ 516", day: "10 dicembre")
        for tone in BillyTone.allCases {
            let text = BillyVoice.message(for: .home(line), tone: tone)
            #expect(text.contains("**€ 42**"), "\(tone): \(text)")
            #expect(text.contains("**€ 516**"), "\(tone): \(text)")
        }
    }

    @Test func theFriendlyTonePreservesTheHomeSentence() {
        let line = HomeLine.untilPayDay(name: "Gian", spend: "€ 42", left: "€ 516", day: "10 dicembre")
        #expect(
            BillyVoice.message(for: .home(line), tone: .amichevole)
                == "Tutto a posto, Gian. Oggi puoi spendere fino a **€ 42** e dello stipendio ti restano **€ 516** fino al 10 dicembre."
        )
    }

    @Test func theMonthlyAndWeeklyThresholdsSayWhichPeriod() {
        let week = BillyVoice.message(for: .overThreshold(subject: "Cibo", spent: "€ 1", threshold: "€ 2", period: .week), tone: .amichevole)
        let month = BillyVoice.message(for: .overThreshold(subject: "Cibo", spent: "€ 1", threshold: "€ 2", period: .month), tone: .amichevole)
        #expect(week.contains("settimana"))
        #expect(month.contains("mese"))
    }

    @Test func theToughGoalMessageCountsWhatIsMissing() {
        #expect(BillyVoice.message(for: .goalProgress(goal: "Vacanza", percent: 62, userName: "Gian"), tone: .tosto).contains("38%"))
    }

    @Test func friendlyIsTheDefaultAndTheOnlyToneForAFreshTheme() {
        #expect(ThemeStore().tone == .amichevole)
    }

    @Test func theToneIsSavedAndLoadedBack() {
        let name = "voice-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)

        let theme = ThemeStore(defaults: defaults)
        theme.tone = .tosto

        #expect(ThemeStore(defaults: defaults).tone == .tosto)
    }

    // MARK: Notifications

    private let italian = Locale(identifier: "it_IT")

    @Test func reminderTextsFollowTheToneAndKeepTheFacts() {
        let amount = Money(cents: 78_000)
        for tone in BillyTone.allCases {
            for days in [0, 1, 3] {
                let text = ReminderCopy.body(name: "Affitto", amount: amount, daysBefore: days, locale: italian, tone: tone)
                #expect(text.contains("Affitto"), "\(tone): \(text)")
                #expect(text.contains("780"), "\(tone): \(text)")
                if days > 1 { #expect(text.contains("\(days)"), "\(tone): \(text)") }
            }
        }
        let texts = BillyTone.allCases.map { ReminderCopy.body(name: "Affitto", amount: amount, daysBefore: 3, locale: italian, tone: $0) }
        #expect(Set(texts).count == 3)
    }

    @Test func theFriendlyReminderIsUnchanged() {
        #expect(ReminderCopy.body(name: "Affitto", amount: Money(cents: 78_000), daysBefore: 3, locale: italian)
            == ReminderCopy.body(name: "Affitto", amount: Money(cents: 78_000), daysBefore: 3, locale: italian, tone: .amichevole))
    }

    @Test func payDayTextsFollowTheTone() {
        let amount = Money(cents: 150_000)
        for tone in BillyTone.allCases {
            for followUp in [false, true] {
                let body = ReminderCopy.payDayBody(name: "Stipendio", amount: amount, followUp: followUp, locale: italian, tone: tone)
                #expect(body.contains("Stipendio"), "\(tone): \(body)")
                #expect(body.contains("1.500"), "\(tone): \(body)")
                #expect(!ReminderCopy.payDayTitle(followUp: followUp, tone: tone).isEmpty)
            }
        }
        let titles = Set(BillyTone.allCases.map { ReminderCopy.payDayTitle(followUp: false, tone: $0) })
        #expect(titles.count == 3)
    }

    @Test func theAnswerThatCouldNotBeReadSpeaksInEveryTone() {
        let texts = Set(BillyTone.allCases.map { BillyVoice.message(for: .amountNotUnderstood, tone: $0) })
        #expect(texts.count == 3)
    }

    @Test func theNotificationsReadTheSavedTone() {
        let name = "voice-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)

        #expect(BillyTone.stored(in: defaults) == .amichevole)
        // Same key the settings write: changing the tone there is what the notifications see.
        let theme = ThemeStore(defaults: defaults)
        theme.tone = .neutro
        #expect(BillyTone.stored(in: defaults) == .neutro)
    }
}

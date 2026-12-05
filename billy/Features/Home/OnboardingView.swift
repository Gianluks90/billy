//
//  OnboardingView.swift
//  billy
//

import CoreData
import PhotosUI
import SwiftUI

/// Billy's welcome: a short conversation of sentences to complete. It asks the name, the first account and the
/// main income (what the forecast is built on), then hands over to the Home.
///
/// Where it is comes from the data (`OnboardingStep.current`): every answer is saved as soon as it is given,
/// so closing the app halfway resumes from the right step. Each question after the name can be skipped.
struct OnboardingView: View {
    @FetchRequest(sortDescriptors: [], predicate: .personalHouseholds)
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var accounts: FetchedResults<Account>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var rules: FetchedResults<RecurringRule>

    @AppStorage(OnboardingProgress.inProgressKey) private var inProgress = false
    @AppStorage(OnboardingProgress.incomeSkippedKey) private var incomeSkipped = false

    private var step: OnboardingStep {
        OnboardingStep.current(
            hasHousehold: !households.isEmpty,
            hasAccount: !accounts.isEmpty,
            hasIncome: rules.contains { $0.kind == .income },
            incomeSkipped: incomeSkipped
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    Wordmark()
                    Spacer()
                    ProgressDots(step: step)
                }

                // A fresh step view (and fresh fields) for each step.
                Group {
                    switch step {
                    case .name:
                        NameStep()
                    case .account:
                        if let household = households.first { AccountStep(household: household) }
                    case .income:
                        if let household = households.first {
                            IncomeStep(household: household, onSkip: { incomeSkipped = true })
                        }
                    case .done:
                        DoneStep(name: households.first?.currentPerson?.name ?? "", onFinish: finish)
                    }
                }
                .id(step)
                .transition(.opacity)
            }
            .padding(Metrics.screenPadding)
            .frame(maxWidth: Metrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.bg.ignoresSafeArea())
        .animation(.default, value: step)
        // From now on the Home keeps showing the welcome until the user taps "Cominciamo".
        .task { inProgress = true }
    }

    private func finish() {
        incomeSkipped = false
        inProgress = false
    }
}

// MARK: Steps

/// 1. The name.
private struct NameStep: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(ThemeStore.self) private var theme

    @State private var name = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    /// The photo is optional: it is chosen here, kept until the name is confirmed, and saved with the person.
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            BillySays("Ciao, sono Billy! Ti aiuto a capire quanto puoi spendere, senza ansie.")

            FillInSentence(String(localized: "Come ti chiamo? {name}")) { _ in
                BlankTextField(String(localized: "Il tuo nome"), text: $name)
                    .focused($focused)
                    .submitLabel(.next)
                    .onSubmit(next)
                    #if os(iOS)
                    .textContentType(.givenName)
                    #endif
            }

            photoRow

            ProblemText(problem)
            ContinueButton("Piacere!", isDisabled: trimmedName.isEmpty, action: next)
        }
        .task { focused = true }
        .task(id: photoItem) {
            guard let item = photoItem else { return }
            photoData = await item.profilePhotoData()
            photoItem = nil
        }
    }

    /// "If you like, a photo": the people you share an account with will see it. Never required.
    private var photoRow: some View {
        HStack(spacing: 14) {
            AuthorBadge(
                initial: trimmedName.first.map { String($0).uppercased() } ?? "", colorHex: theme.accent.hexString,
                photoData: photoData, diameter: 56
            )
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Se ti va, aggiungi una foto: la vedrà chi condividerà un conto con te.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                HStack(spacing: 8) {
                    PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                        Label(photoData == nil ? "Scegli una foto" : "Cambia foto", systemImage: "photo")
                    }
                    if photoData != nil {
                        Button("Togli") { photoData = nil }
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
    }

    private func next() {
        guard !trimmedName.isEmpty else { return }
        do {
            try HouseholdSetup.createIfNeeded(
                userName: trimmedName, colorHex: theme.accent.hexString, photoData: photoData, in: context
            )
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// 2. The first account: a name, what it is, and what is in it now.
private struct AccountStep: View {
    let household: Household

    @Environment(\.managedObjectContext) private var context
    @Environment(\.locale) private var locale

    @State private var draft: AccountDraft
    @State private var problem: String?
    @FocusState private var focusedName: Bool

    init(household: Household) {
        self.household = household
        _draft = State(initialValue: AccountDraft(currencyCode: household.baseCurrencyCode))
    }

    private var suggestedName: String { String(localized: "Conto principale") }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            BillySays("Molto piacere, \(household.currentPerson?.name ?? "")! Partiamo dal tuo primo conto.")

            FillInSentence(String(localized: "Lo chiamo {name}. È {kind} e adesso ci sono {balance}.")) { key in
                switch key {
                case "name":
                    BlankTextField(suggestedName, text: $draft.name)
                        .focused($focusedName)
                case "kind":
                    BlankMenu(name: "Che cos'è", selection: $draft.kind, options: AccountKind.allCases, title: phrase)
                case "balance":
                    BlankTextField(
                        "0,00", text: $draft.balanceText,
                        leading: Money.currencySymbol(for: draft.currencyCode, locale: locale)
                    )
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                default:
                    EmptyView()
                }
            }

            Text("Il saldo è quanto c'è sul conto adesso. Puoi lasciarlo vuoto e correggerlo più tardi.")
                .font(.subheadline)
                .foregroundStyle(Palette.muted)

            ProblemText(problem)
            ContinueButton("Avanti", action: save)
        }
        .onChange(of: draft.kind) { _, kind in
            // Savings are left out of the money Billy counts as spendable, like in the account form.
            draft.isSavings = kind == .savings
        }
        .task { focusedName = true }
    }

    /// How the type reads inside the sentence ("È un conto in banca").
    private func phrase(_ kind: AccountKind) -> String {
        switch kind {
        case .bank: String(localized: "un conto in banca")
        case .card: String(localized: "una carta")
        case .savings: String(localized: "un salvadanaio")
        case .cash: String(localized: "il portafoglio")
        }
    }

    private func save() {
        var draft = draft
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.name = suggestedName }
        do {
            // Validate first: the account is only created once the values are good.
            _ = try draft.validated(locale: locale)
            let account = Account(context: context)
            account.household = household
            try draft.apply(to: account, locale: locale)
            try context.saveOrRollback()
        } catch let error as AccountDraft.ValidationError {
            problem = String(localized: error.message)
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// 3. The main income: what, about how much, and on which day. It becomes a monthly recurring payment that
/// Billy asks about on pay day (it is never booked by itself).
private struct IncomeStep: View {
    let household: Household
    let onSkip: () -> Void

    @Environment(\.managedObjectContext) private var context
    @Environment(\.locale) private var locale

    @State private var incomeName = ""
    @State private var amountText = ""
    @State private var payDay = IncomeSetup.defaultPayDay
    @State private var alreadyArrived = false
    @State private var problem: String?
    @FocusState private var focusedName: Bool

    private var suggestedName: String { String(localized: "Stipendio") }

    /// The question about this month only makes sense once the pay day has come.
    private var asksAboutThisMonth: Bool {
        IncomeSetup.payDayHasCome(day: payDay, now: .now)
    }

    private var currencySymbol: String {
        Money.currencySymbol(for: household.baseCurrencyCode, locale: locale)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                BillySays("Perfetto. Adesso la cosa che mi aiuta di più: da dove arrivano i tuoi soldi?")
                Text("Mi serve per prevedere i tuoi prossimi mesi e per avvisarti il giorno di paga: ti chiedo il permesso per le notifiche.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
            }

            FillInSentence(String(localized: "La mia entrata si chiama {name}, arriva ogni mese il giorno {day} ed è di almeno {amount}.")) { key in
                switch key {
                case "name":
                    BlankTextField(suggestedName, text: $incomeName)
                        .focused($focusedName)
                case "amount":
                    BlankTextField("0,00", text: $amountText, leading: currencySymbol)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                case "day":
                    BlankMenu(name: "Giorno di paga", selection: $payDay, options: Array(1...31)) { String($0) }
                default:
                    EmptyView()
                }
            }

            if asksAboutThisMonth {
                FillInSentence(String(localized: "I soldi di questo mese {arrived}.")) { _ in
                    BlankMenu(name: "Soldi di questo mese", selection: $alreadyArrived, options: [false, true]) { arrived in
                        arrived ? String(localized: "sono già sul conto") : String(localized: "non sono ancora arrivati")
                    }
                }
                Text("Se sono già sul conto, li scrivo tra i movimenti di questo mese e il tuo saldo resta quello che hai scritto. Se l'importo era diverso, lo correggi lì.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
            }

            Text("Se l'importo cambia ogni mese, scrivi il più basso degli ultimi mesi: il giorno di paga mi dici tu quanto è arrivato davvero e io mi regolo.")
                .font(.subheadline)
                .foregroundStyle(Palette.muted)

            ProblemText(problem)

            VStack(spacing: 10) {
                ContinueButton("Avanti", action: save)
                Button("Salta per ora", action: onSkip)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                Text("Senza un'entrata non posso prevedere i tuoi mesi, ma puoi aggiungerla quando vuoi.")
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { focusedName = true }
    }

    private func save() {
        let accounts = household.sortedAccounts
        guard let account = accounts.first(where: { !$0.isSavings }) ?? accounts.first else { return }
        let trimmed = incomeName.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try IncomeSetup.makeRule(
                name: trimmed.isEmpty ? suggestedName : trimmed,
                amountText: amountText,
                payDay: payDay,
                alreadyArrivedThisMonth: asksAboutThisMonth && alreadyArrived,
                account: account,
                in: household,
                context: context,
                locale: locale
            )
            try context.saveOrRollback()
            // Now there is a pay day to warn about: this is the moment to ask for the notifications, with a
            // reason the user just gave us. Then the reminders are planned again.
            Task {
                if ReminderSettings.isEnabled() { await ReminderAuthorization.requestIfNeeded() }
                NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
            }
        } catch let error as MovementDraft.ValidationError {
            problem = String(localized: error.message)
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// 4. Done.
private struct DoneStep: View {
    let name: String
    let onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            BillySays("Fatto, \(name)! Da qui in poi tengo io il conto. Puoi cambiare tutto quando vuoi.")
            ContinueButton("Cominciamo", action: onFinish)
        }
    }
}

// MARK: Pieces

/// What Billy says: the big line at the top of each step.
private struct BillySays: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(.largeTitle, design: .rounded, weight: .heavy))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The main button of a step. The label takes the readable color on the accent (white is not enough on some).
private struct ContinueButton: View {
    let title: LocalizedStringKey
    var isDisabled = false
    let action: () -> Void

    @Environment(ThemeStore.self) private var theme

    init(_ title: LocalizedStringKey, isDisabled: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isDisabled = isDisabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
                .foregroundStyle(theme.onAccentColor)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(isDisabled)
    }
}

/// What went wrong, in words (and with a symbol: never only a color).
private struct ProblemText: View {
    let text: String?

    init(_ text: String?) {
        self.text = text
    }

    var body: some View {
        if let text {
            Label(text, systemImage: "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(.red)
        }
    }
}

/// Four dots: where we are in the conversation.
private struct ProgressDots: View {
    let step: OnboardingStep

    @Environment(ThemeStore.self) private var theme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...OnboardingStep.count, id: \.self) { number in
                Circle()
                    .fill(number <= step.number ? theme.accentColor : Palette.line)
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Passo \(step.number) di \(OnboardingStep.count)"))
    }
}

// MARK: Previews

#if DEBUG

#Preview("Accoglienza · 1 nome") {
    OnboardingPreview(stage: .name)
}

#Preview("Accoglienza · 2 conto") {
    OnboardingPreview(stage: .account)
}

#Preview("Accoglienza · 3 entrata") {
    OnboardingPreview(stage: .income)
}

#Preview("Accoglienza · 4 fatto") {
    OnboardingPreview(stage: .done)
}

/// Each preview gets an empty store of its own, filled up to the step it shows (the shared sample store
/// already has everything, so it would always show the last step).
private struct OnboardingPreview: View {
    enum Stage { case name, account, income, done }

    private let context: NSManagedObjectContext

    init(stage: Stage) {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        _ = try? coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator

        if stage != .name, let household = try? HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context) {
            if stage != .account {
                let account = Account(context: context)
                account.name = "Conto principale"
                account.household = household
                if stage == .done {
                    _ = try? IncomeSetup.makeRule(
                        name: "Stipendio", amountText: "1500", payDay: 27, alreadyArrivedThisMonth: false,
                        account: account, in: household, context: context
                    )
                }
            }
            try? context.save()
        }
        self.context = context
    }

    var body: some View {
        // The store goes closest to the view: it wins over the shared sample one that `previewScreen` puts in.
        OnboardingView()
            .environment(\.managedObjectContext, context)
            .previewScreen()
    }
}

#endif

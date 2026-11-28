# Billy — brief di progetto

App per gestire il denaro, amichevole e senza il solito look da dashboard.
Autore: Gian (sviluppatore frontend: Angular/React, nuovo a Swift). Si lavora in vibe coding.

Riferimento visivo (non una specifica al pixel): https://claude.ai/artifact/AX7pS6YK3nJSLoJVsB3hcV
Le tavole "v2 · Home leggera" e "v2 · Billy ti chiede delle esagerazioni" sono quelle valide. Le direzioni A e B sono confluite nella v2, la C è scartata.

## Come lavorare con Gian

- Rispondi in italiano, tono leggero e amichevole. Commenti nel codice e nomi in inglese, stringhe dell'interfaccia in italiano.
- Spiega in una riga ogni concetto Swift/Apple nuovo (property wrapper, actor, ecc.) prendendo spunto dal mondo web quando aiuta.
- Gian usa GitHub Desktop: non fare commit né push, lascia le modifiche nella working tree e riassumi cosa è cambiato.
- Cambi piccoli e verificabili: a ogni passo il progetto deve compilare e avere una preview funzionante.
- SwiftUI pulito per primo: componenti custom solo dove la tabella dei componenti qui sotto dice "custom".
- Nessuna dipendenza di terze parti salvo necessità motivata. Niente analytics, niente backend: i dati vivono solo nell'iCloud dell'utente.

## Piattaforme e stack

- App Apple "universale": un solo target SwiftUI multipiattaforma per iPhone, iPad e Mac. Niente Android, niente web.
- iPhone Duo (pieghevole): per ora lo si tratta come un iPad, con size class e layout adattivi. Ottimizzazioni dedicate più avanti.
- Persistenza e sync: **Core Data + `NSPersistentCloudKitContainer`**, non SwiftData. Motivo: il conto comune richiede CloudKit Sharing (`CKShare`) e SwiftData + CloudKit non lo supporta (risposte DTS sui forum Apple, thread 2025-2026). Da ricontrollare all'avvio: se Apple lo ha aggiunto, rivalutare.
- Due store nello stesso container: uno `private` e uno con `databaseScope = .shared`. Riferimento: esempio Apple "Sharing Core Data objects between iCloud users".
- Grafici: Swift Charts. Notifiche: notifiche locali (`UserNotifications`) per scadenze ed esagerazioni. Più avanti: WidgetKit, App Intents (inserimento rapido, Shortcuts, Siri).
- Stato: Observation (`@Observable`). Soldi sempre come `Int64` in centesimi più codice valuta, mai `Double`.
- Lingua: italiano per primo, con String Catalog (`Localizable.xcstrings`) pronto per l'inglese.
- Target OS: ultima major release e la precedente (da confermare quando creiamo il progetto). Bundle id provvisorio: `com.<team>.billy`.

## Funzioni

1. **Conti**: carte, conti, risparmi, contanti. Vista per conto e vista unica "tutto insieme". I saldi sono inseriti a mano e riconciliabili. Niente collegamento bancario in v1: opzionale import CSV.
2. **Movimenti**: spese, entrate, trasferimenti tra conti (non contano come spese). Categoria fissa + sottocategoria dell'utente. Inserimento rapido.
3. **Ricorrenze** con scadenza (affitto, abbonamenti, rate) e notifica prima della scadenza.
4. **Posso permettermelo?**: prima di una spesa, simulazione del saldo a 3, 6 e 12 mesi con verdetto. Lista di desideri con priorità.
5. **Grafici**: mensili e storici con trend e media.
6. **Persone e conto comune**: utente singolo di base. Si può invitare un'altra persona (CloudKit Sharing, via invito) per un conto condiviso. Ogni movimento mostra chi l'ha fatto.
7. **Esagerazioni**: Billy nota quando una categoria o sottocategoria sale troppo e chiede se metterla sotto osservazione.
8. **Obiettivi** di risparmio (es. Vacanza).
9. **Toni di Billy**: registri di testo selezionabili.

## Modello dati (Core Data)

Entità principali. Gli importi sono `Int64` (centesimi).

- `Household` (radice condivisa): nome. Tutto ciò che è condiviso sta in questo grafo.
- `Person`: nome, iniziale, colore, identificativo CloudKit (`userRecordID`) se collegata.
- `Account`: nome, tipo (card, bank, savings, cash), valuta, saldo iniziale, `isSavings` (esclusi dal "liquido"), `isShared`.
- `Transaction`: importo, data, tipo (expense, income, transfer), nota, `categoryCode` (stringa), `subcategory` (opzionale), account di origine e di destinazione (per i trasferimenti), autore (`Person`), regola ricorrente di origine (opzionale).
- `Subcategory`: nome, `parentCategoryCode`, icona opzionale. Create dall'utente.
- `RecurringRule`: frequenza, intervallo, giorno, prossima scadenza, data di fine, importo, account, categoria.
- `Goal`: nome, importo obiettivo, accantonato, scadenza opzionale.
- `WishlistItem`: nome, prezzo, priorità, stato.
- `ExaggerationRule`: categoria/sottocategoria, soglia, periodo (week, month), attiva, `snoozedUntil`.
- Le preferenze personali (tono, colore, tema) NON sono nel grafo condiviso: `@AppStorage`/`UserDefaults`, oppure uno store privato.

Categorie fisse: sono un `enum` nel codice salvato come stringa, NON un'entità e NON una relazione. Servono dati e analisi stabili. Elenco iniziale: casa, cibo, trasporti, salute, svago, shopping, abbonamenti, altro, più `entrate`. Esempio: "Cibo (Ristorante)" = categoria `cibo` + sottocategoria "Ristorante".

Vincoli CloudKit da rispettare dal primo giorno:
- attributi opzionali o con valore di default; relazioni opzionali con relazione inversa;
- niente vincoli di unicità; niente regola di eliminazione "Deny";
- le relazioni non possono attraversare share o zone diverse: ogni share (Household) deve essere un grafo autonomo. Per questo categorie fisse come stringa e sottocategorie condivise dentro l'Household.

## Logica chiave (Swift puro, con test unitari)

- **Forecast**: funzione pura che, dati saldi, regole ricorrenti e media delle spese variabili per categoria (ultimi 3 mesi), produce il saldo giorno per giorno fino a N mesi. Deterministica e testata.
- **Quanto posso spendere oggi** (frase della Home), da raffinare:
  `max(0, (saldoLiquido + entrateAttesePerFineMese − ricorrentiInScadenzaPerFineMese − accantonamentiObiettivi − cuscinetto) / giorniRimastiOggiCompreso)`
  Il numeratore è anche il "ti restano ... a fine mese". `cuscinetto` è impostabile dall'utente.
- **Posso permettermelo?**: stesso forecast con la spesa in più. Verdetto: verde se il minimo previsto resta sopra il cuscinetto, giallo se lo tocca, rosso se va sotto. Mostra il saldo minimo a 3, 6 e 12 mesi.
- **Esagerazioni**: una categoria entra in osservazione se la spesa nel periodo supera la soglia dell'utente oppure circa 1,8 volte la sua mediana delle ultime 8 settimane. Regole anti-pesantezza:
  - al massimo un suggerimento alla volta sulla Home e pochi a settimana;
  - per ogni categoria si chiede una sola volta per periodo;
  - risposte: "Tienilo d'occhio" crea la regola; "Sto bene così" rimanda al prossimo periodo; "È una settimana speciale" esclude il periodo dalla media.
  - mai giudicare spese essenziali (casa, salute): niente prediche.

## Design system

Principi: energico ma pulito, blocchi grossi in stile widget, poca roba per schermata, Home come frase viva (non una dashboard con i soldi in alto), tono amichevole. Native-first.

### Token

- **Colori semantici** (chiaro / scuro): `bg` #F5F2EC / #0F1117; `card` #FFFFFF / #181B25; `ink` #16151A / #F3F4F8; `muted` #5E5B66 / #A3A8B8; `line` #E6E1D8 / #2B3040. Barra flottante: `pillBg` #16151A / #F3F4F8, `pillFg` #FFFFFF / #0F1117.
- **Accento personalizzabile** (`accent`), scelto dall'utente tra preset: viola #4B2FF0 (default), arancio #FF6A2B, rosa #FF3D8B, lime #B6F03C. Deriva sempre `onAccent` calcolando il contrasto WCAG: bianco o #16151A, quello con il rapporto più alto. Mai testo accento su sfondo chiaro senza controllare il contrasto.
- `soft` = accento al 20% (chiaro) / 26% (scuro) sopra lo sfondo, per blocchi secondari.
- Importi: negativi in `ink`, positivi in verde (#0B7A43 chiaro; scegliere una variante leggibile per lo scuro). Mai solo il colore a distinguerli: serve anche il segno.
- **Colori categoria** (tinta dell'icona e dei grafici, uguali in tutta l'app): casa azzurro, cibo verde, trasporti giallo, salute teal, svago corallo, shopping viola chiaro, abbonamenti blu, altro grigio, entrate verde scuro. Da definire nel codice come `CategoryStyle` con simbolo SF e tinta.
- **Tipografia**: partire con il sistema (SF) con `.fontDesign(.rounded)` per numeri e titoli grossi, SF normale per il testo. Sempre stili di testo con Dynamic Type, mai dimensioni fisse. Numeri con `.monospacedDigit()`. Il prototipo usava Bricolage Grotesque (titoli) e DM Sans (testo): valutare di includerli più avanti, non ora.
- **Forme e spazi**: griglia da 4 pt. Blocchi con angoli molto arrotondati (28-32 pt, `.continuous`), pillole e bottoni completamente tondi. Padding blocco 16-20, spazio tra blocchi 10-14.
- **Movimento**: molle leggere, feedback aptico alla conferma. Rispettare "Riduci movimento".

### Componenti

Per ognuno: scopo e approccio. "Nativo" = componente SwiftUI standard con stile; "custom" = vista nostra, tenuta piccola.

| Componente | Scopo | Approccio |
|---|---|---|
| `AppTheme` / `ThemeStore` | accento, aspetto (sistema/chiaro/scuro), tono di Billy | `@Observable` in `Environment` |
| `Navigation` | tab su iPhone, barra laterale su iPad/Mac | Nativo: `TabView` con `.tabViewStyle(.sidebarAdaptable)`. La pillola flottante è rifinitura futura |
| `BlockCard` | contenitore "widget": padding, angoli, fondo `card`/`accent`/`soft` | Custom (`ViewModifier` o container) |
| `LivingSentence` | frase della Home con cifre evidenziate (es. "€ 42") | Custom: layout a flusso, ripiego su `AttributedString` evidenziato |
| `StatBlock` | etichetta, valore grande, didascalia (Totale, In arrivo) | Custom sopra `BlockCard` |
| `NudgeCard` | messaggio di Billy con due azioni (esagerazioni) | Custom sopra `BlockCard` + `Button` nativi |
| `BillyBubble` | fumetto con avatar "b" nelle conversazioni di Billy | Custom |
| `PillButtonStyle` | primario / secondario contornato / testuale | `ButtonStyle` custom |
| `ChipGroup` | scelta soglia (€ 100/120/160 a settimana), periodo | Prima `Picker` nativo segmentato, chip custom se serve |
| `GoalProgressBlock` | titolo, barra, didascalia | `ProgressView`/`Gauge` con stile |
| `AmountText` | formatta centesimi + valuta + segno + colore | Custom piccolo, usato ovunque |
| `CategoryIcon` | quadrato arrotondato con simbolo SF e tinta categoria | Custom piccolo |
| `AuthorBadge` | cerchio con iniziale della persona, per "chi ha fatto cosa" | Custom piccolo |
| `TransactionRow` | icona, titolo, conto · autore, importo | Nativo `List` + vista di riga |
| `AccountRow` | puntino colore, nome, tipo, saldo | Nativo `List` |
| `MonthlyBarChart` | barre mensili, mese corrente in accento, linea tratteggiata della media | Nativo Swift Charts (`BarMark`, `RuleMark`) |
| `TrendChart` | andamento della spesa/saldo con proiezione tratteggiata | Nativo Swift Charts (`LineMark`) |
| `AffordVerdictCard` | voce desiderata, prezzo, verdetto, 3/6/12 mesi, curva | Custom sopra `BlockCard` + Swift Charts |
| `QuickAddSheet` | inserimento rapido movimento | Nativo: sheet con `Form`; sul Mac finestra/popover |
| Form e impostazioni | conti, categorie, ricorrenze, esagerazioni, tono | Nativo: `Form`, `Picker`, `Toggle`, `DatePicker` |

Layout adattivo: la Home usa blocchi in colonna su iPhone e una griglia adattiva (`LazyVGrid`) su iPad/Mac, con larghezza massima del contenuto (circa 700 pt) su schermi grandi. Su iPad/Mac le liste (movimenti) usano `NavigationSplitView` con dettaglio a lato.

### Accessibilità

- Contrasto minimo 4,5:1 per il testo, 3:1 per elementi grafici; un colore non è mai l'unica informazione.
- Dynamic Type su tutto, bersagli di tocco almeno 44 pt, etichette VoiceOver sui pulsanti con sola icona.
- I grafici hanno `accessibilityLabel` e descrizione riassuntiva (Swift Charts supporta i grafici audio).

## Toni di Billy

`enum BillyTone { case amichevole, neutro, tosto }`, con amichevole come predefinito. L'utente lo sceglie nelle impostazioni. Il tono cambia le parole, mai i numeri né la logica.

- Testi in `Localizable.xcstrings` con chiavi `evento.tono` (es. `exaggeration.amichevole`), con variabili formattate. Una funzione `BillyVoice.message(for:tone:)` costruisce il testo.
- Regole: mai colpevolizzare, mai prediche sulle spese essenziali, frasi brevi, niente emoji nell'app (usare simboli SF).
- Eventi iniziali e frasi di esempio:

| Evento | Amichevole | Neutro | Tosto |
|---|---|---|---|
| Esagerazione | "Ristorante: € 186 questa settimana, il doppio del solito. Non starai esagerando?" | "Ristorante: € 186 questa settimana, il doppio della tua media." | "€ 186 al ristorante in una settimana. Stai sforando: ti fermi o lo metti tra le esagerazioni?" |
| Scadenza vicina | "Psst, l'affitto (€ 780) arriva tra 3 giorni." | "Affitto di € 780 in scadenza tra 3 giorni." | "Affitto da € 780 tra 3 giorni. Fatti trovare pronto." |
| Obiettivo vicino | "Ci sei quasi, Gian: Vacanza al 62%!" | "Vacanza: 62% raggiunto." | "62%. Manca ancora il 38%: non mollare." |
| Via libera acquisto | "Via libera! Tra 6 mesi il saldo resta sopra € 4.200." | "Acquisto sostenibile: saldo minimo a 6 mesi € 4.200." | "Puoi farlo. Margine a 6 mesi: € 4.200. Non sprecarlo." |
| Frase Home | "Tutto a posto, Gian. Oggi puoi spendere fino a € 42 e a fine mese ti restano € 516." | "Oggi disponibili € 42. A fine mese: € 516." | "Budget di oggi: € 42. Non toccare i € 516 di fine mese." |

## Struttura del progetto (proposta)

```
Billy/
  App/                 BillyApp.swift, RootView (navigazione)
  Core/
    Persistence/       PersistenceController, modello .xcdatamodeld, store private+shared
    Money/             Money (centesimi + valuta), formattazione
    Forecast/          motore di previsione e "posso permettermelo?"
    Exaggeration/      rilevamento e regole
    Voice/             BillyTone, BillyVoice
  DesignSystem/
    Tokens/            colori, tipografia, forme, CategoryStyle
    Components/        i componenti della tabella
  Features/            Home, Transactions, Charts, Goals, Afford, Household, Settings
  Resources/           Localizable.xcstrings, Assets
BillyTests/            forecast, esagerazioni, formattazione soldi
```

## Roadmap

0. Creare il progetto multipiattaforma, abilitare iCloud/CloudKit e push in background, impostare i due store.
1. Modello dati + dati di esempio per le preview.
2. Design system (token + componenti base) e Home v2 con dati finti, tema e accento personalizzabili.
3. Conti e movimenti (CRUD) + inserimento rapido.
4. Ricorrenze + notifiche locali.
5. Grafici mensili e storici.
6. Persone e conto comune (CloudKit Sharing), con autore sui movimenti.
7. Posso permettermelo? + lista desideri + obiettivi.
8. Esagerazioni + toni di Billy.
9. Widget e App Intents.
10. Rifinitura iPad/Mac, poi iPhone Duo.

## Decisioni aperte

- SwiftData e CloudKit Sharing: ricontrollare allo start se è cambiato qualcosa.
- Target OS minimo e bundle id definitivo.
- Font personalizzati (Bricolage Grotesque / DM Sans) sì o no.
- Collegamento bancario (open banking): fuori dalla v1.
- Come si conclude un invito al conto comune quando l'altra persona non ha ancora l'app (messaggio d'invito, link, schermata di accoglienza).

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
- Il Mac di sviluppo ha 8 GB di RAM e il disco quasi pieno: simulatore + preview + debugger insieme mandano lo swap al limite e tutto va in timeout (lldb "timed out searching for Xcode SDK", preview che non si renderizzano). Preferire il dispositivo fisico "ProMax di Gian" per run e test, lanciare senza debugger se non serve, tenere acceso al massimo un simulatore (spegnerlo con `xcrun simctl shutdown`) e non ritentare in loop un rendering di preview andato in timeout.
- Nessuna dipendenza di terze parti salvo necessità motivata. Niente analytics, niente backend: i dati vivono solo nell'iCloud dell'utente.

## Piattaforme e stack

- App Apple "universale": un solo target SwiftUI multipiattaforma per iPhone, iPad e Mac. Niente Android, niente web.
- iPhone Duo (pieghevole): per ora lo si tratta come un iPad, con size class e layout adattivi. Ottimizzazioni dedicate più avanti.
- Persistenza e sync: **Core Data + `NSPersistentCloudKitContainer`**, non SwiftData. Motivo: il conto comune richiede CloudKit Sharing (`CKShare`) e SwiftData + CloudKit non lo supporta (risposte DTS sui forum Apple, thread 2025-2026). Da ricontrollare all'avvio: se Apple lo ha aggiunto, rivalutare.
- Due store nello stesso container: uno `private` e uno con `databaseScope = .shared`. Riferimento: esempio Apple "Sharing Core Data objects between iCloud users".
- Grafici: Swift Charts. Notifiche: notifiche locali (`UserNotifications`) per scadenze ed esagerazioni. Più avanti: WidgetKit, App Intents (inserimento rapido, Shortcuts, Siri).
- Stato: Observation (`@Observable`). Soldi sempre come `Int64` in centesimi più codice valuta, mai `Double`.
- Lingua: italiano per primo, con String Catalog (`Localizable.xcstrings`) pronto per l'inglese. Il catalog non esiste ancora: nel frattempo l'app forza il locale `it_IT` (`AppLocale`, in `billyApp` e nelle preview) perché date e numeri non si mischino con i testi italiani. Da togliere quando arriva l'inglese.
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
- `Movement` (movimento; nome scelto al posto di `Transaction` per non scontrarsi con `SwiftUI.Transaction`): importo, data, tipo (expense, income, transfer), nota, `categoryCode` (stringa), `subcategory` (opzionale), account di origine e di destinazione (per i trasferimenti), autore (`Person`), regola ricorrente di origine (opzionale).
  - **Importi sempre positivi nel database**: il segno viene dal tipo. `Movement.signedAmount` dà il valore con segno (expense negativo, income positivo, transfer zero, cioè neutro). Somme e segni mostrati partono da lì, mai da `amountCents` grezzo.
- `Subcategory`: nome, `parentCategoryCode`, `iconName` (SF Symbol, opzionale). Create dall'utente.
- `RecurringRule`: nome (es. "Affitto"), tipo (`kind`: expense o income, per distinguere affitto da stipendio), frequenza, intervallo, giorno del mese, prossima scadenza, data di fine, importo (positivo, come i movimenti), account, categoria, sottocategoria (opzionale, la ereditano i movimenti registrati), `autoBook` (registrazione automatica, sì/no). Aggiungere una relazione opzionale al modello è una migrazione leggera automatica, ma va provata su un dispositivo con dati veri.
- I valori enum (tipo di conto, tipo di movimento, frequenza, stato, periodo) sono salvati come stringhe (`kindRaw`, `frequencyRaw`, ...) con enum Swift e accessor tipizzati in `ManagedObject+Typed.swift`: aggiungere un caso non richiede migrazioni.
- `Goal`: nome, importo obiettivo, accantonato, scadenza opzionale.
- `WishlistItem`: nome, prezzo, priorità, stato.
- `ExaggerationRule`: categoria/sottocategoria, soglia, periodo (week, month), attiva, `snoozedUntil`.
- Le preferenze personali (tono, colore, tema) NON sono nel grafo condiviso: `@AppStorage`/`UserDefaults`, oppure uno store privato.

Categorie fisse: sono un `enum` nel codice salvato come stringa, NON un'entità e NON una relazione. Servono dati e analisi stabili. Elenco: casa, cibo, trasporti, salute, svago, shopping, abbonamenti, finanziamenti, altro, più `entrate`. **Abbonamenti** = servizi che si pagano a periodo e si possono disdire (palestra, streaming); **Finanziamenti** = un acquisto pagato a rate con una fine (frigorifero, auto). Entrambi sono quasi sempre ricorrenze, ma restano categorie separate. I finanziamenti contano tra le spese essenziali (`isEssential`): niente prediche. Aggiungere una categoria è solo un caso dell'enum (nessuna migrazione). Esempio: "Cibo (Ristorante)" = categoria `cibo` + sottocategoria "Ristorante".

Vincoli CloudKit da rispettare dal primo giorno:
- attributi opzionali o con valore di default; relazioni opzionali con relazione inversa;
- niente vincoli di unicità; niente regola di eliminazione "Deny";
- le relazioni non possono attraversare share o zone diverse: ogni share (Household) deve essere un grafo autonomo. Per questo categorie fisse come stringa e sottocategorie condivise dentro l'Household.

Comportamenti decisi al passo 3 (conti e movimenti):
- **Dove stanno i conti**: non c'è un tab dedicato. Si gestiscono (aggiungi, modifica, elimina) da un foglio che si apre dalla riga "Conti" in cima alla lista del tab Movimenti; lo stesso tab ha il filtro per conto (un menu con l'icona filtro, piena quando è attivo, in barra accanto al "+"; NON è un secondo ingresso ai conti) e la vista "Tutti i conti".
- **Riconciliare**: nel form di un conto esistente il campo è il saldo ATTUALE. Se lo si corregge, i movimenti restano com'erano e viene spostato il saldo iniziale, così tutto continua a tornare (`AccountDraft.apply`).
- **Eliminare un conto**: cancella anche i suoi movimenti (cascade). I trasferimenti arrivati su quel conto restano, senza conto di destinazione. L'app lo dice prima di confermare.
- **Valuta**: per ora un solo valore per tutti i conti (quella del primo conto, euro all'inizio), senza selettore nell'interfaccia. I trasferimenti sono ammessi solo tra conti con la stessa valuta; il totale della Home somma solo i conti della valuta base. Multi-valuta: da progettare.
- **Importi digitati**: `Money(input:)` legge "12,50", "1.250,50", ecc. in centesimi esatti (mai `Double`), rifiuta segni, lettere e più di 2 decimali. Il tastierino numerico dell'iPhone (`.decimalPad`) non ha il meno: per i saldi negativi il form dei conti ha l'interruttore «Saldo in rosso».
- **Form a bozza**: `AccountDraft` e `MovementDraft` sono valori puri che validano e scrivono sull'oggetto Core Data solo al salvataggio; annullare non lascia tracce (nemmeno una sottocategoria nuova).
- **Primo avvio**: la Home chiede il nome e crea `Household` + `Person` (`HouseholdSetup`). Se due dispositivi fanno il primo avvio prima di sincronizzarsi nascono due `Household`: `HouseholdMaintenance` le unisce (vedi passo 6).
- **Chi sono io**: finché non c'è il CloudKit user record (passo 6), "la persona corrente" è la prima per nome (`Household.currentPerson`).
- **Movimenti futuri = pianificati, non contano**: un movimento datato dopo oggi non entra nel saldo (totale della Home, saldo dei conti), nei totali mensili, nell'anello per categoria né nello storico del saldo, finché non arriva il suo giorno; tutto il giorno di oggi conta, qualunque sia l'ora. Un'unica regola, `ChartData.isFuture`, usata ovunque, così Home e grafici coincidono sempre (l'ultimo punto dello storico è il totale della Home). `Account.balance(asOf:)` vale per giorno; un movimento senza data conta come prima. Il Forecast del passo 7 è il posto dove i movimenti futuri e le ricorrenze pesano sul saldo previsto. **Programmati**: i movimenti futuri non stanno nella lista per giorno (che è ciò che è successo) ma in una riga "Programmati" in cima alla lista del tab Movimenti, sotto "Conti" e "Ricorrenze", che esiste SOLO se ce n'è almeno uno (sottotitolo: quanti sono e la data del prossimo; segue il filtro per conto). Apre un foglio (`PlannedMovementsView`) con i movimenti raggruppati per giorno, il più vicino prima; tap = modifica con lo stesso `MovementForm`, swipe = elimina. Niente etichetta sulle righe: la data e la sezione dicono già che sono programmati. Per un pagamento singolo futuro (es. l'ultima rata) il modo più completo resta una ricorrenza con data di fine uguale alla data (un solo pagamento): dà il promemoria, la registrazione automatica e compare in "In arrivo" nella Home; un movimento programmato semplice non ha il promemoria, ma dal 7d compare in "In arrivo" nella Home (vedi il passo 7).

Comportamenti decisi al passo 4 (ricorrenze e promemoria):
- **Dove stanno**: foglio "Ricorrenze" aperto dalla riga "Ricorrenze" in cima alla lista del tab Movimenti, subito sotto "Conti" (con quante ce ne sono e, in un pallino in accento, quante sono da registrare). La lista resta visibile anche senza movimenti, così le due righe sono sempre raggiungibili. **Non esiste un form separato**: una ricorrenza è un movimento che si ripete. Si crea dal "+" del tab Movimenti (stesso `MovementForm`) con la sezione "Ripetizione" (Mai / Settimanale / Mensile / Annuale, intervallo, data di fine) e si modifica con lo stesso form dalla lista Ricorrenze. Con data di oggi o passata il primo pagamento viene registrato subito e la ricorrenza passa alla scadenza dopo; con data futura è solo programmata (`MovementDraft.commit`). I trasferimenti non si ripetono; un movimento già esistente non diventa una ricorrenza. Elenco in tre sezioni: "Da registrare" (scadute o in scadenza oggi), "In arrivo", "Concluse".
- **Registrazione: scelta ESPLICITA per ogni ricorrenza** (casella "Registra in automatico alla scadenza" nel form, con sotto la spiegazione di cosa succede; `RecurringRule.autoBook`). Il perché: il saldo conta solo i movimenti scritti, quindi una ricorrenza non registrata fa sembrare sbagliato il valore in Home.
  - **Automatica** (proposta accesa per le nuove ricorrenze): alla scadenza Billy scrive il `Movement` da solo (datato alla scadenza, con `recurringRule` collegata) e porta la regola alla scadenza dopo. Lo fa quando l'app si apre, torna in primo piano o arrivano dati da iCloud (`ReminderCoordinator.bookDuePayments`), anche per i giri persi mentre era chiusa, ciascuno con la sua data (massimo 120 per regola). Se poi il pagamento non avviene, si elimina il movimento (o si salta).
  - **Manuale**: alla scadenza ti avvisa e aspetta **Registra** (crea il movimento e avanza) oppure **Salta** (solo avanza); se è in ritardo di più giri si ripete. Le ricorrenze create prima di questa scelta restano manuali (default del modello: no).
  - Un pagamento che ha già un movimento alla sua data non si scrive due volte (`hasMovement`): regge due dispositivi che aprono l'app a distanza di tempo. Rischio residuo: due dispositivi che aprono nello stesso istante, prima di sincronizzarsi, possono creare due movimenti uguali. I doppioni vengono tolti da `HouseholdMaintenance.removeDuplicateBookings` (stessa regola e stessa data: ne resta uno).
- **Date** (`RecurrenceSchedule`, logica pura): il giorno del mese è un'àncora separata dalla scadenza corrente, quindi il 31 diventa 28/29 a febbraio e poi torna 31 (non scivola al 28). Settimana = +7 giorni di calendario (regge il cambio ora legale), tutte le scadenze sono a inizio giornata.
- **Fine**: se la scadenza successiva supererebbe la data di fine, `nextDueDate` diventa nil e la regola è "Conclusa". Modificandola si può riaprire. **La fine si dà come data OPPURE come numero di pagamenti** (selettore "Finisce" nel form: Mai / Dopo un numero di pagamenti / In una data): si salva SEMPRE e solo `endDate`, il numero è un modo comodo per scriverla (nessuna modifica al modello). "N pagamenti" conta anche quello della data del form (3 = questo e altri 2) e il form mostra l'altra metà del calcolo ("L'ultimo è il 5 febbraio", oppure "3 pagamenti, questo compreso"), così non serve cercare la scadenza altrove. Passando da un modo all'altro il significato resta (la data diventa il numero di pagamenti fino a lì, e viceversa). Riaprendo una ricorrenza la cui fine cade esattamente su un pagamento si vede il numero di quelli che restano, altrimenti la data. La lista Ricorrenze dice "Ancora N pagamenti" o "Ultimo pagamento". Un solo pagamento (es. l'ultima rata) = numero 1: promemoria, registrazione automatica e voce in "In arrivo". Logica pura in `RecurrenceSchedule.paymentCount(from:through:)` e `dateOfPayment(_:from:)` (tetto `maxPayments` = 600). Eliminare una regola non tocca i movimenti già registrati.
- **Promemoria = notifiche locali** (`UserNotifications`, niente server). Preferenze PERSONALI in `UserDefaults` (non nel grafo condiviso), che si cambiano in **Impostazioni > Promemoria** (`ReminderSettingsSection`; il foglio Ricorrenze rimanda lì con una riga): acceso/spento e quanti giorni prima per le uscite (0, 1, 2, 3 o 7; default 3) e A CHE ORA (la sceglie l'utente, ore e minuti, `ReminderSettings.minuteOfDay`: minuti dopo la mezzanotte, default 9:00; un valore fuori dal giorno vale il default). Il foglio Ricorrenze apre con una frase che dice QUANDO Billy avvisa (giorni e ora correnti) e che per cambiarlo si va in Impostazioni (`ReminderCopy.summary`, o "I promemoria sono spenti"). Le spese ricevono il promemoria N giorni prima; le entrate che non si registrano da sole ricevono la notifica del giorno di paga (vedi il passo 7).
- **Come si pianificano** (`ReminderPlanner`, pura): ogni volta si rifà tutto da zero. Fino a 3 scadenze per regola entro 120 giorni, al massimo 50 in totale (il sistema ne tiene 64). Gli identificatori iniziano con `billy.reminder.`, così si tolgono solo i nostri. `ReminderCoordinator` ripianifica quando cambiano i dati (anche da iCloud) o le preferenze, con un secondo di attesa, e quando l'app torna in primo piano.
- **Permesso**: si chiede la prima volta che si salva una spesa ricorrente (o si riaccendono i promemoria), non all'avvio. Se è negato, il foglio lo dice e rimanda alle impostazioni di sistema.
- **Test**: `NotificationScheduling` astrae il centro notifiche, quindi i test usano uno finto e non toccano mai le notifiche vere.
- **Testi**: per ora solo il tono amichevole scritto a mano ("Psst, Affitto (€ 780) arriva tra 3 giorni."), da spostare in `BillyVoice` al passo 8. Il nome è quello digitato dall'utente, quindi non si può mettere l'articolo davanti.
- **Home**: il blocco soft mostra la prossima spesa ricorrente come "In arrivo", e come **"Da registrare"** quando è di oggi o in ritardo ("Affitto, in ritardo di 2 giorni"): una ricorrenza manuale scaduta non deve mai sparire. Un tap apre il foglio Ricorrenze (stessa schermata della riga nel tab Movimenti), dove si registra o si salta.

Comportamenti decisi al passo 5 (grafici):
- **Dove**: tab Grafici (`ChartsView`), due blocchi: "Spese/Entrate per mese" (`MonthlyBarChart`, selettore Spese/Entrate e intervallo 6/12 mesi) e "Saldo nel tempo" (`TrendChart`).
- **Logica pura** in `Core/Charts/ChartData.swift` (testata): i trasferimenti non contano mai; la **media** è sui mesi completi, esclude il mese corrente e i mesi vuoti prima del primo movimento (uno zero in mezzo è uno zero vero); lo **storico del saldo** parte dal mese del primo movimento e finisce oggi, quindi l'ultimo punto coincide col totale della Home.
- **La tendenza NON è il Forecast**: è la continuazione semplice della variazione media mensile (ultimi 6 mesi completi), tratteggiata. Non conosce ricorrenze né spese previste. Il vero Forecast arriva al passo 7.
- **Accessibilità**: ogni barra/punto ha etichetta e valore; il riepilogo sopra il grafico è testo; la legenda distingue pieno/tratteggiato, non solo il colore. Lo `y` è `Double` solo per disegnare (centesimi / 100), mai per calcolare.
- **Dati di esempio**: `PreviewData` ha 5 mesi di storia in più, con i saldi iniziali corretti perché i totali (Home € 12.480) non cambino.
- **Mac**: un `Picker` segmentato riempie la riga solo se mostra l'etichetta (`.labelsHidden()` solo fuori da macOS); `.frame(maxWidth:)` non basta. Nei grafici resta stretto e centrato (look nativo Mac).

Passo 6, prima parte (pulizia dei doppioni da sync; il resto del passo 6 è ancora da fare):
- `HouseholdMaintenance.cleanUp` gira prima di ogni registrazione automatica (all'avvio, in primo piano, a ogni dato in arrivo). Unisce le `Household` dello STESSO store (vince quella con più contenuto, a parità un ordine uguale su ogni dispositivo), sposta dentro tutto il resto e fonde le persone con lo stesso nome; poi toglie i pagamenti automatici scritti due volte. Non unisce mai tra store diversi: una household condivisa da altri vive nello store `shared` ed è un grafo a parte.
- Da fare: invito e conto condiviso (`CKShare`, `UICloudSharingController`, entitlements), "chi sono io" dal CloudKit user record al posto di `currentPerson`, test su due dispositivi reali con due account iCloud. Non si può verificare né con i test né con le preview. Sottocategorie doppie (stesso nome e categoria) non sono ancora unite.

Passo 5.5 (aggiunte ai grafici, prima del passo 6):
- **Insieme**: il selettore dei Grafici ha tre voci: Spese, Entrate, Insieme. "Insieme" (`MonthlyFlowChart`) mostra per ogni mese due barre affiancate (entrate in verde, spese neutre) e nel riepilogo il netto del mese (entrate meno spese, con il segno). Logica: `ChartData.monthlyFlows`.
- **Dove vanno i soldi**: terzo blocco, visibile con Spese e Insieme, non con Entrate. Un anello (`CategoryRingChart`, `SectorMark` con `innerRadius`) con le spese del mese per categoria, il totale al centro (o la categoria sotto il dito) e sotto una lista con icona, nome, percentuale e importo. Il mese si sceglie da un menu (default il corrente). Al massimo 6 fette: le più piccole si fondono in "Altro" senza perdere denaro e senza creare due "Altro" (`ChartData.categoryBreakdown`). Le barre circolari concentriche NON esistono in Swift Charts: l'anello è il più vicino. Le percentuali sono arrotondate, quindi possono non sommare a 100.
- **Home**: blocco "Questo mese" con il netto e, sotto, entrate e spese; un tap apre il tab Grafici (`RootView` tiene la selezione del tab). Stesse cifre dei Grafici (`HomeSnapshot.monthIncome/monthExpenses`, test dedicato).

## Passo 7: accoglienza, entrata principale, Forecast (decisioni di Gian)

- **Ordine**: 7a accoglienza a frasi (fatto); 7b notifica "È giorno di paga" con azioni (fatto); 7c motore del Forecast (fatto: puro, testato); 7d frase della Home con le cifre vere e i Programmati in "In arrivo" (fatto); 7e "Posso permettermelo?", desideri, obiettivi. Una cosa alla volta.
- **L'entrata principale guida il Forecast**, quindi si chiede subito. Nessun campo nuovo nei dati: è una `RecurringRule` di tipo entrata (`IncomeSetup.makeRule`), mensile, categoria `entrate`.
- **Le entrate non si registrano da sole**: `autoBook` è SEMPRE spento per le entrate (Billy non scrive un accredito non ancora arrivato; il giorno di paga chiede quanto è arrivato). Creare la regola non scrive nulla (target `.rule`): una paga già passata e NON arrivata compare come "Da registrare". L'unica eccezione è "già sul conto" (vedi l'accoglienza qui sotto).
- **Entrata variabile** (giorno fisso, importo che cambia): l'importo inserito è "di solito". Per il Forecast si userà il **MINIMO degli ultimi 3 importi registrati** (prudente, vicino alla media salvo grossi cambi); finché non ci sono registrazioni vale l'importo "di solito". Chi non ha un'entrata (o non ha una data fissa) usa "Salta per ora" (il Forecast partirà dalla media dei mesi registrati).
- **Notifica del giorno di paga (7b, fatto)**: `ReminderPlanner` pianifica per ogni entrata che NON si registra da sola (`isIncome && !autoBook`) due notifiche per paga, all'ora scelta dall'utente: il giorno stesso ("È giorno di paga") e il giorno dopo ("Ieri era giorno di paga"), al massimo due per paga; fino a 3 paghe in avanti; i giorni di preavviso valgono solo per le spese. Quando l'utente risponde la regola avanza e si ripianifica da zero, quindi quella del giorno dopo sparisce da sola. Le notifiche portano la categoria `billy.payday` con tre azioni: **"Come previsto"** (registra l'importo della regola, "di solito"), **"Inserisci importo"** (`UNTextInputNotificationAction`: scrive la paga con la cifra digitata; la regola mantiene il suo importo "di solito") e **"Più tardi"** (non fa nulla: quella del giorno dopo è già pianificata; dopo non ce ne sono altre, resta "Da registrare" nella Home). La paga è datata nel giorno di paga (la scadenza della regola) anche se si risponde dopo. `PayDayResponse` decide (testato), `NotificationResponder` è il delegato (impostato in `billyApp.init`, non in `.task`: una risposta a app chiusa la sveglia e il delegato deve già esserci; mostra le notifiche anche con l'app aperta). Un importo non valido non registra nulla e risponde con una notifica "Non ho capito l'importo" (id `billy.say.`, fuori dal prefisso dei promemoria, così la ripianificazione non la toglie). **Il permesso** si chiede alla creazione dell'entrata (accoglienza, passo 3) o salvando una ricorrenza di entrata manuale dal form. L'interruttore dei promemoria vale anche per la paga ("Avvisami delle scadenze e del giorno di paga"). **Le entrate nuove nascono SEMPRE manuali**: nel form, passare a Entrata spegne `autoBook` (tornando a Spesa si riaccende); l'utente può riaccenderlo di proposito. **Home**: un'entrata scaduta e non registrata compare come "Da registrare" (le entrate non ancora scadute no: quel blocco è la prossima uscita). **Attenzione, lezione imparata**: `NSPersistentStoreCoordinator.managedObjectID(forURIRepresentation:)` lancia un'eccezione Objective-C (non catturabile da Swift: l'app abortisce) se l'URL non ha la forma `x-coredata://<store>/RecurringRule/p<n>`; per questo `PayDayResponse.isRuleID` valida la forma PRIMA di chiamarla. L'id arriva da una notifica, cioè da fuori.
- **Cuscinetto**: 0 di default, si cambia nelle Impostazioni, NON si chiede in accoglienza.
- **Tono**: per ora solo l'amichevole; i testi dell'accoglienza vanno poi in `BillyVoice` (passo 8). Le frasi sono UNA stringa con segnaposto `{nome}` (come `LivingSentence` con `**`), così i traduttori possono riordinare.
- **Accoglienza (7a)**: `OnboardingView`, quattro passi come conversazione di frasi da completare (`FillInSentence`, con campi `BlankTextField` / `BlankMenu` dentro la frase): 1 nome ("Come ti chiamo?"), 2 primo conto ("Lo chiamo … È … e adesso ci sono …"), 3 entrata ("La mia entrata si chiama …, arriva ogni mese il giorno … ed è di almeno …": l'importo è PRUDENTE, il più basso degli ultimi mesi, coerente con la regola del minimo del Forecast; più "I soldi di questo mese sono già sul conto / non sono ancora arrivati", chiesto solo se il giorno è già passato; se sono già sul conto Billy li SCRIVE come movimento di entrata di questo mese (datato nel giorno di paga, con l'importo scritto) e sposta indietro il saldo iniziale del conto della stessa cifra: il saldo resta quello scritto, nessun doppio conteggio, e "Questo mese", i grafici e lo storico vedono la paga; la regola aspetta quella del mese dopo. Se l'importo era diverso si corregge il movimento come ogni altro), 4 fatto. Dal passo 2 ogni domanda ha una via d'uscita (conto vuoto = saldo 0; entrata: "Salta per ora", che dice cosa si perde: senza entrata niente previsioni).
  - **Il passo si DERIVA dai dati** (`OnboardingStep.current`): ogni risposta si salva subito, chiudere l'app a metà riprende dal punto giusto. Flag personali in `UserDefaults`: `onboarding.inProgress` (la Home mostra l'accoglienza finché è accesa, finché non si tocca "Cominciamo") e `onboarding.incomeSkipped`. Chi ha già household e conti e non ha il flag (Gian) non la vede mai.
  - Il vecchio invito `HomeNoAccounts` non esiste più: un household senza conti riparte dal passo 2.
  - **Da fare**: carta di Billy nella Home ("Mi dici da dove arrivano i tuoi soldi?") per chi ha saltato l'entrata o per i dati già esistenti, con la stessa domanda del passo 3 in un foglio.
- **Frase della Home (7d, fatto): si basa sul CICLO DI PAGA, non sul saldo del conto** (decisione di Gian: chi ha 6.000 euro in conto non deve leggere "puoi spendere 3.000": i soldi di mesi vecchi non c'entrano, la domanda è "quanto mi avanza di QUESTO stipendio fino al prossimo"). `PayCycle.make` (pura, `Core/Forecast/PayCycle.swift`, testata): ciclo = dall'ultima paga alla prossima scadenza dell'entrata principale. `avanza = paga del ciclo − speso dal giorno di paga − ancora da pagare prima della prossima paga − cuscinetto`; `oggi = avanza / giorni fino alla prossima paga, oggi compreso` (mai sotto zero). **Entrata principale** = la regola di entrata con l'importo più alto che ha ancora una scadenza, su un conto liquido (`PayCycleSnapshot.mainIncome`); le altre entrate NON aumentano il budget (personalizzazione futura). **Paga del ciclo** = l'ultima paga REGISTRATA di quella regola entro il periodo precedente (con una settimana di tolleranza per una paga arrivata in anticipo), altrimenti si ipotizza la scadenza precedente con l'importo "di solito". **Speso** = tutte le spese già avvenute dal giorno di paga a oggi (ricorrenze registrate comprese; i trasferimenti non contano). **Ancora da pagare** = lo stesso motore del Forecast, solo uscite (ricorrenze, comprese quelle scadute non registrate, e spese programmate), senza saldo e senza spesa media. Tre stati (`HomeSnapshot.Period`): `untilPayDay(data)` = ciclo in corso ("Tutto a posto, Gian. Oggi puoi spendere fino a € X e dello stipendio ti restano € Y fino al 10 dicembre."); `waitingForPay` = la paga è scaduta o in scadenza oggi e nessuno l'ha registrata: NIENTE cifre inventate, la frase dice che la paga non è ancora registrata (la Home mostra anche "Da registrare"); `untilEndOfMonth` = nessuna entrata con data: ripiego su `MonthBudget` (saldo liquido fino a fine mese, punto più basso del mese). Se l'avanzo è negativo la frase NON dice "Tutto a posto" ma "Occhio, {nome}: con quello che è già previsto, per arrivare al 10 dicembre mancano € X. Per oggi meglio andarci piano." (stesso schema nel ripiego). Il cuscinetto è un parametro (`HomeSnapshot(cushionCents:)`, 0 per ora): l'impostazione arriva dopo, come "quanto voglio mettere da parte a ogni ciclo". Gli accantonamenti degli obiettivi si tolgono al 7e. Idee future: ciclo di paga o mese di calendario a scelta, categorie da escludere, "messo da parte" (trasferimenti verso i risparmi nel ciclo) e "al ritmo attuale chiuderai il ciclo con +Z". Il Forecast con il saldo resta il motore di "Posso permettermelo?" (7e). **"In arrivo" include i Programmati**: la prossima spesa è la più vicina tra le ricorrenze e i movimenti di spesa futuri (a parità vince la ricorrenza); un tap sui Programmati apre `PlannedMovementsView`, su una ricorrenza il foglio Ricorrenze (`HomeSnapshot.NextDue.source`). Le entrate programmate non compaiono.
- **Motore del Forecast (7c, fatto)**: `Core/Forecast/`, logica pura e testata (`ForecastTests`). `Forecast.run(input, from:, months:)` dà il saldo giorno per giorno (il giorno 0 è oggi, `months` almeno 1: 12 mesi = 366 punti). Regole di prodotto:
  - Parte dal saldo LIQUIDO di oggi (niente risparmi, solo la valuta base) che ha GIÀ tutto ciò che è successo fino a oggi: un movimento di oggi non rientra tra i programmati.
  - Le ricorrenze pesano alle loro scadenze (`RecurrenceSchedule`, fine rispettata); i movimenti programmati nel loro giorno (compresi i trasferimenti da/verso conti non liquidi).
  - Il resto delle spese (spesa "variabile", cioè non ricorrente) pesa come la **media mensile degli ultimi 3 mesi completi** (`ForecastEstimates.variableMonthlyCents`: esclude i pagamenti legati a una ricorrenza, il mese in corso e i mesi prima del primo movimento), distribuita sui giorni con centesimi esatti (`giorno x mensile x 12 / 365` cumulativo: un anno fa esattamente 12 mesi). Il giorno 0 non la tocca.
  - **Prudenza asimmetrica su ciò che è scaduto e non registrato**: una SPESA scaduta o di oggi conta nel giorno 0 (verrà pagata; al massimo 3 pagamenti arretrati per regola, così una regola dimenticata per anni non conta migliaia di pagamenti); un'ENTRATA no, finché non viene scritta (Billy non conta soldi non ancora arrivati).
  - Entrata attesa = **minimo degli ultimi 3 importi registrati** di quella regola, altrimenti l'importo "di solito" (`ForecastEstimates.expectedIncome`).
  - `ForecastResult.lowest(through:)` dà il punto più basso (a parità vince il giorno più vicino): è ciò che guarderà "Posso permettermelo?". `ForecastInput.adding(spendingCents:on:)` aggiunge la spesa da simulare.
  - `ForecastSnapshot` è l'adattatore da Core Data (`input(for:)`, `run(for:)`). Non è ancora usato da nessuna schermata: arriva con 7d (frase della Home) e 7e.

- **Inserimento rapido (il "+" accanto ai tab)**: decisione di Gian, per non dover passare da Movimenti per scrivere una spesa. In `RootView` c'è un `Tab` con ruolo `.prominent` (titolo "Nuovo movimento", icona `plus`): il trattamento prominente è ciò che il sistema disegna come cerchio STACCATO accanto alla barra (come il tasto "nuovo messaggio" accanto alla pillola di ricerca in Messaggi; con `.search` lo staccamento è solo "possibile per default", non garantito), ma NON è una pagina: il `Binding` della selezione intercetta il tocco, porta su **Movimenti** e apre lì il foglio `MovementForm`. Perché non "restare dove si è": rifiutare la selezione (lasciarla com'era) faceva selezionare per un istante il tab "+" e poi tornare indietro, e la pagina sfarfallava (la console non c'entra: i suoi avvisi sono solo della tastiera di sistema). Non esiste in SwiftUI un tab-azione che non selezioni nulla, né si può intercettare la selezione prima che il sistema la applichi (`shouldSelect` è di UIKit, e SwiftUI usa già quel delegato). Alternativa scartata: bottone nostro fuori dalla `TabView` (nessun sfarfallio, ma sta sopra la barra e non accanto, ed è un componente custom di navigazione). Compare solo se c'è una household, almeno un conto e l'accoglienza è finita (`onboarding.inProgress` spento). **Su Mac il tab "+" non esiste** (`#if !os(macOS)`): il "+" sta nella toolbar di Movimenti, accanto al filtro. ⌘N vale ovunque ed è una voce vera del menu File, "Nuovo movimento" (`NewMovementCommands`, che sostituisce la voce di sistema "Nuovo": Billy non ha documenti): `RootView` espone l'azione con `focusedSceneValue` (nil, e quindi voce grigia, finché non c'è un conto o durante l'accoglienza) e con un valore d'ambiente `newMovement` che il bottone della toolbar Mac chiama. Vale anche su iPad con tastiera (tenendo premuto ⌘) e NON sposta nessuna pagina: il foglio si apre dove si è. Il "+" nella toolbar del tab Movimenti è sparito su iPhone e iPad (su Mac è tornato, vedi sopra); restano il filtro per conto e il bottone "Aggiungi un movimento" della lista vuota. Su iPad con la barra laterale il "+" compare come voce "Nuovo movimento". I "+" dentro i fogli Conti e Ricorrenze restano: sono azioni diverse. **Non verificato a schermo**: se anche così sfarfalla: pulsante flottante nostro o `tabViewBottomAccessory`.

## Modello commerciale e modalità di archiviazione (decisioni di Gian)

- **Locale prima**: l'app deve funzionare per intero senza iCloud. Il default di un nuovo utente è "solo su questo dispositivo": il primo avvio non tocca iCloud. La sincronizzazione è una scelta esplicita (impostazioni), applicata al lancio successivo togliendo o mettendo le opzioni CloudKit dallo store. Prima di attivarla va verificato che lo store tenga sempre la cronologia delle modifiche. Tornare a locale lascia la copia già su iCloud dov'è. Gian è l'unico utente oggi: i dati attuali si possono cancellare.
- **Gratis**: tutto ciò che è locale (conti, movimenti, ricorrenze, promemoria, grafici di base, Forecast, obiettivi, esagerazioni) e l'**export/import dei dati** (JSON, più il CSV già previsto), che non va mai messo a pagamento: è la via d'uscita e di migrazione.
- **A pagamento ("Plus")**: per ora SOLO ciò che è legato a iCloud: sincronizzazione tra dispositivi e conto condiviso. Idee future, non ora: grafici più specifici, colore d'accento e personalizzazione, gruppi di più di due persone.
- **Come si paga**: sia un **abbonamento minimo** ("Supportami", sblocca tutto) sia un **acquisto una tantum**; i due danno lo stesso diritto. StoreKit 2. Un piccolo strato `Entitlements` (gratis / Plus) è l'unico punto che le funzioni interrogano; nei test c'è una versione finta, così non si spargono controlli di acquisto nel codice.
- **Codici per gli amici**: si usano gli **offer code di Apple** (valgono per ogni tipo di acquisto in-app, anche non consumabili e abbonamenti; si generano in App Store Connect e si riscattano nell'app con `.offerCodeRedemption`). Niente sistema di codici nostro: sarebbe aggirabile e rischia il rifiuto in revisione. Per i test: Xcode StoreKit configuration e TestFlight.
- **Stato del passo 6a**: fatti `StorageMode` (locale di default; iCloud solo se scelto E con Plus, letto una volta all'avvio in `billyApp`), `EntitlementStore` (piano gratis/Plus; interruttore di prova solo DEBUG nelle Impostazioni) e una scheda Impostazioni minima. In locale lo store è solo quello privato, senza opzioni CloudKit (stesso file). **Export/import fatto** (`Core/Backup/DataBackup.swift`, sezione "Copia di sicurezza" nelle Impostazioni, sempre gratis): JSON con tutta la household (riferimenti con id locali, enum come stringhe grezze, `userRecordID` escluso apposta), CSV dei soli movimenti (importi col segno, punto decimale, testi che iniziano con `= + - @` protetti dalle formule). L'import SOSTITUISCE tutto: `inspect` legge e valida il file prima della conferma (mostra quanti conti/movimenti ci sono), poi cancella e riscrive in un solo salvataggio con rollback se qualcosa fallisce; agisce solo sullo store privato (`\.privateStore`), mai su quello `shared`. Niente import CSV per ora. **StoreKit 2 fatto** (`Core/Store/`): `PlusProducts` (pura, testata) dice quali acquisti valgono Plus: prodotti `com.gianlucamarino.billy.plus.monthly` (abbonamento "Supportami") e `...plus.lifetime` (una tantum), non revocati né scaduti; un prodotto sconosciuto non dà niente. `PurchaseObserver` ascolta `Transaction.updates` (offer code riscattati fuori dall'app, Ask to Buy, altro dispositivo, rinnovi, rimborsi), legge `currentEntitlements`, ignora le transazioni non verificate e chiama `EntitlementStore.applyPurchases`. Attenzione: il foglio `.offerCodeRedemption(options:…)` consegna la transazione appena riscattata a `onCompletion` (non a `updates`, che vale per codici riscattati fuori dall'app): va passata a `PurchaseObserver.handle`, e in caso di errore si rilegge comunque con `refresh()` (nel test Xcode su Mac il foglio ha dato `StoreKitInternalError.unknown` a pagamento già avvenuto). Le Impostazioni rileggono gli acquisti a ogni apertura. L'ultimo piano noto resta in `UserDefaults` SOLO come cache, per decidere all'avvio (offline, prima che StoreKit risponda) se accendere iCloud: StoreKit la riscrive a ogni avvio e a ogni cambio. L'override DEBUG vale solo nelle build DEBUG. UI: `StoreView` nativo nel foglio `PlusView`, e nelle Impostazioni «Scopri Billy Plus», «Ho un codice» (`.offerCodeRedemption`), «Ripristina gli acquisti», «Gestisci l'abbonamento» (link al conto Apple). `Billy.storekit` (nella radice del repo, fuori dai sorgenti, prezzi di prova) serve per provare in Xcode: va scelto a mano in Edit Scheme > Run > Options > StoreKit Configuration; i codici di prova si aggiungono nell'editor del file (Offer Codes). Prima dell'uscita: creare i due prodotti in App Store Connect con questi identificatori, i prezzi veri e gli offer code. Non verificato su un dispositivo con acquisti veri. **Stato iCloud fatto** (`ICloudStatus`, riga "Account iCloud" nella sezione dati delle Impostazioni): letto con `CKContainer.accountStatus()` solo quando si aprono le Impostazioni (mai al lancio: il primo avvio non tocca iCloud) e riletto su `.CKAccountChanged`; sempre parole + simbolo, mai solo colore. Se l'utente ha scelto la sincronizzazione ma iCloud non è disponibile, il piè di pagina lo dice e spiega che i dati restano sul dispositivo e si sincronizzano appena possibile. Le anteprime passano uno stato fisso (`SettingsView(iCloudStatus:)`) per non parlare con CloudKit. **Il passo 6a è chiuso**: restano da fare a mano la prova di TestFlight con un offer code vero e la creazione dei prodotti in App Store Connect. Il percorso reale su disco (non in memoria) in modalità locale non è coperto dai test: si verifica avviando l'app.
- **Conseguenze sulla roadmap**: prima (passo 6a) modalità di archiviazione + impostazioni minime + export/import + `Entitlements`; poi si continua con tutto il locale (passi 7, 8 e i grafici); l'invito al conto comune e "chi sono io" (resto del passo 6) vengono dopo, perché sono a pagamento e non verificabili senza due dispositivi con due account iCloud. `HouseholdMaintenance` serve solo con la sincronizzazione attiva.

## Logica chiave (Swift puro, con test unitari)

Test: target `billyTests` (Swift Testing) con l'app `billy` come host (`TEST_HOST`, `BUNDLE_LOADER = $(TEST_HOST)` e dipendenza dal target `billy`; non puntare a mano al `.debug.dylib`). Lo scheme `billy` esegue già i test. I dati di esempio (`PreviewData`, solo DEBUG) stanno in uno store in memoria senza CloudKit; i test sul modello (`PersistenceModelTests`) fanno rispettare i vincoli CloudKit di sopra.

- **Forecast**: funzione pura che, dati saldi, regole ricorrenti e media delle spese variabili per categoria (ultimi 3 mesi), produce il saldo giorno per giorno fino a N mesi. Deterministica e testata.
- **Quanto posso spendere oggi** (frase della Home): vedi "Frase della Home (7d)" al passo 7. È sul ciclo di paga: `(paga del ciclo − speso − ancora da pagare − cuscinetto) / giorni alla prossima paga`. Il numeratore è anche "ti restano ... dello stipendio". Senza entrata con data si ripiega sul saldo liquido fino a fine mese.
- **Posso permettermelo?**: stesso forecast con la spesa in più. Verdetto: verde se il minimo previsto resta sopra il cuscinetto, giallo se lo tocca, rosso se va sotto. Mostra il saldo minimo a 3, 6 e 12 mesi.
- **Esagerazioni**: una categoria entra in osservazione se la spesa nel periodo supera la soglia dell'utente oppure circa 1,8 volte la sua mediana delle ultime 8 settimane. Regole anti-pesantezza:
  - al massimo un suggerimento alla volta sulla Home e pochi a settimana;
  - per ogni categoria si chiede una sola volta per periodo;
  - risposte: "Tienilo d'occhio" crea la regola; "Sto bene così" rimanda al prossimo periodo; "È una settimana speciale" esclude il periodo dalla media.
  - mai giudicare spese essenziali (casa, salute): niente prediche.

## Design system

Principi: energico ma pulito, blocchi grossi in stile widget, poca roba per schermata, Home come frase viva (non una dashboard con i soldi in alto), tono amichevole. Native-first.

### Token

- **Colori semantici** (chiaro / scuro): `bg` #F5F2EC / #0F1117; `card` #FFFFFF / #181B25; `ink` #16151A / #F3F4F8; `muted` #5E5B66 / #A3A8B8; `line` #E6E1D8 / #2B3040. Niente barra flottante: il riferimento ne mostra una a pillola, ma NON va riprodotta (si usa la `TabView` nativa), quindi niente token `pillBg`/`pillFg`.
- **Accento personalizzabile** (`accent`), scelto dall'utente tra preset: viola #4B2FF0 (default), arancio #FF6A2B, rosa #FF3D8B, lime #B6F03C. Deriva sempre `onAccent` calcolando il contrasto WCAG: bianco o #16151A, quello con il rapporto più alto. Mai testo accento su sfondo chiaro senza controllare il contrasto.
- `soft` = accento al 20% (chiaro) / 26% (scuro) sopra lo sfondo, per blocchi secondari.
- Importi: negativi in `ink`, positivi in verde (#0B7A43 chiaro; scegliere una variante leggibile per lo scuro). Mai solo il colore a distinguerli: serve anche il segno.
- **Colori categoria** (tinta dell'icona e dei grafici, uguali in tutta l'app): casa azzurro, cibo verde, trasporti giallo, salute teal, svago corallo, shopping viola chiaro, abbonamenti blu, finanziamenti ambra scuro, altro grigio, entrate verde scuro. Da definire nel codice come `CategoryStyle` con simbolo SF e tinta.
- **Tipografia**: partire con il sistema (SF) con `.fontDesign(.rounded)` per numeri e titoli grossi, SF normale per il testo. Sempre stili di testo con Dynamic Type, mai dimensioni fisse. Numeri con `.monospacedDigit()`. Il prototipo usava Bricolage Grotesque (titoli) e DM Sans (testo): valutare di includerli più avanti, non ora.
- **Forme e spazi**: griglia da 4 pt. Blocchi con angoli molto arrotondati (28-32 pt, `.continuous`), pillole e bottoni completamente tondi. Padding blocco 16-20, spazio tra blocchi 10-14.
- **Movimento**: molle leggere, feedback aptico alla conferma. Rispettare "Riduci movimento".

### Componenti

Per ognuno: scopo e approccio. "Nativo" = componente SwiftUI standard con stile; "custom" = vista nostra, tenuta piccola.

| Componente | Scopo | Approccio |
|---|---|---|
| `ThemeStore` | accento, aspetto (sistema/chiaro/scuro), tono di Billy | `@Observable` in `Environment`, salvato in `UserDefaults`. Si applica una volta sulla root con `.themed(by:)`, che mette anche `.tint(accento)` e `.preferredColorScheme`, così tutti i controlli nativi seguono l'accento |
| `Navigation` | tab su iPhone, barra laterale su iPad/Mac | Nativo, così com'è: `TabView` con `.tabViewStyle(.sidebarAdaptable)`. Nessuna barra o pillola custom, nemmeno in futuro |
| `BlockCard` | contenitore "widget": padding, angoli, fondo `card`/`accent`/`soft` | Custom (`ViewModifier` o container) |
| `LivingSentence` | frase della Home con cifre evidenziate (es. "€ 42") | Custom: `FlowLayout` (un `Layout` che va a capo come un paragrafo) con chip in accento. Riceve UNA stringa localizzabile con le cifre tra `**`, così i traduttori possono riordinare le parole |
| `StatBlock` | etichetta, valore grande, didascalia (Totale, In arrivo) | Custom sopra `BlockCard` |
| `NudgeCard` | messaggio di Billy con due azioni (esagerazioni) | Custom sopra `BlockCard` + `Button` nativi |
| `BillyBubble` | fumetto con avatar "b" nelle conversazioni di Billy | Custom |
| Bottoni | primario / secondario | Nativi, nessuno stile custom: `.borderedProminent` e `.bordered` con `.buttonBorderShape(.capsule)`. Il tint è l'accento dal `ThemeStore` (messo sulla root). Su fondo accento (es. `NudgeCard`) il tint si inverte: `onAccent` |
| Scelte (soglia, periodo) | es. € 100/120/160 a settimana, settimana/mese | `Picker` nativo (segmentato o menu), niente chip custom |
| `GoalProgressBlock` | titolo, barra, didascalia | Nativo: `Gauge` con `.gaugeStyle(.linearCapacity)`, colorato dal tint |
| `AmountText` | formatta centesimi + valuta + segno + colore | Custom piccolo, usato ovunque |
| `CategoryIcon` | quadrato arrotondato con simbolo SF e tinta categoria | Custom piccolo |
| `AuthorBadge` | cerchio con iniziale della persona, per "chi ha fatto cosa" | Custom piccolo |
| `MovementRow` | icona, titolo, conto · autore, importo | Nativo `List` + vista di riga |
| `AccountRow` | puntino colore, nome, tipo, saldo | Nativo `List` |
| `MonthlyBarChart` | barre mensili, mese corrente in accento, linea tratteggiata della media | Nativo Swift Charts (`BarMark`, `RuleMark`) |
| `MonthlyFlowChart` | entrate e spese di ogni mese affiancate, netto nel riepilogo | Nativo Swift Charts (`BarMark` con `.position(by:)`) |
| `CategoryRingChart` | spese del mese per categoria: anello + lista | Nativo Swift Charts (`SectorMark`) + righe con `CategoryIcon` |
| `TrendChart` | andamento della spesa/saldo con proiezione tratteggiata | Nativo Swift Charts (`LineMark`) |
| `AffordVerdictCard` | voce desiderata, prezzo, verdetto, 3/6/12 mesi, curva | Custom sopra `BlockCard` + Swift Charts |
| `QuickAddSheet` (`MovementForm`) | l'unico form per scrivere soldi: inserimento rapido, modifica, ricorrenze (sezione "Ripetizione") | Nativo: sheet con `Form`, importo già a fuoco all'apertura; ⌘N sul Mac. Si apre dal "+" accanto alla barra dei tab, presente in ogni pagina (vedi "Inserimento rapido" sotto). Il selettore segmentato del tipo mostra l'etichetta su Mac (altrimenti non riempie la riga) |
| `Wordmark` | logotipo "billy" con il puntino in accento | Custom piccolo |
| Form e impostazioni | conti, categorie, ricorrenze, esagerazioni, tono | Nativo: `Form`, `Picker`, `Toggle`, `DatePicker` |

Layout adattivo: la Home usa blocchi in colonna su iPhone e una griglia adattiva (`LazyVGrid`) su iPad/Mac, con larghezza massima del contenuto (circa 700 pt) su schermi grandi. Le liste con dettaglio (movimenti) usano un `NavigationStack` con la lista: su iPhone e su Mac il tap fa il push del dettaglio (su Mac la finestra può essere stretta, min 650 pt: un pannello laterale sempre aperto lascerebbe alla lista una striscia, vedi lo screenshot del passo 6a); su iPad in larghezza regular il dettaglio sta a lato nel pannello nativo `.inspector`, e a finestra stretta la size class diventa compact e torna il push da sola. Su Mac le Impostazioni sono la finestra standard (⌘,, scena `Settings`), non una scheda; su iPhone e iPad sono un foglio che si apre dal **pallino utente** (gli avatar in alto nella Home, un solo pulsante con etichetta VoiceOver "Impostazioni"; su Mac lo stesso tocco apre la finestra con `openSettings`), non più un tab; la finestra principale ha larghezza minima in `RootView`. NON usare una `NavigationSplitView` dentro un tab: il tab sta già dentro la sidebar della `TabView` e su Mac le due split view si fondono, spostando il dettaglio a destra della larghezza della lista e gonfiando la sidebar dell'app (vedi gli screenshot del passo 3).

Regole di layout per Mac/iPad, scoperte al passo 3:
- Ogni schermata, colonna o segnaposto prende lo sfondo con `.screenBackground()`: la vista occupa prima TUTTO lo spazio e poi riceve `Palette.bg`. Un `.background(Palette.bg)` diretto su un `ContentUnavailableView` (che si stringe al contenuto) colora solo una striscia e lascia il grigio di sistema intorno, cioè il "doppio sfondo".
- Il pannello laterale del dettaglio ha larghezza esplicita (`inspectorColumnWidth`) e le sue azioni (Modifica, Elimina) sono pulsanti nel contenuto, non nella toolbar: la stessa vista viene mostrata sia in push sia nel pannello. Su Mac il ruolo `destructive` non colora di rosso da solo: `.foregroundStyle(.red)`.
- Nelle righe l'importo non si tronca mai (`fixedSize` + `layoutPriority`): cedono titolo e sottotitolo.
- **Le funzioni importanti non vanno in `.secondaryAction` della toolbar**: su iPhone finiscono nel menu "…", su Mac cadono nel `»` quando la finestra è stretta, e sono solo icone. In toolbar solo l'azione principale (il "+") e i filtri; le entrate a schermate di gestione (Conti, Ricorrenze) sono righe visibili nella lista, con un sottotitolo che dice cosa c'è dentro. Ogni funzione nuova deve avere un punto di accesso che chi apre l'app trova senza cercarlo.
- Non applicare `navigationSplitViewColumnWidth` a una vista dentro un tab: può finire sulla sidebar dell'app.
- **Preferenze nelle Impostazioni, comandi sulla schermata**: ciò che si cambia una volta e poi si dimentica (promemoria, aspetto e accento, tono di Billy, cuscinetto, iCloud, copia di sicurezza, piano) sta nelle Impostazioni, in sezioni: Promemoria, I tuoi dati, Billy Plus, e man mano Aspetto e Billy. Ciò che cambia quello che si sta guardando (filtro per conto, periodo e tipo dei grafici) o riguarda UN elemento preciso (registra in automatico, la fine di una ricorrenza) resta sulla schermata o nel form di quell'elemento. NIENTE ingranaggio o impostazioni per pagina: frammenta. Su Mac, se le sezioni crescono, la finestra ⌘, può diventare a schede (Generale, Notifiche, Dati, Plus).

### Accessibilità

- Contrasto minimo 4,5:1 per il testo, 3:1 per elementi grafici; un colore non è mai l'unica informazione.
- Dynamic Type su tutto, bersagli di tocco almeno 44 pt, etichette VoiceOver sui pulsanti con sola icona.
- I grafici hanno `accessibilityLabel` e descrizione riassuntiva (Swift Charts supporta i grafici audio).
- Verificato nei test (`PaletteContrastTests`, `RGBContrastTests`): `onAccent` ≥ 4,5:1 su tutti e 4 gli accenti; testo secondario su card, soft e accento ≥ 4,5:1 in chiaro e scuro; verde degli importi ≥ 4,5:1 su card.
- Punti noti da ricontrollare: con l'accento lime (#B6F03C) la barra di avanzamento e il puntino del wordmark su sfondo chiaro sono sotto 3:1 (informazione sempre accompagnata dal testo "62%", quindi non solo colore); un `.borderedProminent` fuori da un fondo accento ha l'etichetta bianca di default, che su lime/arancio/rosa non basta: se ne serve uno, impostare l'etichetta a `onAccent`.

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
    Charts/            ChartData (totali mensili, media, storico saldo, tendenza)
    Recurrence/        RecurrenceSchedule (date), RecurrenceBooking (registra/salta)
    Reminders/         ReminderPlanner, ReminderScheduler, ReminderCoordinator, impostazioni
    Forecast/          motore di previsione e "posso permettermelo?"
    Exaggeration/      rilevamento e regole
    Voice/             BillyTone, BillyVoice
  DesignSystem/
    Tokens/            colori, tipografia, forme, CategoryStyle
    Components/        i componenti della tabella
  Features/            Home, Movements, Accounts, Recurrences, Charts, Goals, Afford, Household, Settings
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
- Target OS minimo e bundle id definitivo. Oggi il deployment target è 27.2 (iOS, macOS, visionOS): servono simulatori con runtime 27.x (installato; i test passano su Mac e su iPhone 17). Da decidere se abbassare il target per supportare anche la major precedente.
- Font personalizzati (Bricolage Grotesque / DM Sans) sì o no.
- Collegamento bancario (open banking): fuori dalla v1.
- Come si conclude un invito al conto comune quando l'altra persona non ha ancora l'app (messaggio d'invito, link, schermata di accoglienza).
- Inserimento rapido: fatto con il "+" accanto ai tab. Resta da valutare un'App Intent (passo 9).
- Foto del profilo al posto dell'iniziale: rimandata alla gestione utente. Su iPhone/iPad non esiste un'API pubblica per la foto dell'account Apple (su Mac solo la scheda "Io" dei Contatti, con permesso): l'idea è una foto scelta dall'utente (selettore foto, nessun permesso) con l'iniziale come ripiego, che richiede un campo in più su `Person` (migrazione leggera).
- Barra in basso: la `TabView` nativa è già la barra flottante di vetro (iOS 26+); con "Riduci trasparenze" attivo il vetro diventa a blocchi. Opzione nativa non applicata: `tabBarMinimizeBehavior(.onScrollDown)`.

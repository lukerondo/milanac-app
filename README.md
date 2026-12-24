# MILANAC Pro Club – App

L'app di **MILANAC Pro Club**, un club amatoriale di calcio online, per **Android** e **iOS**,
scritta in **Flutter** con backend **Supabase** (piano gratuito).

- Architettura e roadmap: [`docs/ARCHITETTURA.md`](docs/ARCHITETTURA.md)
- Prompt per video intro, albo d'oro e stemma: [`docs/PROMPT_GRAFICA.md`](docs/PROMPT_GRAFICA.md)
- Sito del club (`sito/`), web app nel browser (`/app/`), pubblicazione su Vercel e modulo di
  candidatura: [`docs/SITO.md`](docs/SITO.md)
- Schema database + permessi: [`supabase/migrations/`](supabase/migrations)

## Stato

| Fase | Contenuto | Stato |
|---|---|---|
| 1 | Scheletro, tema rossonero, Intro, Login social, approvazione utenti, menu laterale, Home notizie | ✅ |
| 2 | Rosa (con approvazione accessi), Regolamento & Storia, contatti social modificabili | ✅ |
| 3 | Presenze con storico (notifiche push nella fase 8) | ✅ |
| 4 | Calendario, Risultati + media (link / foto / clip 15s) | ✅ |
| 5 | Formazione (campo San Siro, 7 moduli, panchina) | ✅ |
| 6 | Notizie automatiche ogni 3 ore (GitHub Actions + Supabase) | ✅ |
| 7 | Albo d'oro: sala trofei 2.5D, scelta stagione, trofei del Direttivo | ✅ |
| 8 | Icona, avvio, notifiche push, privacy, eliminazione account, build firmate | ✅ (configurazione account: `docs/PUBBLICAZIONE.md`) |
| A | Riquadro "Stasera" in Home, formazione pubblicata con notifica personale | ✅ |
| – | Squadre MILANAC e MILANAC FUTURO (assegnate dal Direttivo, una o entrambe) | ✅ |
| B | Carta FUT del giocatore (overall, stile, statistiche del club, condivisione) | ✅ |
| C | Tattiche & Build (video dei creator per ruolo, schemi del Direttivo) | ✅ |
| D | Chat a canali (Main, Presenze automatiche, Fantacalcio, Tattiche) | ✅ |
| E | Tornei (link, classifica facoltativa, partite collegate) | ✅ |
| – | Colonna sonora: musica di sottofondo con muto; di partenza le **canzoni autoprodotte** del club (strumentali suonate da noi), oppure un file scelto dal telefono | ✅ |
| – | Sala Direttivo, Impostazioni (dati e foto della carta), Home "Notizie dal mondo FC" con pannello Stasera | ✅ |
| F | Voti dopo la partita, carta "Uomo partita", Squadra della settimana | ✅ |
| G | Traguardi sbloccabili (badge su profilo e carta) e walkout stile FUT | ✅ |
| – | Restyling: font sportivo, sfondo stadio, card a vetro, transizioni, vibrazioni | ✅ |
| **Nuova app · 1** | Brand della vecchia app (colori, Oswald, stemma), accesso con email e password, registrazione in tre passi (dati, squadra e ruolo con password del Direttivo, volto disegnato), regolamento su pergamena con versioni e accettazione obbligatoria, Impostazioni con volto e account. Via voti, Uomo partita e Top 11. | ✅ |
| **Nuova app · 2** | Home con i riquadri Mondo Proclub (video dei creator proposti dai giocatori e pubblicati dal Direttivo; notizie con avvisi di aggiornamento FC 27 e console) e Presenze (serata di oggi, risposta entro le 18:30). Presenze a calendario con promemoria alle 18:00 e assenze automatiche alle 18:30 (pg_cron), eventi con notifica, canali Generale / MILANAC / MILANAC FUTURO / Tattiche / Comunicazioni / Direttivo, Sala Direttivo con correzioni dopo la scadenza, formazione annunciata in Comunicazioni e PDF con le mini carte. | ✅ |
| **Nuova app · 3** | Chat in stile Telegram (risposte citate, vocali fino a 2 minuti, foto e vocali che scadono dopo 60 giorni, link cliccabili, "Nuovi messaggi"), carte speciali al posto dei voti (nero/oro della settimana assegnata dal Direttivo per reparto con bonus +1…+5, blu elettrico automatica per tripletta o tre partite senza subire gol, annuncio in Comunicazioni, walkout e traguardi dedicati), Rosa con mini carte, ricerca e filtri, Tornei con foto o logo. | ✅ |
| **Nuova app · 4** | Lavagna tattica in Tattiche e schemi: gettoni dei giocatori delle due squadre (dalla formazione), pennello heatmap, frecce continue o tratteggiate, annulla, schemi salvati con immagine esportata; registrazione del replay (voce e mosse sincronizzate, fino a 5 minuti) con anteprima e invio in chat, dove si riproduce nell'app e sparisce dopo 3 giorni. Poi il **pallone**: parte dal dischetto del centrocampo, va al piede di un giocatore (e lo segue), strumento *Pallone* per passaggi a un compagno, palla nello spazio e tiri con il volo del pallone, linee automatiche numerate (continue i passaggi, ondulate le conduzioni, spesse i tiri) da nascondere in *Vista*; campo con dischetti, aree di porta, porte, lunette e bandierine. | ✅ |
| **Nuova app · 5** | Stanza vocale in ogni chat (Agora): cuffie nella barra, *Entra* / *Apri la stanza* con un tocco, microfono e vivavoce, cerchio verde su chi parla, avviso "stanza aperta" a chi è nel canale, chiusura automatica quando esce l'ultimo; minuti del mese nella Sala Direttivo (10.000 gratis). Rifiniture: errori con "Riprova", larghezza massima su tablet. | ✅ |
| **Nuova app · 6** | Review completa e correzioni (sicurezza del database, dati in tempo reale ovunque, "Riprova" e nuovi tentativi quando manca la rete, ora italiana, stanza vocale robusta e attiva anche a schermo spento, chat con paginazione ed eliminazioni per tutti), nuovo design **nero oro** (scuro, chiaro o automatico come il telefono) con Barlow e Oswald, **barra in basso a cinque schede** (Home, Presenze, Partite, Chat, Club) al posto del menu laterale, profilo e impostazioni dalla foto in alto, preferenze delle notifiche, ricerca nei messaggi, nome e cognome visibili solo al Direttivo, avviso dei nuovi ingressi nella Sala Direttivo, APK sotto gli 80 MB. | ✅ |
| **Nuova app · 7** | Poteri del Direttivo: promozioni e retrocessioni con le etichette (tracciate nella Sala Direttivo), eliminazione dell'account di un membro con doppia conferma, iscritti in attesa visibili, foto del profilo da togliere, stanza vocale chiusa per tutti; il club non resta mai senza Direttivo. | ✅ |
| **Nuova app · 8** | Stile Pro Clubs, una novità alla volta: carte vive (riflesso che passa, inclinazione col dito, brillii delle speciali), apertura del pacchetto (bustina da aprire con un tocco o tirandola su, luce dello strappo del colore della carta, San Siro che si accende, fuochi d'artificio, overall che sale punto per punto, vibrazioni a tempo), partita come una diretta TV (tabellone, minuti dei gol, cronaca con il punteggio dopo ogni gol, foto e clip in grande e a tutto schermo; migrazione 0027), animazioni e vibrazioni (la mini carta della Rosa vola fino alla carta grande, caricamenti d'oro al posto delle rotelline, vibrazioni su gol, presenze e conferme, spegnibili da Impostazioni → Aspetto), archetipi e PlayStyle (13 archetipi come in Pro Clubs con icona e descrizione, 30 PlayStyle di cui 2 PlayStyle+ in oro sulla carta; migrazione 0028), formazione in prospettiva (campo inclinato come il menu tattiche di FC, con le mini carte in piedi al posto dei pallini), Match Day in Home (nel giorno della partita la card della serata ha il tabellone con il conto alla rovescia, chi è pronto, la formazione e il codice del party da copiare; migrazione 0029), grafica del risultato da condividere (poster nero oro 4:5 con San Siro, punteggio nel tabellone, marcatori con i minuti e carte della giornata, con anteprima; o il testo), sondaggi in chat (domanda e da 2 a 10 risposte, una o più scelte, barre con le percentuali dopo il voto, voti in tempo reale, chi ha votato, chiusura da chi l'ha creato o dal Direttivo; migrazione 0030), promemoria partita (un'ora prima e dieci minuti prima, con il codice del party, esclusi gli assenti e spegnibili da Impostazioni; il Direttivo chiama la squadra in lobby dal Match Day; migrazione 0031). | ✅ |
| **Nuova app · 9** | Carte FUT fedeli con la foto vera: carta come gli oggetti di FUT (scudo con le tacche, finiture bronzo/argento/oro con i raggi, rossonera 85+, nero/oro e blu elettrico per le speciali), la foto caricata dal giocatore dalla galleria e inquadrata da lui (sposta e allarga) sfumata dentro la carta, sagoma grigia senza foto, sei statistiche FUT in riga scritte dal giocatore o dal Direttivo (VEL TIR PAS DRI DIF FIS, per i portieri TUF PRE RIN RIF VEL PIA; il bonus delle speciali sale anche su quelle; migrazione 0032), mini carte della Rosa nello stesso stile. Via il volto disegnato ovunque: registrazione, Impostazioni, chat, rosa e PDF usano la foto; copia delle foto sul telefono (niente download a ogni avvio). | ✅ |
| – | Palle inattive nella formazione: il Direttivo sceglie tra i titolari chi batte rigori, punizioni e angoli (da sinistra e da destra), chi esce dal campo perde i suoi ruoli; i battitori compaiono nella formazione pubblicata, nell'annuncio in Comunicazioni, nel PDF e nella notifica di chi batte (migrazione 0035). | ✅ |
| – | Lavagna: **palle inattive e fuori possesso**. Schemi pronti dal foglio del modulo (angoli da sinistra e da destra, punizione, rigore, rimessa laterale, rinvio dal fondo, calcio d'inizio, angolo contro) con il pallone sul punto giusto, i giocatori ai loro posti e i battitori della formazione pubblicata, salvati in "Piazzati"; **zone di battuta** numerate (1 primo palo, 2 dischetto, 3 secondo palo, 4 limite, 5 corto) dove con *Pallone* si crossa (linea a puntini); in *Vista* la **linea del fuorigioco** con le bandierine, le **linee di reparto** con i metri tra difesa e centrocampo e le **posizioni per zona** (9 zone: con la palla in una zona salvata i giocatori vanno lì da soli; chi non è del Direttivo sposta solo il pallone e vede dove deve stare). | ✅ |
| **Nuova app · 10** | **Carte da collezione, web app e iscrizioni protette**. Carte nuove: cornici di metallo spazzolato per ogni livello (il colore segue sempre l'overall), targa bassa con nome e statistiche che taglia il giocatore, omino del club (busto grigio con la maglia rossonera) al posto della sagoma; la foto del giocatore viene **ritagliata dallo sfondo** dal workflow *Ritagli* (migrazione 0038) e sfuma nella carta; un tocco **gira la carta** e mostra i sei numeri veri nel club. Cornici e omino stanno in `assets/carte/` e si rigenerano con `tools/carte/genera.sh`. **Web app**: la stessa app nel browser, sotto il sito ufficiale all'indirizzo `/app/` (`docs/SITO.md`), con la **stanza vocale** (la stessa dei telefoni, SDK Web di Agora), i **messaggi vocali** e i replay registrati dal browser, Invio per mandare i messaggi dal computer le **notifiche** anche a pagina chiusa (Web Push con chiavi del club, senza Firebase; migrazione 0039) e il **layout da PC** sugli schermi larghi (menu laterale, chat a due colonne). **Password di iscrizione**: per creare un account serve la password che dà il Direttivo, impostata da Impostazioni → Account (migrazione 0037; finché manca le iscrizioni sono chiuse). | ✅ |
| **Regolamento** | App allineata al regolamento ufficiale: serate dal lunedì al venerdì, 21:30-23:30 (sabato e domenica niente allenamento, promemoria delle 18:00 né assenze automatiche delle 18:30, a meno che il Direttivo non metta una partita in calendario; in Home e in Presenze "Riposo" con la prossima serata), in party 30 minuti prima della partita (promemoria a 30 e a 10 minuti, Match Day aggiornato), ruoli del Direttivo dell'organigramma (Presidente, Fondatore, Capitano, Vice-capitano e i responsabili di Comunicazioni e Marketing, Tecnico/Tattico, Reclutamento, Tornei e Amichevoli, Presenze, IT: stessi poteri per tutti); migrazione 0034. | ✅ |

## Provare l'app subito (modalità demo)

Senza configurare nulla l'app parte in **modalità demo**: niente login, dati di esempio.

```bash
flutter pub get
flutter run            # telefono/emulatore collegato
flutter run -d chrome  # nel browser
```

## Video intro

`assets/video/intro.mp4` è il **walkout della squadra** (20 s, verticale 720×1280, circa 3 MB,
con l'audio: nell'intro si sente, e il pulsante accanto a "Salta" lo spegne e se lo ricorda):
sei striscioni dipinti a mano in
curva (FORZA IMMU!, FABIO UNICO CAPITANO, CHRYS IL MOTORE, MARTIN UNO DI NOI, ZIO FOR
PRESIDENT, VICIO NUMBER ONE), ognuno seguito dal suo giocatore che esce dagli spogliatoi, poi
l'azione che parte da Immu, il gol di Fabio, l'esultanza sotto la curva e il fumo che sfuma nel
nero; sotto, i cori della curva e lo speaker ("Ha segnato il MILANAC!"). Il video l'ha generato
Seedance 2.5 su Leonardo con i prompt di `docs/PROMPT_GRAFICA.md`; gli striscioni erano vuoti.
Le scritte sugli striscioni, la U di IMMU sulla maglia del portiere (l'AI aveva scritto IMMI: la u
è la prima n della scritta capovolta, fotogramma per fotogramma, così carattere e luce sono quelli
del video; gli altri nomi sono quelli generati) e il montaggio sono degli script in
`tools/video/walkout/` (OpenCV + ffmpeg: `striscioni.py`, `nomi.py`, `monta.py`, lanciati da
una cartella con il video in `in/` e i fotogrammi degli shot in `shots/`). La versione per i
social (1080×1920) non sta nel repository. Se il video manca, l'intro resta su sfondo nero.

## Colonna sonora del club

`sito/audio/canzoni_autoprodotte.mp3` sono le **canzoni autoprodotte** del club: strumentali
suonate da noi, un unico mp3 di 36 minuti (80 kbps, circa 22 MB, brani montati uno dopo l'altro).
Sono la musica di sottofondo di partenza (Club → Colonna sonora); chi vuole sceglie invece un
file dal telefono o toglie la musica, e il muto resta sempre in alto. Se il telefono suona già
altro, l'app resta zitta.

Il file sta sul sito e non dentro l'app (APK e IPA crescerebbero di 22 MB, e l'IPA supererebbe i
50 MB di Diawi): il telefono lo scarica solo dopo averlo chiesto ("Vuoi la musica del club?") e poi
lo suona dal file anche senza rete; nella web app si ascolta dall'indirizzo e parte al primo tocco
sulla pagina (i browser non fanno partire l'audio da soli). Per **cambiare le canzoni** basta
sostituire l'mp3 con lo stesso nome e ripubblicare il sito: a ogni apertura l'app confronta il
peso del file sul sito con quello della sua copia, scarica la versione nuova in silenzio e la
suona dall'apertura successiva, senza aggiornare l'app. Il codice è in `lib/features/musica/`
(`club_track.dart` per il download).

## Collegare Supabase (gratis)

1. Crea un progetto su [supabase.com](https://supabase.com) (piano Free, regione Europa).
2. Crea le tabelle: secret `SUPABASE_DB_URL` + workflow **Database** (vedi `docs/SETUP_SUPABASE.md`),
   oppure SQL Editor con i file di `supabase/migrations/` in ordine.
3. **Authentication → URL Configuration** → aggiungi agli *Redirect URLs*:
   `com.milanacproclub.milanac://login-callback`
4. **Authentication → Providers**:
   - **Google** – client OAuth da Google Cloud Console
   - **Azure** (Microsoft/Hotmail/Outlook) – app registrata su Azure con tenant `common`
     (account personali Microsoft abilitati)
   - **Apple** – obbligatorio su iOS (Services ID dal tuo account Apple Developer)
   - **Yahoo** – provider *Custom OIDC* con identificativo `yahoo`, issuer
     `https://api.login.yahoo.com`, client creato su developer.yahoo.com
5. Avvia l'app collegata al progetto (URL e chiave *publishable* sono in `env/prod.json`;
   la chiave publishable è pubblica per design, la sicurezza è data dalle policy RLS):
   ```bash
   flutter run --dart-define-from-file=env/prod.json
   ```
   **Non** inserire mai nel repository la chiave `secret` / `service_role`.
6. Registrati dall'app scegliendo *Faccio parte del Direttivo* con la password del Direttivo
   (impostata nel database: vedi `docs/SETUP_SUPABASE.md`, § 8). Il Regolamento ufficiale 2026
   e la Storia del club arrivano già pubblicati con le migrazioni (`0033`); il Direttivo li
   modifica dalla matita in Club → Regolamento e Storia (nel testo `**testo**` è grassetto).
   Senza nessuna versione pubblicata, il primo del Direttivo che entra scrive e pubblica il
   regolamento d'ingresso.
   Gli altri entrano da soli, completando la registrazione e accettando il regolamento: non c'è
   un'approvazione, ma il Direttivo riceve l'avviso di ogni nuovo ingresso nella chat *Sala
   Direttivo* e può togliere dalla Rosa chi non conosce (Sala Direttivo → Rosa e squadre).
7. **Stanza vocale** (facoltativa): serve un account Agora gratuito; App ID e App Certificate vanno
   nei secret `AGORA_APP_ID` e `AGORA_APP_CERTIFICATE` di GitHub (vedi `docs/SETUP_SUPABASE.md`, § 13).
   Senza, l'app funziona lo stesso e la stanza dice che la voce non è ancora attiva.

## Foto ritagliate

Il workflow **Ritagli** (`.github/workflows/ritagli.yml`) ogni 15 minuti cerca le foto dei membri
ancora senza ritaglio, toglie lo sfondo (`tools/ritaglio_foto/ritaglia.py`, modello open source
`birefnet-portrait`) e salva la figura trasparente accanto alla foto. Usa lo stesso secret
`SUPABASE_SECRET_KEY` delle notizie. Dettagli in `docs/SETUP_SUPABASE.md` (10b).

## Notizie automatiche

Il workflow **Notizie** (`.github/workflows/news.yml`) gira ogni 3 ore: legge le fonti in
`tools/news_fetcher/sources.json`, filtra le notizie pertinenti, salva titolo, breve descrizione
e link nella tabella `news` e cancella quelle più vecchie di 60 giorni.

- Serve il secret **`SUPABASE_SECRET_KEY`** nel repository (vedi `docs/SETUP_SUPABASE.md`).
- Prova manuale: Actions → *Notizie* → *Run workflow* (spunta "Prova senza salvare" per un test).
- Aggiungere/togliere fonti: modifica `sources.json` (RSS o Atom; le fonti che non rispondono vengono saltate).

## Copia dei dati

Il workflow **Copia dei dati** (`.github/workflows/backup.yml`) salva ogni domenica tutte le tabelle
in un file cifrato; il workflow **Ripristino** riporta il database a una di quelle copie.

- Serve il secret **`BACKUP_PASSWORD`**, da conservare anche fuori da GitHub: finché manca non si
  copia niente (vedi `docs/SETUP_SUPABASE.md`, § 9b).

## App per Mac

Versione di prova per Mac (macOS 12 o successivo), ricompilata a ogni modifica di `main`:
scarica `MILANAC.dmg` dalla release
[App per Mac](https://github.com/lukerondo/milanac-app/releases/tag/mac-di-prova).

1. Apri `MILANAC.dmg` e trascina **MILANAC** nella cartella **Applicazioni**.
2. La prima volta: tasto destro (o ctrl-clic) su MILANAC in Applicazioni → **Apri** → **Apri**.
   Il Mac chiede conferma perché l'app non è firmata con un account sviluppatore Apple.
3. Su macOS 15 o successivo, se il Mac la blocca senza il pulsante *Apri*: **Impostazioni di
   Sistema → Privacy e sicurezza** → in fondo alla pagina **Apri comunque**.

Le notifiche push sul Mac per ora non ci sono; le clip highlights si caricano dal telefono.

## App per iPhone

Senza App Store: i membri mandano l'UDID del loro iPhone, che si registra sull'account sviluppatore
Apple; il workflow *iPhone* compila `MILANAC.ipa` firmato per quei telefoni e lo pubblica nella
release [App per iPhone](https://github.com/lukerondo/milanac-app/releases/tag/iphone-di-prova);
caricato su un sito come Diawi dà il link per installarlo da Safari. Tutti i passaggi (UDID,
certificato, profilo Ad Hoc e secret) in [`docs/PUBBLICAZIONE.md`](docs/PUBBLICAZIONE.md).

## Build

- **CI**: ad ogni push GitHub Actions esegue `flutter analyze`, `flutter test` e la prova delle
  migrazioni su un PostgreSQL vuoto con i controlli di sicurezza (`tools/db/test/run.sh`).
- **Database**: il workflow *Database* applica le nuove migrazioni solo se quella prova passa.
- **Funzioni**: il workflow *Funzioni* pubblica la funzione Supabase `notify` (notifiche personali).
- **APK**: Actions → *CI* → *Run workflow* → scarica l'artifact `milanac-apk` (usa `env/prod.json`).
  `MILANAC-arm64.apk` (circa 70 MB) è quello da installare sui telefoni; `MILANAC.apk` contiene
  anche i processori a 32 bit. Le estensioni facoltative di Agora (video, volto, audio AI...)
  restano fuori dal pacchetto: la stanza vocale è solo audio.
- **Rilascio Android (.aab firmato)**: Actions → *Rilascio Android*.
- **iOS**: workflow *iPhone* (`.github/workflows/iphone.yml`) → `MILANAC.ipa` ad hoc, circa 32 MB
  (o non firmato senza i secret di firma), nella release *App per iPhone*. Come per l'APK le
  estensioni di Agora restano fuori (`tools/ios/senza_estensioni_agora.py`). Per TestFlight c'è
  Codemagic (`codemagic.yaml`).
- **Mac**: workflow *Mac* (`.github/workflows/mac.yml`) → `MILANAC.dmg` firmato ad-hoc, come
  artifact `milanac-mac` e (da `main` o a mano) nella release *App per Mac*.
- Guida completa per gli store: [`docs/PUBBLICAZIONE.md`](docs/PUBBLICAZIONE.md).

Identificativo app: `com.milanacproclub.milanac`

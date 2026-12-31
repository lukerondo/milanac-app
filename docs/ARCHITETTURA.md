# MILANAC Pro Club – Architettura dell'app

L'app di **MILANAC Pro Club**, un club amatoriale di calcio online.
Obiettivi: **zero costi di gestione**, durata nel tempo, pubblicazione su **Google Play** e **App Store**
con un unico codice.

## 1. Stack

| Livello | Tecnologia | Costo |
|---|---|---|
| App Android + iOS (+ sito web) | **Flutter** (Dart) | 0 € |
| Database, login, file, permessi | **Supabase** (piano Free) | 0 € |
| Raccolta notizie | **GitHub Actions** (job programmato ogni 3h) | 0 € |
| Notifiche push | **Firebase Cloud Messaging** (solo FCM) | 0 € |
| Sito e app nel browser | `sito/` e Flutter Web su **Vercel** (progetto `milanacproclub`), pubblicati a mano a ogni versione | 0 € |
| Build iOS | GitHub Actions macOS: link diretto (`iphone.yml`) e TestFlight (`testflight.yml`) | 0 € |
| App per Mac (di prova) | Flutter macOS, `.dmg` firmato ad-hoc dal workflow **Mac** (release `mac-di-prova`); niente notifiche push | 0 € |
| Account store | Google Play + Apple Developer | già pagati |

### Pacchetti Flutter principali
- `supabase_flutter` – database, auth, storage, realtime
- `flutter_riverpod` – gestione stato · `go_router` – navigazione
- `video_player` – intro e clip highlights · `youtube_player_iframe` – video da link
- `image_picker`, `video_compress`, `video_trimmer` – caricamento media (taglio a 15s)
- `table_calendar` – calendario · `url_launcher` – apertura notizie/social
- `firebase_messaging` – notifiche push

## 2. Login (Supabase Auth)

| Provider | Come | Note |
|---|---|---|
| Google | provider nativo Supabase | |
| Microsoft (Hotmail/Outlook/Live) | provider nativo "Azure" (tenant `common`) | |
| Yahoo | **provider OIDC personalizzato** (`https://api.login.yahoo.com`) | supportato da Supabase come custom OIDC |
| **Apple** | provider nativo Supabase | **obbligatorio su iOS** (regola App Store 4.8: se offri login social devi offrire anche "Accedi con Apple") |

| **Email e password** | Supabase Auth (email confermata con link; password dimenticata via email) | serve un servizio SMTP (vedi `docs/SETUP_SUPABASE.md`) |

### Registrazione (nuova app)

Dopo il primo accesso il percorso d'ingresso è: i dati essenziali, la foto, il proprio giocatore,
il regolamento e, appena dentro, il **walkout** con la propria carta. I tre passi li salva la
funzione `complete_registration`; la carta che si compone resta in vista a tutti e tre (sopra ai
campi, una fascia stretta con la tastiera aperta, ferma a sinistra sugli schermi larghi):

1. **I tuoi dati**: solo l'essenziale. Nome, cognome e anno di nascita (li vedono solo
   l'interessato e il Direttivo: stanno nella tabella riservata `profile_private`) e, per chi
   non l'ha data creando l'account, la password di iscrizione al club.
2. **La tua foto** (facoltativa, si può caricare dopo): una foto vera dalla galleria, inquadrata
   nel riquadro 4:5 della carta (sposta e allarga con due dita), salvata come JPEG 720×900 in
   `avatars/<id>/foto_<ms>.jpg` (`profiles.avatar_path`) e caricata subito, prima della fine
   della registrazione. È l'unica immagine del membro nell'app: carta, rosa, chat, walkout e
   PDF; senza foto l'**omino del club**. Il volto disegnato non c'è più (la colonna `face` e il
   parametro `p_face`, sempre null, restano per le app vecchie).
3. **Il tuo giocatore**: **nome sulla carta** (è il nome mostrato in
   tutta l'app: `display_name`), **overall**, ruolo in campo, numero, **stile di gioco** (un
   archetipo, facoltativo: `play_style`), squadra (MILANAC o MILANAC FUTURO, entrambe solo per
   il Direttivo), piattaforma e motto. "Direttivo" richiede la **password del club** (solo
   l'hash bcrypt sta in `app_config`, si cambia dall'app con `set_direttivo_password`) e almeno
   un ruolo dell'organigramma del regolamento (Presidente, Fondatore, Capitano, Vice-capitano,
   Resp. Comunicazioni e Marketing, Resp. Tecnico/Tattico, Resp. Reclutamento, Resp. Tornei e
   Amichevoli, Resp. Presenze, Resp. IT; migrazione `0034`).

**L'overall lo dichiara chi entra** (migrazione `0042`): è quello del suo giocatore in Pro Clubs,
da 40 a 99 come sulla carta, e parte da 75. Vale solo qui: `complete_registration` lo accetta
finché il profilo è `pending`, poi lo cambia soltanto il Direttivo (trigger
`prevent_self_role_change`), che lo legge nell'avviso del nuovo ingresso e lo corregge dalla
carta. I parametri `p_overall` e `p_play_style` sono facoltativi: le app già installate non li
mandano e per loro resta tutto com'era (overall 60, nessuno stile).

**Termini, privacy e età** (migrazione `0052`): prima di iscriversi si spunta "Ho almeno 14 anni,
accetto i Termini d'uso e ho letto la Privacy" (al passo 1 per chi entra con Google, Apple, …).
Versione e data restano in `terms_consents`: quando cambia `assets/legal/termini.md` si alza
`termsVersion` (`lib/core/auth/terms.dart`). Le app vecchie non la mandano (`p_terms_version` è
facoltativo). Il server rifiuta chi non ha 14 anni, senza toccare chi è già dentro. `/termini` e
`/privacy` si aprono anche senza essere entrati.

Il profilo resta `pending` finché non si **accetta il regolamento** (`accept_rules`) e finché
**il Direttivo non lo accetta** (migrazioni `0044` e `0052`: anche chi chiede il Direttivo).
Accettando il regolamento si chiede di entrare (`entry_requested_at`): nella Sala Direttivo
arriva il messaggio "Richiesta d'ingresso" (con la notifica, che apre `/direttivo/rosa`), la riga
"Richieste d'ingresso" tra le cose da fare e, in Rosa e squadre, i pulsanti **Accetta**
(`approve_member`, con la notifica `member_approved` a chi aspettava) e **Rifiuta** (elimina
l'account con `delete_member_account`). Chi chiede il Direttivo si può anche **accettare come
giocatore** (`approve_as_player`: via i ruoli, una squadra sola). Entra subito solo chi arriva
quando nel club non c'è nessun Direttivo attivo.

Intanto chi aspetta vede `/attesa` (`PendingPage`), che si sblocca da sola in tempo reale e fa
partire il walkout. Può farsi avvisare: nel browser con le notifiche, sul telefono con un
promemoria per il giorno dopo alle 19. Il rifiuto elimina l'account e il tempo reale non lo dice:
l'app si ricorda la richiesta sul telefono (`richiesta_ingresso`) e scrive "La tua richiesta non è
stata accettata" solo se il server conferma che l'account non c'è più (`account_exists`).
"Elimina il mio account" (`lib/features/auth/delete_account.dart`) si raggiunge da Impostazioni,
iscrizione, regolamento e attesa.

Il Direttivo spegne e riaccende l'approvazione da Impostazioni → Account
(`set_signup_approval`; accesa di serie). Ogni nuovo ingresso compare nella Sala Direttivo
(messaggio con nome, ruolo, squadra, overall dichiarato e chi l'ha accettato) e il Direttivo può
sempre togliere dalla Rosa chi non conosce (`active = false`).

**Il walkout è l'ultimo passo.** Accettato il regolamento parte l'ingresso (`entranceProvider`,
in `lib/features/walkout/celebrations.dart`): la Home resta coperta ("Prepariamo la tua carta")
finché la rosa non ha portato la carta di chi è entrato, poi il pacchetto si apre e solo dopo si
vede la Home. Se i dati non arrivano entro 8 secondi la copertura se ne va e il walkout parte
appena arrivano. Si vede una volta sola per telefono; i walkout per l'overall che sale e per le
carte speciali restano com'erano.

## 3. Ruoli e permessi

- **Direttivo**: crea/modifica rosa, formazione, calendario, risultati e media, albo d'oro,
  regolamento (bozza + pubblicazione) e storia, contatti social; assegna l'**overall** delle carte.
  Tutti i membri del Direttivo hanno gli stessi poteri, anche gli uni sugli altri (migrazione
  `0026`), dalla scheda del membro (Sala Direttivo → Rosa e squadre, o "Dati del membro" sulla
  sua carta):
  - **promuove** un giocatore nel Direttivo con i ruoli dell'organigramma (Presidente,
    Fondatore, Capitano, Vice-capitano e i responsabili: sono solo etichette, i poteri sono
    gli stessi) o lo **retrocede** (i ruoli si azzerano); promozioni e retrocessioni
    compaiono nella Sala Direttivo con chi le ha decise;
  - **elimina definitivamente l'account** di un altro membro (`delete_member_account`, doppia
    conferma), anche di chi si è registrato ma non è mai entrato ("In attesa di entrare");
  - **toglie la foto del profilo** di un membro e **chiude una stanza vocale** per tutti
    (`close_voice_room`);
  - elimina i messaggi di chiunque, corregge le presenze di tutti, pubblica o toglie i video.

  Il club non resta mai senza Direttivo: il database rifiuta la retrocessione, la rimozione o
  l'eliminazione dell'account dell'ultimo membro attivo (trigger `direttivo_guard` e controllo
  in `delete_my_account`).

  **Cancellare un account cancella davvero** (`erase_account`, migrazione `0053`), il proprio
  (`delete_my_account`, anche da sospesi, in attesa o con l'iscrizione a metà) come quello di un
  altro: profilo, foto, presenze, carte speciali, i messaggi scritti in chat con i loro file e i
  messaggi automatici su quella persona. Questi si riconoscono da `meta.member`: chi aggiunge un
  messaggio automatico con il nome di qualcuno deve metterlo. Restano i contenuti del club, senza
  autore; nella Sala Direttivo resta chi l'ha deciso, non il nome di chi se n'è andato. Conferma
  nell'app, privacy e `sito/elimina-account.html` dicono le stesse cose. Ogni notte alle 3:05 il
  lavoro `pulizia-notturna` cancella le iscrizioni ferme a metà da 30 giorni e mette in coda i file
  delle persone che nessuno usa più.
- **Giocatore**: legge tutto, gestisce **solo le proprie** presenze, i propri dati e il proprio
  foto, la propria carta (ruolo, numero, stile, statistiche FUT, piattaforma, non l'overall),
  scrive in chat e
  aggiunge link. Non può cambiarsi ruolo, squadra, stato, overall o data d'ingresso (trigger).
- **Squadre**: MILANAC e MILANAC FUTURO; i giocatori stanno in una sola squadra, chi è del
  Direttivo può stare in entrambe.
- **Registrazione in corso** (`pending`): vede solo i passi della registrazione e il regolamento.
- **Sospeso** (`active = false`): vede solo la pagina "account non attivo".

I permessi sono applicati nel database con **Row Level Security** (non solo nell'interfaccia).

### Regolamento con versioni

Gli articoli vivono in una **bozza** (`rules_articles`, solo Direttivo). "Pubblica" crea una riga in
`rules_versions` con la fotografia degli articoli e manda la notifica `rules`. Ogni profilo
ricorda la versione accettata (`rules_accepted_version`): se non è l'ultima, l'app mostra il
regolamento e lascia accettare solo dopo essere arrivati in fondo e dopo 2 minuti (non mostrati).
Finché non esiste **nessuna versione pubblicata** nessuno resta bloccato: chi ha completato la
registrazione entra con `enter_club()` (prende il ruolo richiesto, senza versione accettata); il
primo del Direttivo che entra trova l'editor del regolamento d'ingresso con la spiegazione
(`/regolamento/scrivi`; "Più tardi" lo rimanda e lascia il promemoria nella Sala Direttivo).
Chi pubblica una versione risulta averla già accettata; tutti gli altri la leggono e la
accettano al primo accesso successivo.

Il testo degli articoli è semplice: righe e paragrafi (riga vuota) restano come scritti,
`**testo**` è grassetto (sulla stessa riga; un `**` spaiato resta com'è, l'editor lo ricorda
sotto il campo) e un articolo in cui ogni riga è `ETICHETTA: valore` diventa un elenco.
L'articolo intitolato **Organigramma** si vede anche sotto la Storia (pagina `storia` di
`pages`, senza versioni). Il **Regolamento ufficiale 2026** è arrivato con la migrazione
`0033`: sette articoli (presentazione, organigramma, articoli 1-5 con i titoli del documento)
al posto della bozza, pubblicati come nuova versione da riaccettare (notifica `rules`,
`published_by` vuoto) e i cenni storici del documento nella Storia; gli stessi testi stanno in
`lib/features/regolamento/regolamento_2026.dart` per la demo (un test li confronta).

## 4. Sezioni dell'app

1. **Intro** – video MP4 incluso nell'app (il walkout della squadra, 20 s: striscioni in curva
   con gli slogan dei giocatori, uscita dagli spogliatoi, gol di Fabio ed esultanza; generato
   con Seedance e montato con `tools/video/walkout/`) con i cori e lo speaker, barra di
   caricamento + stemma sovrapposti, "Salta" in alto e accanto il pulsante dell'audio (spento
   resta spento, salvato sul telefono; nel browser parte senza audio).
   Se il telefono suona già altro, o ha la suoneria spenta (Android), parte muta e non ferma
   niente (`core/phone_audio.dart`). Aprendo l'app da una notifica si salta da sola; in
   Impostazioni → *Intro del club* si sceglie "Sempre", "Una volta al giorno" o "Mai".
   Durante il video l'app carica sessione e dati. Tap per saltare: l'audio si zittisce.
2. **Home** – due riquadri. **Mondo Proclub**: ultimo video dei creator, avviso di
   aggiornamento FC 27 e della propria console, scorciatoie a video e notizie. Nei due giorni
   dopo l'assegnazione c'è anche la striscia **Carte della settimana**
   (`carte/week_strip.dart`), con la propria per prima; poi le carte restano solo nel Club.
   **Presenze**: la serata di oggi della propria squadra (allenamento delle 21:30 o l'evento
   del Direttivo), risposta con i tre pulsanti fino alle 18:30 ("Chiude tra 2 ore" nelle ultime
   tre), "Siamo in 14" con le maglie e i volti di chi c'è. Le serate sono dal
   **lunedì al venerdì, 21:30-23:30** (regolamento): sabato e domenica, senza un evento in
   calendario, la card dice "Riposo" e fa già rispondere per la prossima. Nel giorno di una
   partita diventa il **Match Day**: tabellone con lo stemma contro l'avversario e il conto
   alla rovescia al calcio d'inizio (poi "in corso" e il fischio finale), chi è pronto con i
   volti, lo stato della formazione e il codice del party da copiare (lo scrive il
   Direttivo), a che ora si entra in **party** (trenta minuti prima, come da regolamento) e
   in lobby (dieci minuti prima; si parla di "promemoria" solo dove qualcosa suona davvero,
   o "spenti" con il link alle impostazioni) e, per il Direttivo, *Chiama* la squadra in
   lobby, con il messaggio pronto da mandare anche nel gruppo; la partita di stasera non si
   ripete in "Prossima partita". Venti minuti dopo il calcio d'inizio il Direttivo trova
   *Inserisci il risultato* (la stessa riga sta in "Da fare oggi" della Sala Direttivo finché
   manca, per una settimana); scritto, il tabellone mostra a tutti il punteggio finale.
3. **Barra in basso a cinque schede** (sempre visibile, ognuna ricorda dove eri rimasto):
   - *Home* · *Presenze* · *Partite* (Calendario, Risultati, Tornei; da qui Formazione e
     dettaglio partita) · *Chat* (con i non letti sull'icona) · *Club* (Rosa, Carte speciali,
     Tattiche, Mondo Proclub, Albo d'oro, Regolamento e Storia, Colonna sonora, Tornei, Sala
     Direttivo per chi ne fa parte, contatti social modificabili dal Direttivo)
   - in alto a destra la propria foto: profilo con la carta, i traguardi e le Impostazioni
     (dati, foto, notifiche, aspetto scuro/chiaro/automatico come il telefono, vibrazioni,
     account);
   - animazioni: dalla Rosa la mini carta vola fino alla carta grande; i caricamenti sono
     d'oro (arco che gira con il pallone, barra che scorre); vibrazioni su tocchi, gol e
     vittorie, risposte alle presenze e conferme, tutte da `core/haptics.dart` e spegnibili;
   - i vecchi indirizzi delle notifiche (/calendario, /risultati, /tornei, /carta) portano
     alla nuova posizione; una sottosezione aperta da notifica torna indietro alla sua scheda.
     Una notifica toccata chiude prima quello che sta sopra (`core/push/open_route.dart`:
     un modulo con modifiche non salvate chiede, un salvataggio in corso resta, con "Apri"
     per dopo); davanti a una porta (intro, accesso, regolamento) o ad app chiusa la sezione
     aspetta in `pendingRouteProvider`.
3b. **Mondo Proclub** – scheda *Video*: i video dei creator pubblicati dal Direttivo,
   filtrabili per ruolo; i giocatori ne propongono (notifica al Direttivo, che pubblica o
   scarta; notifica a chi ha proposto). Scheda *Notizie*: card con fonte, data, titolo,
   descrizione breve e "Leggi la notizia"; filtri *Aggiornamenti FC 27*, *Console*, *Tornei*,
   *Pro Clubs*, *Ultimate Team*; avviso in evidenza per un nuovo Title Update o un
   aggiornamento della console.
4. **Rosa completa** – vista predefinita a **vetrina** (`rosa_header.dart`): in alto la
   valutazione della squadra (la media degli overall come si leggono sulle carte, bonus delle
   speciali compreso; chi non è valutato non conta) e quella di ogni reparto, che si tocca per
   vedere solo i suoi; sotto le **mini carte** FUT (foto o sagoma, overall, ruolo, nome) divise
   per reparto, le più forti prima, disegnate solo quando arrivano in vista. Oppure elenco
   (foto, gamertag, ruolo nel club, ruolo in campo, numero, data di ingresso). Squadre e
   ricerca (nome, cognome o gamertag) restano in alto mentre si scorre. Un tocco apre la carta
   del giocatore.
5. **Formazione** – campo in prospettiva come il menu tattiche di FC (disegnato in Flutter:
   erba a strisce, linee proiettate, la porta avversaria lontana), scelta modulo (4-3-3,
   4-2-3-1, 3-5-2…), 11 mini carte in piedi (overall, ruolo, foto, colori della carta
   speciale), più piccole in fondo: il Direttivo tocca una carta e assegna il giocatore.
   Sotto il campo le **palle inattive** (come vuole il regolamento, le decide lo staff
   tecnico): rigori, punizioni, angoli da sinistra e da destra, un titolare per ruolo (lo
   stesso può batterne più d'uno, ogni ruolo è facoltativo). Si sceglie tra i titolari
   (numero e nome); chi esce dal campo perde i suoi ruoli, che tornano "da scegliere",
   quindi non si pubblica mai un battitore in panchina. I giocatori vedono i ruoli
   assegnati sotto la formazione pubblicata.
   In cima una striscia risponde a "gioco io?" (`lineup_news.dart`): "Sei titolare · CDC" con
   la propria carta, evidenziata anche in campo con "TU", oppure "Stasera non sei tra i
   titolari"; da quando la formazione esce la stessa striscia è nella Home, sopra la serata.
   Toccando un giocatore, in campo o in panchina, si apre la sua carta. Vale solo la
   formazione pubblicata **oggi**: una di prima è in grigio, senza panchina, sotto "Quella di
   stasera non è ancora uscita" e "Ultima: 24 dicembre" (o "Stasera non si gioca", senza
   serata o con il club in pausa).
   Nell'editor, se la squadra stasera gioca, si vede **chi c'è** (`team_tonight.dart`): nel
   foglio "Chi gioca" prima chi c'è (in ritardo con l'ora), poi chi non ha risposto (anche se
   alle 18:30 è diventato assente da solo) e gli assenti; sulle carte in campo bordo ed
   etichetta del loro stato; sotto il campo i conteggi, che aprono le presenze di stasera.
   Prima di pubblicare l'app dice i nomi dei titolari assenti o senza risposta. Le modifiche
   non ancora lette dal server restano sul telefono (una bozza per squadra) finché una
   lettura riuscita non le sostituisce.
6. **Calendario** – questa settimana e più avanti, solo ciò che cambia rispetto agli
   allenamenti; la prossima partita è una locandina con gli stemmi, sotto ci sono gli ultimi
   risultati. Tipi evento: *Partita torneo*, *Amichevole*, *Allenamento*, *Riunione*, *Altro*.
   Solo il Direttivo crea eventi (notifica alla squadra o a tutti). Nel modulo la squadra si
   sceglie sempre (nessuna è scelta prima) e per le partite Avversario, Torneo e Giornata
   compongono il titolo, "FVPA Serie B – 3ª giornata vs Real Prova" (`match_title.dart`):
   l'app e il server leggono l'avversario da lì. *Duplica* apre un evento nuovo già compilato
   da uno che c'è. Se una partita si sposta o si annulla la squadra riceve un avviso.
7. **Risultati** – bilancio, ultime cinque partite (esito e scudetto dell'avversario) ed
   elenco, con i filtri per squadra e tipo. **I numeri della stagione** (`season_table.dart`,
   da luglio come l'Albo d'oro, stessi filtri): marcatori, porte inviolate del portiere scritto
   nella partita e carte speciali; podio, primi dieci e la propria riga. Ogni partita ha
   torneo/amichevole, avversario, punteggio, marcatori e, se il Direttivo li scrive, i minuti
   dei gol. Il modulo aperto da una partita del calendario è già compilato; i marcatori si
   scelgono dai nomi della rosa (`matches.scorer_ids`), con un avviso se i gol non tornano con
   il punteggio o un nome non è di nessuno; salvato, si apre la grafica da condividere.
   La pagina della partita è come una diretta TV:
   tabellone con le caselle del punteggio e i marcatori con i minuti sotto ogni squadra,
   cronaca dal calcio d'inizio al fischio finale (linea del tempo, gol con la foto del
   marcatore e il punteggio dopo ogni gol), foto, clip e video di YouTube in grande da
   scorrere, che si aprono a tutto schermo una dopo l'altra. Dal tasto di condivisione si
   apre l'anteprima della **grafica del risultato** (poster 1080×1350 nero oro con San Siro,
   punteggio nel tabellone, marcatori con i minuti, esito, carte della giornata e nota) da
   condividere come immagine, oppure il risultato come testo.
   Per ogni partita il Direttivo allega media in **due modi**:
   - **Link** (YouTube, Twitch, Instagram, TikTok…) → riprodotto/aperto nell'app
   - **Clip caricata**: video **max 15 secondi** (tagliato nell'app) o foto, compressi prima dell'upload
8. **Albo d'oro** – stagioni a schede (es. 2025/26, 2026/27), targa con il numero di trofei e
   i trofei caricati dal Direttivo (foto o disegno) in piedi sui ripiani, lo stesso mobile
   della bacheca delle carte (`shared/shelf.dart`); tocco su un trofeo → dettaglio
   (competizione, data, finale, foto). Una stagione senza trofei mostra le sagome di quelli
   da vincere e, al Direttivo, il pulsante per aggiungere il primo.
9. **Regolamento & Storia** – una pagina con due schede, testo formattato modificabile dal Direttivo
   (grassetto con `**testo**`, organigramma a elenco anche sotto la Storia).
10. **Presenze** – settimana a colpo d'occhio (e mese intero): oggi in oro, sotto ogni giorno la
    propria risposta e un puntino per gli eventi. Per il
    giorno scelto: la serata della squadra, la propria risposta (*Presente* e *Assente* si
    salvano al tocco, per l'assenza poi "Annulla" e il motivo facoltativo · *In ritardo* apre un
    foglio con l'ora e il motivo obbligatorio, da toccare), "SIAMO IN 14" con undici maglie che si
    riempiono (festa una volta per sera quando si è in undici, o al completo se la squadra è più
    piccola) e gli elenchi (presenti, in ritardo, senza risposta, assenti). Le risposte chiudono
    alle **18:30** (in anticipo si risponde per i prossimi 62 giorni); alle 18:00 promemoria a chi
    non ha risposto e alle 18:20 l'ultima chiamata; alle 18:30 chi non ha risposto diventa "assente, non ha risposto"
    (in grigio, conta come assenza). Dopo, chi aveva detto di esserci può avvisare fino alle
    23:30 che non viene più, o che arriva più tardi (messaggio in *Sala Direttivo*, una volta per
    sera); tutto il resto lo corregge solo il Direttivo, e resta registrato.
    Sabato e domenica non c'è la serata (giorno più chiaro, "Riposo", niente risposte,
    promemoria né assenze), a meno che il Direttivo non metta un evento in calendario:
    allora vale come le altre sere per chi gioca nella squadra dell'evento.
    Scheda *Statistiche*: percentuale, puntuali, ritardi e assenze per giocatore (contano
    solo le serate con una risposta).

11. **Riquadro Presenze in Home** – la serata di oggi con la risposta rapida (vedi Home).
12. **Formazione pubblicata** – una formazione per squadra; resta in bozza finché il Direttivo non
    la pubblica, poi ogni giocatore della squadra riceve la notifica personale (titolare con
    ruolo o no; a chi batte anche "batti rigori e punizioni", se c'è posto; niente a chi non
    gioca ed è assente), l'annuncio compare in *Comunicazioni* (con la riga "Palle inattive:
    rigori Rossi · punizioni Bianchi · angoli sx Verdi, dx Neri"; gli assenti non sono in
    panchina) e chiunque può scaricare il **PDF con le
    mini carte** (campo, foto, nome, ruolo, overall, panchina, palle inattive). Per altre
    sezioni (gli schemi da palla inattiva della lavagna) `publishedSetPiecesProvider(squadra)`
    dà i battitori dell'ultima formazione pubblicata: `Map<SetPiece, String>` (ruolo → id del
    giocatore, sempre un titolare).
13. **Carta FUT** – "La mia carta" e carte in Rosa disegnate come gli oggetti di FUT (FC 24–26):
    scudo con le tacche in alto, overall e ruolo a sinistra con i PlayStyle+, la **foto caricata
    dal giocatore** sfumata dentro la carta (senza foto la sagoma grigia; sulla propria carta
    l'invito "Carica la tua foto"), nome, le **sei statistiche FUT** in riga (VEL TIR PAS DRI
    DIF FIS; per i portieri TUF PRE RIN RIF VEL PIA) scritte dal giocatore o dal Direttivo
    (`profiles.fut_stats`, migrazione 0032), bandiera e stemma. Finché non ne ha scritta
    nessuna, al posto di sei trattini ci sono l'archetipo, il motto o la squadra, e la Home e
    il profilo invitano a *Completa la carta* (caselle vuote da copiare dal proprio Pro).
    Finiture metalliche per livello (bronzo, argento, oro con i raggi; rossonera 85+ a righe
    strette; grigia senza overall), condivisione come immagine. Nel profilo la carta sta sul
    **palco** (`shared/stage.dart`) e sotto ci sono le statistiche del club: tre anelli per
    presenze, puntualità e vittorie (senza dati un trattino, non 0%), poi serate, gol e mesi
    nel club.
    Seguono i traguardi e i **trofei con il club** (`won_trophies.dart`: quelli della squadra
    con una data da quando il giocatore è entrato; medaglie e stelle sono premi di uno solo e
    restano nell'Albo d'oro). Se il giocatore ha una
    carta speciale in corso, la carta mostrata è quella (nero/oro come la TOTW, blu elettrico
    a schegge; il bonus sale su overall e statistiche) ovunque: carta, Rosa, mini carte del
    PDF, anello sulla foto in chat.
    Archetipo (uno dei 13 come in Pro Clubs, con icona e descrizione, o uno stile scritto a
    mano) e PlayStyle (fino a 6, di cui 2 PlayStyle+ nei rombi d'oro sulla carta), scelti dal
    giocatore o dal Direttivo e mostrati sotto la carta.
14. **Tattiche & Build** – schemi del club con immagine e spiegazione (Direttivo) e la
    **lavagna tattica**: campo con i gettoni dei giocatori (dalla formazione della squadra,
    con numero e nome sulla carta; anche avversari e gettoni vuoti), pennello *Fuoco* (la
    heatmap gialla e rossa si accumula dove si insiste), *Freccia* (trascina; doppio tocco
    per le tratteggiate, che si vedono dall'icona: le frecce dei movimenti sono oro con la
    punta aperta, le linee della palla bianche), *Annulla*, *Pulisci* (il pallone torna a
    centrocampo), nuova lavagna da un modulo. La pressione lunga c'è solo con *Gettoni*
    (toglie il gettone; sul pallone ne apre le opzioni): con gli altri strumenti un dito
    fermo prima di muoversi trascina lo stesso. Il **pallone** parte dal dischetto del
    centrocampo (gli schemi salvati prima non ce l'hanno: lo si mette con *Pallone* o da
    "Aggiungi un gettone"); lasciato su un gettone gli va al piede e lo segue. Con *Pallone*:
    tocco su un compagno = passaggio (il pallone vola in mezzo secondo), sull'erba = palla
    nello spazio, sulla porta = tiro; trascinandolo lo si sposta; toccando di nuovo
    *Pallone* (o, con *Gettoni*, tenendo premuto il pallone) lo si rimette a centrocampo, si
    cancellano le sue linee o lo si toglie. Ogni passaggio, conduzione (chi ha la palla
    trascinato con *Gettoni*) e tiro lascia una linea numerata (continua, ondulata, spessa;
    le ultime 30): le linee si fermano prima dei gettoni e dei cognomi di chi passa e di chi
    riceve, quelle troppo corte restano un tratto minimo, e i numeri (come quelli delle zone
    di battuta, quadrati) si disegnano sopra tutto, sulla linea o accanto, dove non coprono
    gettoni, cognomi o pallone (`BoardPainter.badges`). *Vista* (l'occhio nella barra sotto
    il titolo) è un menu piccolo appeso all'occhio: ogni riga accende o spegne un disegno, il
    menu si chiude e il campo cambia subito; gli interruttori si salvano con lo schema e
    finiscono nel replay. Il campo ha dischetti, aree di porta, porte, lunette e bandierine,
    ricavati dall'area di rigore.
    **Palle inattive** (`set_pieces.dart`): nel foglio "Nuova lavagna dal modulo" gli schemi
    pronti (angolo da sinistra e da destra, punizione a 25 metri da spostare, rigore,
    rimessa laterale, rinvio dal fondo, calcio d'inizio, angolo contro dalla nostra
    bandierina) mettono il pallone sul punto giusto e gli undici della formazione (quella
    pubblicata, se c'è) ai posti della situazione, scelti per ruolo; chi batte viene da
    `publishedSetPiecesProvider` (angoli, punizioni, rigori). Come un cambio di modulo si
    annullano e finiscono nel replay; il modulo diventa "Piazzati" (preselezionato al
    salvataggio) e lo schema ricorda la palla inattiva (`piece`). Gli schemi sono disegnati
    per lo schermo del telefono: nessun gettone ne tocca un altro, nessun cognome finisce su
    un gettone o su un altro cognome, il portiere sta sopra 0,94 (il nome resta nella
    lavagna) e chi attacca le zone parte appena fuori da loro, così si vedono (un test lo
    controlla per ogni schema con undici cognomi lunghi). Le **zone di battuta**
    (`board_overlays.dart`: 1 primo palo, 2 dischetto, 3 secondo palo, 4 limite dell'area,
    5 corto) stanno nell'area dove si batte, con il primo palo dal lato del pallone; si
    accendono da sole negli schemi dove si crossa e si cambiano in *Vista*. Con *Pallone* un
    tocco su una zona è sempre un **cross** (linea a puntini che gira, numerata come le
    altre), anche accanto alla porta: arriva al compagno che sta lì, che riceve la palla,
    altrimenti la palla resta libera nel punto toccato. Fuori dalle zone valgono passaggio,
    palla nello spazio e tiro. Prima del primo pallone giocato le zone seguono il pallone
    spostato. **Fuori possesso**, sempre da *Vista* (spenti di serie):
    *Fuorigioco* (con almeno due avversari, la linea tratteggiata del penultimo dalla loro
    porta, portiere compreso, e la bandierina sui nostri oltre la linea e oltre il pallone
    nella loro metà campo; in oro la nostra linea difensiva); *Linee di reparto* (i nostri di
    movimento, dalla nostra porta in su, divisi come dice il modulo, con i metri tra difesa e
    centrocampo; niente se i gettoni non tornano col modulo); *Posizioni per zona* (9 zone
    della palla: il Direttivo mette il pallone in una zona, sistema tutti i gettoni e preme
    "Salva questa zona" (le spunte delle zone salvate le vede solo lui), o le cancella; poi
    ogni azione del pallone che lo porta
    in una zona salvata sposta lì i giocatori, tranne chi ha la palla e chi si sta
    trascinando, dentro `BoardEditor.apply`, con lo scivolamento solo disegnato). Chi non è
    del Direttivo, in uno schema con le posizioni per zona, sposta solo il pallone e vede
    dove deve stare (lo schema salvato non cambia). *Salva* mette lo
    schema (gettoni, frecce, heatmap, pallone, linee, vista, palla inattiva e posizioni per
    zona in `tactics.board`) in Tattiche e schemi con l'immagine esportata; tutti lo
    guardano, il Direttivo lo modifica. Una riga illeggibile si salta senza fermare
    l'elenco. *Registra* chiede il microfono e
    salva la voce e ogni azione con il suo istante (fino a 5 minuti); allo stop l'anteprima
    con il replay sincronizzato, poi "Invia in chat" (canale a scelta, predefinito Tattiche e
    Schemi) oppure elimina. I video dei creator stanno in Mondo Proclub.
15. **Chat** – canali Generale, MILANAC, MILANAC FUTURO (visibili a chi ci gioca),
    Tattiche & Schemi, Comunicazioni (scrive solo il Direttivo: avvisi, formazioni, carte
    speciali), Sala Direttivo (riservato). In stile Telegram: bolle rosse per i propri
    messaggi e grigie per gli altri (foto e nome, che aprono la carta), separatori per giorno,
    "Nuovi messaggi" dall'ultima lettura, risposta citata (anche trascinando il messaggio a
    destra; un tocco sulla citazione porta al messaggio, come dai risultati della ricerca:
    `/chat/<canale>?messaggio=<id>`), menu a pressione lunga (rispondi, copia, segnala, blocca,
    elimina con conferma), **vocali** (tieni premuto il microfono, scorri a sinistra per
    annullare, max 2 minuti; 1x, 1,5x e 2x, ci si sposta toccando l'onda, finito uno parte il
    vocale seguente), foto a tutto schermo con lo zoom, link cliccabili, pulsante "torna in
    fondo". Un testo a metà si ritrova tornando nel canale (finché l'app è aperta).
    Foto e vocali scadono dopo 60 giorni: il messaggio resta con "Allegato scaduto" (pulizia
    notturna). **Sondaggi** (icona accanto alla foto): domanda e da 2 a 10 risposte, una o
    più scelte; si vota toccando una risposta, le barre d'oro con le percentuali compaiono
    dopo il voto (o a sondaggio chiuso), "N voti" apre chi ha votato, "Ritira il voto";
    chi l'ha creato o il Direttivo lo chiude dal menu a pressione lunga. **Reazioni**: in cima
    al menu del messaggio (pressione lunga, o tasto destro con il mouse) otto emoji rapide e
    "+" per tutte le altre; una a testa, compaiono sotto la bolla con il numero (la propria
    evidenziata: un tocco la mette o la toglie, tenendo premuto si vede chi ha reagito). Si
    reagisce anche in Comunicazioni. **Emoji**: la faccina nel campo di scrittura apre il
    selettore (recenti e gruppi; sui telefoni al posto della tastiera, sul computer accanto);
    un messaggio di sole emoji, fino a tre, si scrive più grande. **Avvisi con l'app aperta**:
    i messaggi nuovi degli altri canali compaiono in basso con "Apri" anche senza notifiche
    push (arrivano dal tempo reale; stesse regole delle push: niente per i propri messaggi, i
    canali silenziati, la chat spenta salvo gli avvisi ufficiali, il canale che si sta
    leggendo). **Segnala e blocca** (dal menu di un messaggio e dalla carta di un membro): la
    segnalazione, con il motivo, va al Direttivo e chi è segnalato non lo sa; bloccare nasconde,
    solo a chi blocca, i messaggi di quella persona nella chat, nella ricerca, nelle notifiche e
    tra i non letti (gli avvisi ufficiali restano); si sblocca da Impostazioni → *Persone
    bloccate*. Il **replay della lavagna** arriva come riquadro con il campo e il pulsante
    Play: si riproduce nell'app (audio più mosse, pochi KB, non è un video) e scade dopo 3
    giorni. Non letti, canali silenziabili, notifiche. **Stanza vocale** (Agora): le cuffie
    nella barra di ogni canale aprono la stanza a schermo intero (sempre scura): chi c'è
    (foto, bordo e alone d'oro su chi parla, microfono barrato su chi è in muto, "In
    ascolto"), *Entra* o *Apri la stanza*, microfono, vivavoce, *Esci*; la freccia giù la
    riduce a una striscia. Chi apre la stanza avvisa i membri del canale (la notifica apre la
    chat con la stanza già aperta); sotto la barra la card "Stanza vocale aperta · canale —
    Marco e Luca sono dentro — Entra" e, durante la chiamata, la striscia con cronometro,
    microfono ed esci sempre a portata di dito (un tocco riapre la stanza; si può cambiare
    pagina senza uscire). La stanza si chiude quando esce l'ultimo. Chi sparisce (app
    chiusa, telefono spento) esce dall'elenco in poco più di un minuto; chi non parla per
    20 minuti, o resta solo per 10, riceve l'avviso "Sono qui" e due minuti dopo esce (deve
    rientrare). La stanza funziona anche dall'app sul sito.
16. **Tornei** – foto o logo (caricati dal Direttivo), link al sito, squadra, stato,
    classifica facoltativa compilata dal Direttivo (sui telefoni nome intero, sotto vinte,
    pari e perse, a destra i punti), partite collegate.
17. **Colonna sonora** – di partenza le canzoni autoprodotte del club (strumentali suonate da
    noi, `sito/audio/canzoni_autoprodotte.mp3`): sono 22 MB, quindi l'app chiede una volta se le
    vuoi (mai alla prima apertura); poi le scarica dal sito e le suona dal file, mentre il
    browser le ascolta dall'indirizzo. In alternativa ognuno sceglie
    un file audio dal proprio telefono (es. compilation FIFA) o toglie la musica. Suona in loop,
    muto sempre in alto. Se il telefono suona già altro resta zitta, all'apertura e a ogni ritorno
    nell'app. Nessuna canzone di altri è inclusa nell'app (diritti); playlist e video
    ufficiali su YouTube/Spotify condivisi come link.
17b. **Versione** – all'avvio, solo quando serve. **"Aggiorna l'app"** al posto di tutto il
    resto, per chi è sotto la versione minima (`app_minimum_build`, migrazione `0050`: di serie
    nessuna; se il server non risponde si entra lo stesso; vedi `docs/SETUP_SUPABASE.md`).
    **"Cosa c'è di nuovo"** una volta dopo ogni aggiornamento, mai alla prima apertura né da una
    notifica: i testi stanno in `assets/novita.json` e si riscrivono a ogni versione (un test lo
    ricorda). **"C'è una versione nuova"** (`UpdateCard`, in Home e in Impostazioni) solo per chi ha
    l'APK del link: si confronta con il `versione.json` accanto all'APK. L'APK sa di essere quello
    del link perché è compilato con `APK_DI_PROVA`: le app dei negozi e di TestFlight si
    aggiornano da sole.
18. **Carte speciali** – al posto dei voti. Dal dettaglio di una partita con risultato il
    Direttivo sceglie un premiato per reparto (POR, DIF, CEN, ATT) per la **carta nero/oro
    della settimana**, con bonus da +1 a +5 sull'overall; la **blu elettrico** (+5) arriva da
    sola quando si salva il risultato: tripletta (dai marcatori) o portiere alla terza partita
    ufficiale di fila senza subire gol (il portiere della partita viene dalla formazione
    pubblicata quel giorno, altrimenti lo sceglie il Direttivo). Durano 7 giorni; la blu batte
    la nero/oro.
    Ogni assegnazione aggiorna l'annuncio in *Comunicazioni* ("Carte speciali della Nª
    giornata…"), avvisa la squadra e manda al premiato la notifica che apre la sua carta
    con il walkout dedicato. La sezione *Carte speciali* mette le carte della settimana su un
    **palco** (`card_stage.dart`): stadio in penombra e riflettori disegnati in codice
    (`shared/stage.dart`, usati anche dal profilo), una carta alla volta al centro da
    scorrere di lato, la blu in mezzo, un riflesso solo quando una carta arriva al centro.
    Le vecchie stanno in **bacheca** (`card_showcase.dart`), un ripiano per giornata: un
    tocco le rimette sul palco. Le carte della bacheca hanno l'overall di oggi più il bonus
    di allora (l'overall di quel giorno non è salvato).
19. **Traguardi** – 11 medaglie (bronzo, argento, oro, leggenda): presenze, gol, un mese senza
    ritardi, un anno nel club, overall 85+, carta della settimana, blu elettrico. Prima quelle
    prese, dalla più rara; quelle da prendere sono spente, con un anello che dice a che punto
    sono, e in cima c'è la più vicina ("Il prossimo: Bomber, mancano 2 gol"; solo quelle che si
    raggiungono un passo alla volta).
20. **Walkout** – apertura del pacchetto come in FUT: la bustina nero oro si apre con un
    tocco (o tirandola in su) e dallo strappo esce la luce del colore della carta; poi lampo,
    San Siro che si accende, fuochi d'artificio (carte speciali e dall'oro in su), bandiera,
    ruolo, stemma, giro della carta e overall che sale punto per punto (o il bonus della
    speciale che si somma), con vibrazioni a tempo; a carta ferma la carta è viva. Parte alla
    prima apertura dopo l'approvazione, quando l'overall sale e quando arriva una carta
    speciale (con i suoi colori); rivedibile dalla carta.
21. **Sala Direttivo** – in cima **Stasera** (`control_room.dart`): la serata delle due squadre,
    quanto manca alle 18:30, i quattro numeri (ci sono, in ritardo, assenti, senza risposta) e i
    volti di chi c'è; un tocco apre le presenze di stasera (chi manca si segna con un tocco,
    correzioni anche dopo le 18:30, "Sollecita chi manca" e il messaggio per il gruppo). Nei
    giorni di riposo o di pausa dice quando si torna in campo. Poi **Da fare oggi**: prima quello
    che aspetta, chiamato per nome ("Formazione del FUTURO da pubblicare"); le voci a zero restano
    in fondo, spente, e quando non manca niente "Tutto a posto per stasera". Sotto la **Gestione** a
    riquadri: nuovo evento, nuovo risultato, avviso a tutti (in Comunicazioni), pause del club, rosa
    e squadre, moderazione, regolamento e storia, contatti social. In fondo i minuti voce del mese
    (su 10.000), che salgono sopra la gestione quando stanno per finire. *Segnalazioni*
    (`/direttivo/segnalazioni`, anche in "Da fare oggi" se ce ne sono di aperte): che cosa, di
    chi, quando, il motivo e chi l'ha segnalato, con *Elimina il messaggio*, *Sospendi* e
    *Archivia*; dalla stessa pagina si scrivono le parole non ammesse in chat.

### Fogli, schermi e testo del telefono

- **Fogli di modifica** (`lib/shared/editor_sheet.dart`): dove si scrive si usa
  `showEditorSheet` con un `EditorSheet`, e lo stato del foglio prende `EditorSheetState`.
  Titolo e X in alto, errore sopra il pulsante, "Uscire senza salvare?" solo se è cambiato
  qualcosa. I fogli dove si sceglie soltanto restano `showModalBottomSheet`.
- **Verticale sui telefoni** (`lib/shared/rotation.dart`): tablet e PC girano. Foto e video a
  tutto schermo girano anche sui telefoni: la pagina prende `RotatesOnPhones`.
- **Testo del telefono fino al doppio** (il limite sta nel `builder` di `lib/main.dart`): i
  comandi crescono o vanno a capo. Solo quelli che coprono la pagina (barre, pulsanti che
  galleggiano) si fermano a 1,3 con `LimitedText`; i campi affiancati di un foglio stanno in
  una `FieldRow`, che con il testo grande li mette uno sotto l'altro (`lib/shared/big_text.dart`).
- **Tablet e PC**: le pagine sono una colonna di 720 punti al centro (`ContentWidth`). Dai lati
  si scorre lo stesso e gli sfondi arrivano ai bordi (`WideBand` e `ColumnSides`, in
  `lib/shared/column_sides.dart`). Da 1000 punti ci sono il menu laterale e la chat a due
  colonne (`lib/shared/wide_layout.dart`).

## 5. Modello dati (Supabase / PostgreSQL)

```
profiles      id(uuid=auth.uid), display_name, gamertag, avatar_url, club_role(direttivo|giocatore|pending),
              field_position, shirt_number, joined_at, active
formations    id, name, module, is_current, updated_by, updated_at
formation_slots formation_id, slot_index(0-10), x, y, label, player_id
events        id, type, title, description, starts_at, ends_at, location, created_by
matches       id, event_id?, competition, kind(torneo|amichevole), opponent, home_away,
              goals_for, goals_against, played_at, notes
match_media   id, match_id, type(link|video|photo), url_or_path, duration_s(<=15), caption, uploaded_by
seasons       id, label('2025/26'), starts_on, ends_on
trophies      id, season_id, name, competition, won_on, image_path, shape, shelf, position, description
pages         slug(regolamento|storia), content(markdown), updated_by, updated_at
attendance    id, player_id, date, status(presente|ritardo|assente), arrival_time(default 21:30), note
              UNIQUE(player_id, date)
news          id, source, category, title, summary(<=300 car.), url UNIQUE, image_url, published_at
club_links    id, kind(instagram|whatsapp|tiktok|youtube|twitch|sito), url, order
-- dalla migrazione 0006 in poi
profiles      + teams(text[] milanac|futuro), overall(40-99), play_style, platform(ps5|xbox|pc)
formations    + team, published_at, published_by
events        + team (null = tutto il club)      matches + team, tournament_id
device_tokens token, user_id, platform            app_config  key, value (solo server)
shared_links  id, category(musica|build), title, url, note, tag(ruolo), created_by
tactics       id, title, module, description, image_path
channels      id, slug, name, description, icon   messages  id, channel_id, author_id, kind(user|system),
              body, image_path, meta              channel_mutes / channel_reads (per utente)
tournaments   id, name, organizer, url, team, status, starts_on, ends_on, notes
tournament_standings  tournament_id, team_name, won, drawn, lost, goals_for, goals_against, is_us
rules_articles id, sort_order, title, body                -- bozza del Direttivo
rules_versions number, snapshot(jsonb), published_at       -- versioni pubblicate del regolamento
profiles      + motto, direttivo_roles[], face(jsonb, non più usato), fut_stats(jsonb, 0032),
                registration_completed_at, rules_accepted_version, rules_accepted_at
                (nome, cognome e anno di nascita: dalla 0025 in profile_private)
app_config    + direttivo_password_hash (bcrypt); dalla 0050 min_build_android e min_build_ios
              (versione minima dell'app, letta da app_minimum_build anche prima dell'accesso)
-- dalla migrazione 0017
attendance    + auto (assenza automatica), set_by (chi ha corretto); nota obbligatoria per il ritardo
daily_jobs    day, job, done_at                    -- promemoria e assenze fatti una volta al giorno
channels      + team (milanac|futuro), direttivo_writes   -- Generale, MILANAC, Futuro, Tattiche, Comunicazioni, Direttivo
shared_links  category(musica|video) + status(proposto|pubblicato), published_by, published_at
news          + platform (ps5|xbox) per la categoria console
-- dalla migrazione 0018
messages      + reply_to (stesso canale), audio_path, duration_s(<=120), expires_at, expired_at
              (foto e vocali scadono dopo 60 giorni: resta "Allegato scaduto")
storage_cleanup bucket, path, queued_at              -- file da togliere dallo Storage (solo server)
matches       + goalkeeper_id (al primo risultato, dalla formazione pubblicata quel giorno: 0048)
special_cards id, player_id, kind(nero_oro|blu), reparto(POR|DIF|CEN|ATT), bonus(1-5), reason,
              match_id, team, starts_at, ends_at(+7 giorni), assigned_by
              (per partita: una carta per giocatore e tipo, una nero/oro per reparto)
tournaments   + image_path (foto o logo nel bucket tournaments)
-- dalla migrazione 0019
tactics       + board (jsonb: modulo, squadra, gettoni, frecce, heatmap), team
messages      + replay_path (JSON delle azioni con i tempi; l'audio in audio_path fino a 300 s);
              un replay scade dopo 3 giorni
-- dalla migrazione 0024
profiles      + notify_prefs (jsonb: presenze|chat|notizie = false per spegnerle)
-- dalla migrazione 0025
profile_private id(→ profiles), first_name, last_name, birth_year, birth_date, updated_at
              (RLS: solo l'interessato e il Direttivo leggono e scrivono)
-- dalla migrazione 0027
matches       + timeline (jsonb: [{minute 1-130, side us|them, scorer?}], mai più gol del
              risultato; l'app salva senza se il server non è ancora aggiornato)
-- dalla migrazione 0028
profiles      + play_styles (text[]: codici dei PlayStyle, "+" in fondo per i PlayStyle+;
              al massimo 6, di cui 2 "+"). L'archetipo resta play_style (testo libero, con
              i 13 archetipi proposti nell'app)
-- dalla migrazione 0029
events        + party_code (text, 1-40 caratteri: il codice del party della partita, lo
              scrive il Direttivo e si copia dal Match Day in Home)
-- dalla migrazione 0031
event_reminders id, event_id(→ events), kind (party | lobby | chiamata; "ora" fino alla 0034),
              starts_at, sent_at, sent_by; i due automatici una volta sola per partita e
              orario (se la partita si sposta ripartono); nessuna policy (solo il server)
-- dalla migrazione 0034
profiles      direttivo_roles tra presidente, fondatore, capitano, vicecapitano,
              comunicazione, tecnico, reclutamento, tornei, presenze, it (i nomi di prima,
              reclutatore e organizzatore, si traducono anche dalle app vecchie; gestore
              sparisce); club_evening(giorno, squadre) dice se c'è la serata
events        + scheduled_at (quando l'evento è stato messo a quell'ora: created_at alla
              creazione, di nuovo ogni volta che cambia starts_at; lo tiene il trigger
              events_scheduled_at, l'app non lo legge)
-- dalla migrazione 0035
formations    + set_pieces (jsonb, bozza) e published_set_pieces (jsonb, congelati alla
              pubblicazione): {"rigori"|"punizioni"|"angoli_sx"|"angoli_dx": id del giocatore},
              ogni ruolo facoltativo; nella bozza solo titolari della bozza, in quella
              pubblicata solo titolari pubblicati (trigger formations_set_pieces);
              save_formation(..., p_set_pieces) li salva con modulo e posti
-- dalla migrazione 0053
action_counts user_id, action(message|video), since, n: quante volte e da quando, per i limiti
              di ritmo; nessuna policy (solo il server)
-- dalla migrazione 0030
messages      un sondaggio è un messaggio con meta {type: poll, options [2-10, 1-80
              caratteri, diverse], multiple, closed_at?} e la domanda nel testo (max 300)
poll_votes    message_id(→ messages), user_id(→ profiles), options smallint[] (vuoto =
              ritirato), voted_at; una riga per chi vota, aggiornata se cambia idea (il tempo
              reale filtrato riceve le modifiche, non le eliminazioni). RLS: la legge chi
              vede il canale; si scrive solo con vote_poll
-- dalla migrazione 0048
matches       + scorer_ids (jsonb: {"nome scritto, minuscolo": id del giocatore, o null se
              il Direttivo ha confermato che non è della rosa}; un nome che manca l'app lo
              cerca nella rosa di oggi: chi si iscrive dopo ritrova i suoi gol; i gol restano
              contati nel testo scorers). event_id (0001) collega il risultato alla partita del
              calendario; senza, l'app lo collega se la sera, la squadra e l'avversario sono quelli
-- dalla migrazione 0051
member_blocks blocker_id, blocked_id(→ profiles), created_at (RLS: ognuno solo i propri)
content_reports id, reporter_id, member_id (di chi si parla), message_id (null: eliminato, o
              segnalata la persona), channel_id, message_at, content (copia di quello che si
              leggeva), reason, note, created_at, outcome (elimina | sospendi | archivia),
              handled_by, handled_at. Con l'account di member_id spariscono la segnalazione e
              la copia. RLS: la legge il Direttivo, tranne chi è segnalato se c'è un altro
              membro attivo del Direttivo; si scrive solo con le funzioni
```

Funzioni e trigger: `notify_push` (chiama la funzione Edge `notify` tramite pg_net),
pubblicazione formazione → notifica + annuncio in *Comunicazioni* (con la riga dei battitori,
`set_pieces_line`; titolari da `published_players`, non dalla bozza), nuovo messaggio → notifica,
nuovo evento → notifica, `chat_overview()` (non letti + ultimo messaggio per canale),
risultato inserito → notifica alla squadra, `complete_registration()` / `accept_rules()` /
`publish_rules()` / `set_direttivo_password()` (registrazione e regolamento), `player_stats()`
(numeri per i traguardi, comprese le carte speciali ricevute), video proposto / pubblicato →
notifica, notizia su aggiornamenti o console → notifica (al massimo una ogni 12 ore per tipo).
Carte speciali: `assign_special_cards(partita, premi)` (solo Direttivo: una nero/oro per
reparto, sostituisce l'elenco precedente, aggiorna l'annuncio in *Comunicazioni* con
`announce_special_cards` e manda gli avvisi `special_card` / `special_cards_week`);
`award_blue_cards` gira dal trigger del risultato e legge i marcatori con `scorer_goals`
("Rossi (3)" / "x3") e la serie del portiere. Di chi è ogni nome lo dice `matches.scorer_ids`
(migrazione `0048`): lo riempie `resolve_scorers` prima del salvataggio (nome sulla carta,
cognome o gamertag nella squadra della partita, omonimi a nessuno; valgono gli id mandati
dall'app) e chi cambia nome o squadra tiene gol e carte;
`match_number` numera le giornate (partite ufficiali con risultato dal 1° agosto). Eliminare
una partita toglie le sue carte e il loro annuncio e ricontrolla la serie del portiere delle
due partite ufficiali successive; la blu ha sempre la precedenza sulla nero/oro della stessa
partita; correggere un bonus o un reparto non manda nuovi avvisi. La formazione pubblicata
prende l'ora del server; il portiere del risultato viene dalla formazione solo se è stata
pubblicata il giorno della partita (`match_goalkeeper`, `0048`), altrimenti resta da scegliere.
Un risultato nuovo salvato tra mezzanotte e le 6 con la data di quella sera è della sera prima
(`matches_before_write`, `0048`: la 1.1.0 propone il giorno sbagliato).
Partita spostata, annullata, con un altro avversario o di un'altra squadra (`0048`,
`on_match_event_changed`): messaggio di sistema `event_moved` / `event_cancelled` nel canale
della squadra (in *Comunicazioni* se è di tutti o cambia squadra), che porta la notifica; niente
per le partite passate e per quelle create da meno di dieci minuti.
`save_standings` e `save_club_links` (solo Direttivo) salvano classifica e contatti in una
transazione. Richiesta d'ingresso (regolamento accettato da un giocatore) → messaggio nella
Sala Direttivo (`post_entry_request`); nuovo ingresso (`pending` → giocatore/Direttivo) →
messaggio nella Sala Direttivo (`on_member_joined`). Chat:
`messages_before_insert` (risposta nello stesso canale, scadenza a 60 giorni),
`expire_attachments()` ogni notte alle 3:15 (pg_cron) toglie gli allegati scaduti (foto e
vocali dopo 60 giorni, replay della lavagna dopo 3), mette i file in `storage_cleanup` e
chiama la funzione `notify` (evento `cleanup`) che li elimina dallo Storage con la chiave di
servizio; i messaggi eliminati accodano i loro file allo stesso modo. Il replay è un file
JSON con la lavagna di partenza e le azioni con l'istante (`lib/features/lavagna/`): la
stessa macchina a stati (`BoardEditor.apply`) disegna la lavagna e rifà le mosse in
riproduzione. Un passaggio o un tiro è una sola azione (`kick`): lo stato cambia subito e il
volo del pallone (450 ms) è solo disegno, rifatto uguale nel replay seguendone il tempo. Il
formato ha una versione (`"v"`): 1 senza pallone, 2 con il pallone, le sue linee, la vista o
una palla inattiva (un cross, per chi non lo conosce, è un passaggio), 3 con le posizioni per
zona (`zs` / `zc`: una versione che non le conosce non sposterebbe i giocatori), 4 con un
cross che arriva a un compagno (prima un cross finiva sempre libero nella zona). Le
coordinate valgono sempre con i tre decimali del JSON (`fieldCoord`): `BoardEditor.apply`
arrotonda quelle delle azioni, `Reset` e l'inizio della registrazione passano la lavagna dal
JSON (`canonicalBoard`), così dal vivo e nel replay ogni mossa finisce uguale, anche sulle
soglie delle zone. Lo
spostamento verso le posizioni di una zona è calcolato dentro `BoardEditor.apply`, quindi
replay e "Annulla" lo rifanno uguale; lo scivolamento (400 ms) è solo disegno, come il volo.
Gli interruttori di *Vista* cambiano anche i passi da annullare ("Annulla" non li tocca),
ma annullando una lavagna nuova torna la vista che c'era prima.
Da questa versione l'app salta le azioni che non conosce (senza passo di "Annulla") e, per
un replay con `"v"` più alto di quello che sa leggere, dice "Aggiorna l'app per vedere questo
replay."; pallone, linee, vista, palla inattiva e posizioni malformati nello schema si
lasciano fuori. Sondaggi:
`vote_poll(messaggio, opzioni)` (sostituisce le scelte di prima; niente voti a sondaggio
chiuso, fuori elenco o doppi dove se ne sceglie una) e `close_poll(messaggio)` (chi l'ha
creato o il Direttivo; scrive `closed_at` nel meta e lo restituisce); il vincolo
`messages_poll_valid` controlla domanda e opzioni. Prima della migrazione l'app non crea
sondaggi e lo dice. Reazioni (migrazione `0041`): stanno nel meta del messaggio,
`meta.reactions = {"<id>": "👍"}`, e le scrive solo `react_message(messaggio, emoji)` (null la
toglie; un'emoji vera, controllata da `valid_reaction`; chi vede il canale; non sui messaggi
automatici). Arrivano con il messaggio, anche in tempo reale, senza altre tabelle; un
messaggio nuovo nasce senza reazioni anche se chi lo manda le scrive nel meta.

Segnalazioni e blocchi (migrazione `0051`, `lib/features/moderazione/`):
`report_content(motivo, messaggio, membro, nota)` (al massimo 10 al giorno a testa; ripetere la
stessa non dà errore) copia il testo e, la prima volta, scrive nella Sala Direttivo un messaggio
automatico di tipo `report` senza nomi né contenuto (uno del Direttivo che è segnalato non lo vede
e non riceve la notifica, se ce n'è un altro); `resolve_report(segnalazione, azione)`
chiude tutte quelle aperte sullo stesso messaggio ("sospendi" elimina anche il messaggio
segnalato). Chi ha bloccato l'autore non riceve la notifica (`chatPushes` in `notify`) e non lo
trova in `chat_overview()`; nella chat i messaggi li nasconde l'app (`hiddenFor`), quindi
sbloccando ricompaiono. Le parole non ammesse (`set_banned_words`, solo Direttivo; vuoto di
serie) stanno in `app_config` e le applica il trigger `messages_banned_words` ai messaggi delle
persone, a parole intere, senza guardare accenti e maiuscole: il testo rifiutato torna nella
riga di scrittura.

Lavori automatici con **pg_cron**: `attendance_tick()` gira ogni minuto e, in ora italiana,
alle 18:00 manda il promemoria a chi non ha risposto, alle 18:20 l'ultima chiamata (dalla `0043`,
solo se il promemoria è partito almeno dieci minuti prima) e alle 18:30 segna le assenze
automatiche (una volta sola al giorno, grazie a `daily_jobs`). `results_reminder_tick()` (`0043`,
ogni minuto) il lunedì e il mercoledì alle 23:40 scrive nella Sala Direttivo il promemoria dei
risultati, se manca quello di una squadra con una partita in calendario (o, senza partite in
calendario, se non ne è stato inserito nessuno); il messaggio porta la notifica della chat al
Direttivo. Finché il server non ha il token del telefono (niente Firebase, niente servizi di
Google, iPhone non firmato per le push) i promemoria li programma il telefono
(`lib/core/push/local_reminders.dart`): presenze alle 17:00 e alle 17:30 su Android (gli avvisi
non esatti possono tardare di un'ora), alle 17:45 e alle 18:10 su iPhone; partite della propria
squadra 60 e 20 minuti prima; risultati alle 23:40. Quattordici giorni (quelli di pausa non
contano, così suona anche la sera in cui si riprende), al massimo 60 in tutto (iPhone ne tiene 64),
riprogrammati a ogni apertura; aprendo l'app senza rete restano quelli che c'erano. Spariscono
all'uscita dall'account e quando `serverPushActive` diventa vero, cioè a token salvato. Il permesso delle notifiche si chiede dopo la prima risposta alle
presenze, con un foglio che spiega a cosa serve (`reminders_invite.dart`, `phone_notifications.dart`),
mai all'avvio; negato, si vede e si rimedia in Impostazioni. I testi seguono quello che suona
davvero (`alerts.dart`). Dalla migrazione `0034` solo nei giorni con
la serata (`club_evening(giorno, squadre)`): dal lunedì al venerdì per tutti; sabato e domenica
solo con un evento (non una riunione) e solo per chi gioca nella sua squadra; un evento del
fine settimana messo in calendario (o spostato su quel giorno) dopo le 18:30 non fa assenze
(conta `events.scheduled_at`). **Pause del club** (`0045`, tabella `club_breaks`: giorni, squadra o
tutto il club, motivo): le decide il Direttivo da *Sala Direttivo → Pause del club*, dove l'app
propone le feste dei prossimi dieci giorni. In quei giorni `club_evening` è falso: niente
allenamento, promemoria, assenze né risultati da inserire. Un evento in calendario si gioca lo
stesso, e chi sta in tutte e due le squadre salta la serata solo se sono ferme tutte e due. Le
risposte già date si cancellano alle 23:30, a fine serata (`clear_break_answers`): fino ad allora
una pausa messa per sbaglio si toglie senza perdere niente. Tolta la sera stessa dopo le 18:00, non
segna assente chi era fermo (`senza_assenze_<squadra>` in `daily_jobs`). Il club lo legge in
*Comunicazioni*, o nel canale della squadra. Le risposte dei giocatori sono bloccate dopo
le 18:30 dalle policy (`attendance_open`) e, dalla `0046`, oltre i prossimi 62 giorni; il Direttivo
corregge sempre, e annullando rimette anche "non ha risposto" (`auto`, `attendance_before_write`).
`late_change(motivo, ora)` (`0046`) è l'unica strada del giocatore dalle 18:30 alle
23:30: assente (o in ritardo, con l'ora) e messaggio `late_change` in *Sala Direttivo*.
`remind_attendance()` (`0046`, Direttivo, una volta ogni quarto d'ora) sollecita chi manca e dice a
quanti arriva la notifica. L'app legge lo storico a pagine e tiene in tempo reale solo da ieri in
poi, così il limite di 1.000 righe per lettura non nasconde stasera. Nei test l'ora si fissa
con l'impostazione `milanac.now` (`app_now()`). Promemoria partita (migrazione `0031`):
`match_reminders_tick()` gira ogni minuto e per le partite (torneo e amichevole) manda
"Tra 30 minuti si gioca: tutti in party!" (dalla migrazione `0034`, come da regolamento; prima
era un'ora prima; solo se la partita era già in calendario e mancano più di 15 minuti) e
"Tutti in lobby" dieci minuti prima, con il codice del party, alla squadra esclusi gli assenti
(categoria "Promemoria partita", spegnibile); `call_to_lobby(evento)` è la chiamata del
Direttivo (da due ore prima a due ore dopo l'inizio, una ogni 3 minuti, arriva sempre; dalla
`0049` la scrive anche nel canale della squadra, messaggio `lobby_call` senza altra notifica).

Stanza vocale (migrazione `0020`): `voice_rooms` (una aperta per canale, `opened_by`,
`closed_at`) e `voice_sessions` (ingressi con `agora_uid`, `heartbeat_at`, `muted`, `left_at`),
lette in tempo reale dall'app e scritte solo dalle funzioni `open_voice_room` (crea o riusa la
stanza, avvisa i membri del canale con l'evento `voice_room`), `join_voice_room`,
`voice_heartbeat` (ogni minuto dall'app; a chi non vede più il canale, per esempio sospeso o tolto
dal Direttivo, risponde di no e l'app chiude la chiamata), `leave_voice_room` (chiude la stanza se è vuota) e
`voice_minutes(mese)` (minuti-partecipante, per la Sala Direttivo). `voice_tick()` gira ogni
minuto con pg_cron (`stanze-vocali`): segna uscito chi non dà segni di vita e chiude le stanze
rimaste vuote.

Dalla migrazione `0055` i segni di vita stanno in `voice_presence`, fuori dal tempo reale (un
segno di vita non sveglia più i telefoni di tutti). L'app aggiornata chiama `voice_beat` ogni 20
secondi (75 secondi di tolleranza) e dice se si è parlato o se si è toccato "Sono qui"; la
risposta dice se si è ancora dentro, fra quanto si esce per silenzio, oppure perché la sessione
è finita (`left_reason`: uscito, segnale perso, silenzio, rimasto solo, chiusa dal Direttivo,
canale non più visibile). Se il server aveva perso l'app per un buco di rete ma l'audio va
ancora, l'app rientra in elenco da sola. Le app non aggiornate continuano con `voice_heartbeat`
ogni minuto e tre minuti di tolleranza, senza regola del silenzio.

Regola del silenzio: i numeri stanno in `app_config` e si cambiano senza aggiornare l'app
(`voice_idle_minutes`, 20: minuti senza parlare; `voice_alone_minutes`, 10: minuti da soli nella
stanza; `voice_warn_seconds`, 120: da quanto prima l'app avvisa; 0 spegne una regola). Per
cambiarli, dall'editor SQL di Supabase:
`update app_config set value = '30' where key = 'voice_idle_minutes';`

L'audio non passa da Supabase: va su Agora (`agora_rtc_engine`, profilo
comunicazione, solo audio); il biglietto d'ingresso lo firma la funzione Edge `voice-token`
(token di un'ora, rinnovato dall'app senza uscire; App Certificate solo nei segreti) solo per
chi ha una sessione aperta nella stanza. Il numero utente Agora è ricavato dall'id del profilo
(`agoraUidFor`, stesso calcolo in `agora_uid_for` sul server) e il biglietto vale solo per quel
numero, così si sa subito chi parla e nessuno entra con il nome di un altro. Una stanza per
volta (entrando in un'altra si esce dalla prima); finiti i 10.000 minuti gratuiti del mese non
si entra più fino al primo del mese. Con l'app in background o lo schermo spento la stanza resta
attiva: su Android con un servizio in primo piano di tipo microfono (notifica fissa "Sei nella
stanza vocale"), su iOS con la modalità audio in background.

Storage buckets: `avatars`, `trophies`, `match-media`, `tactics`, `chat` (foto e vocali),
`tournaments` (tutti privati, letti tramite URL firmati, con limiti di dimensione e tipo di
file).

**Difese contro chi ha solo un login** (migrazione `0053`): sospesi e in attesa non riempiono lo
spazio (foto fino a 1 MB, 6 file a persona con `avatar_upload_ok`, 10 telefoni con
`register_device_token`, niente indirizzo della foto di Google); un messaggio ha la data del
server, un tipo tra `poll`, `replay` e `announcement` (**un tipo nuovo mandato dall'app va
aggiunto a `messages_from_people`**) e al massimo 30 al minuto. I limiti di ritmo si contano con
`within_limit(azione, volte, finestra)`, tabella `action_counts`.

Ogni migrazione è provata in CI su un PostgreSQL vuoto (`tools/db/test/`: parti di Supabase
simulate + controlli su RLS e trigger) prima di essere applicata al database vero. Ogni
funzione di un trigger dice il suo `set search_path` (lo controlla `checks/0053.sql`): eliminando
un account dalla pagina Authentication, Supabase lavora con il solo schema `auth`.

**Copia di sicurezza** (`backup.yml`, ogni domenica e prima di un azzeramento): tutte le tabelle, in
un file sempre cifrato con il secret `BACKUP_PASSWORD`. Le tabelle nuove entrano da sole. Si torna
indietro con `ripristino.yml`. Come si usano: `docs/SETUP_SUPABASE.md`, "Copia dei dati".

## 6. Notizie – raccolta automatica

Script (Dart o Python) eseguito da **GitHub Actions ogni 3 ore**:
1. legge le fonti (RSS dove esiste, altrimenti pagina HTML o JSON pubblico);
2. estrae **titolo, data, link, immagine e una descrizione breve** (max ~300 caratteri, mai l'articolo intero);
3. classifica per categoria con parole chiave; scarta duplicati (`url` unico);
4. salva in `news`; un trigger manda l'avviso push per gli aggiornamenti di FC 27 (a tutti) e
   delle console (a chi ha quella piattaforma nel profilo), al massimo uno ogni 12 ore per tipo;
5. cancella le notizie più vecchie di 60 giorni.

L'esecuzione regolare tiene anche **attivo** il progetto Supabase Free (che va in pausa dopo 7 giorni di inattività).

### Fonti iniziali (modificabili in `tools/news_fetcher/sources.json`)
| Categoria | Fonte |
|---|---|
| Tornei | FVPA – feed del sito fvpa.net |
| Tornei | Google News: "FVPA" / "Virtual Pro League" |
| Aggiornamenti | Google News IT + EN: "FC 27" + title update / aggiornamento / patch |
| Ultimate Team | Google News: "FC 27" + "Ultimate Team" · FifaUltimateTeam.it (feed) |
| Pro Clubs | Google News: "FC 27" + Pro Clubs / The Grounds · Reddit r/FIFAProClubs (top del giorno) |
| Console | Google News: PS5 / Xbox + aggiornamento di sistema, firmware (categoria `console`, con piattaforma) |

Google News raccoglie anche EA SPORTS, Everyeye, FUTBIN e le altre testate: per queste mostriamo
la testata e il link, la descrizione rimanda all'articolo originale.

## 7. Limiti del piano gratuito e come li gestiamo

| Limite Supabase Free | Impatto | Soluzione |
|---|---|---|
| 500 MB database | testo: anni di dati | pulizia notizie vecchie |
| 1 GB file | clip 15s a 720p ≈ 3–5 MB → ~200 clip | compressione in app, foto max 1600px, archiviazione clip vecchie |
| 5 GB traffico/mese | ~1.000 visualizzazioni clip/mese | cache locale dei video, preferire i link per video lunghi |
| pausa dopo 7 gg inattivi | app ferma | job notizie ogni 3h la tiene attiva |
| Agora Free: 10.000 minuti-partecipante/mese | 4 persone per un'ora = 240 minuti | contatore nella Sala Direttivo, stanze chiuse da sole quando vuote |
| Peso dell'APK (Agora porta circa 75 MB di librerie native per architettura, non compresse) | `MILANAC.apk`, per tutti i telefoni, 78,5 MB; solo arm64 70,5 MB (il limite del club è 80) | le estensioni facoltative di Agora (video, lip sync, effetti) restano fuori (`packaging.jniLibs.excludes`), l'APK universale non include x86, sul Play Store l'app bundle manda solo la parte del telefono |

## 8. Struttura del codice

```
milanac-app/
  lib/
    main.dart
    core/      theme (nero oro, scuro e chiaro), router (5 schede e porte), auth/, push/,
               errors, audio_focus, appearance, italian_time
    features/  intro/ novita/ auth/ registrazione/ home/ mondo/ news/ rosa/ carta/ carte/ formazione/
               calendario/ risultati/ presenze/ chat/ tornei/ albo_doro/ regolamento/
               tattiche/ lavagna/ voce/ musica/ traguardi/ walkout/ foto/ direttivo/
               impostazioni/ profilo/ club/ partite/ moderazione/
  assets/      video/intro.mp4 (720p), images/ (stemma), fonts/ (Oswald, Barlow)
  supabase/    migrations/ (schema + RLS), functions/ (notify, voice-token)
  sito/        il sito del club; `tools/web/build_vercel.sh` ci aggiunge l'app in /app
  tools/       db/ (prove delle migrazioni, copia e ripristino), news_fetcher/, ritaglio_foto/,
               ios/, mac/, web/, flutter/, numero_build.sh, video/, scene/, carte/
```

| Workflow | Quando | Cosa fa |
|---|---|---|
| `ci.yml` | a ogni push e PR | analisi, prove, database di prova; da `main` compila gli APK e li mette nella release `apk-di-prova` con `versione.json` |
| `database.yml` | push su `main` con migrazioni nuove | le applica al database vero |
| `functions.yml` | push su `main` con funzioni cambiate, o a mano | pubblica `notify` e `voice-token` |
| `iphone.yml`, `mac.yml` | push su `main`, o a mano (`macos-15-intel` se GitHub non ha Mac Apple Silicon liberi) | `.ipa` per gli iPhone registrati e `.dmg`, nelle release `iphone-di-prova` e `mac-di-prova` |
| `testflight.yml`, `release-android.yml` | solo a mano | TestFlight e l'App Bundle per Google Play |
| `news.yml`, `ritagli.yml` | a orario | notizie e ritaglio delle foto |
| `backup.yml`, `ripristino.yml`, `azzeramento.yml` | domenica, o a mano | copia cifrata, ritorno a una copia, ripartenza da zero |

- **Numero di build** (`tools/numero_build.sh`): anno, giorno dell'anno, ore e minuti in UTC, uguale
  per tutte le piattaforme: è quello che l'app mostra e confronta con la versione minima. Il codice
  dell'App Bundle per Google Play invece riparte da 263630857 e sale di uno alla volta
  (`release-android.yml`): un APK più recente di quello non passa al Play Store senza disinstallare.
- **Flutter corretto** (`tools/flutter/prepara.sh`): prima di compilare o provare, i workflow
  applicano una correzione che nelle versioni pubblicate manca ancora (con un lettore di schermo
  acceso l'app restava sulla pagina vecchia). Quando Flutter la contiene non fa niente: allora si
  può togliere la cartella.

## 9. Roadmap

1. Scheletro progetto, tema, Intro, Login, approvazione utenti, menu laterale
2. Rosa, Regolamento & Storia, contatti social
3. Presenze (con storico) + notifiche
4. Calendario, Risultati + media (link / clip 15s)
5. Formazione (campo San Siro)
6. Notizie (job automatico)
7. Albo d'oro 2.5D
8. Icone, store listing, privacy policy, pubblicazione Play Store / App Store
9. Stasera e formazione pubblicata · squadre MILANAC/FUTURO · carta FUT · Tattiche & Build ·
   chat a canali · tornei · colonna sonora

Nuova app (ottobre 2026, vedi README): 1 fondamenta e ingresso · 2 Home, Mondo Proclub,
presenze a calendario, Sala Direttivo, PDF della formazione · 3 chat stile Telegram, carte
speciali, rosa con mini carte, tornei · 4 lavagna tattica con replay · 5 stanza vocale (Agora)
e rifiniture.

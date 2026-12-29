# Pubblicazione su Google Play e App Store

Identificativo dell'app (Android e iOS): **`com.milanacproclub.milanac`**
Nome sotto l'icona: **MILANAC** · Nome negli store: **MILANAC Pro Club**
Versione: in `pubspec.yaml` (`version:`), quella che legge chi installa. Il numero di build lo mette la data
(`tools/numero_build.sh`): cresce a ogni compilazione e gli store non lo rifiutano mai come "già usato". Solo il codice
per Google Play è un altro (sezione 2, *Build*).

**Che cosa vuole il club**: chiunque può scaricare l'app; per iscriversi serve la password del club, e nel club si
entra quando un membro del Direttivo accetta la richiesta. Per i test (TestFlight, test di Google) va bene così: i
revisori usano l'account di prova. **Prima di aprire l'app a tutti** la password va spenta, e resta l'approvazione del
Direttivo: un'app in cui ci si iscrive solo con una password data a voce per Apple è un'app privata, e la può
rifiutare dallo store pubblico (linea guida 3.2). Dall'app non si può ancora spegnere: solo dall'SQL Editor
(`docs/SETUP_SUPABASE.md`, punto 8b).

---

## 1. Notifiche push (Firebase, gratuito)

1. https://console.firebase.google.com → **Aggiungi progetto** → nome `milanac` (Analytics: non serve).
2. **Aggiungi app → Android**: package `com.milanacproclub.milanac` → scarica `google-services.json`
   (non va messo nel repository: ci servono solo alcuni valori, vedi punto 4).
3. **Aggiungi app → iOS**: bundle ID `com.milanacproclub.milanac` → scarica `GoogleService-Info.plist`.
4. Copia i valori in `env/prod.json` (sono configurazioni pubbliche, possono stare nel repository).
   **Per ultimi, dopo i punti 5, 6 e 7**: con questi valori i telefoni si iscrivono al server e
   spengono i promemoria programmati da loro, quindi il server deve essere già pronto a mandarli.

   | Chiave in `env/prod.json` | Dove si trova |
   |---|---|
   | `FIREBASE_PROJECT_ID` | `project_id` (google-services.json) |
   | `FIREBASE_SENDER_ID` | `project_number` (google-services.json) |
   | `FIREBASE_API_KEY_ANDROID` | `client[0].api_key[0].current_key` |
   | `FIREBASE_APP_ID_ANDROID` | `client[0].client_info.mobilesdk_app_id` |
   | `FIREBASE_API_KEY_IOS` | `API_KEY` (GoogleService-Info.plist) |
   | `FIREBASE_APP_ID_IOS` | `GOOGLE_APP_ID` (GoogleService-Info.plist) |

5. **Invio delle notifiche dai job di GitHub**: Firebase → ⚙️ Impostazioni progetto → **Account di servizio** →
   *Genera nuova chiave privata* → si scarica un file JSON. Copia **tutto il contenuto** in un nuovo secret
   di GitHub chiamato **`FIREBASE_SERVICE_ACCOUNT`**. (È una chiave segreta: non metterla nel repository.)
6. **iPhone**: su developer.apple.com → *Keys* → nuova chiave con **Apple Push Notifications service (APNs)** →
   scarica il `.p8` → Firebase → Impostazioni → **Cloud Messaging** → *Configurazione app Apple* → carica la chiave
   (Key ID e Team ID). Il permesso per le push lo mettono nella firma i workflow *iPhone* e
   *TestFlight* (`tools/ios/permessi.sh`).

7. **Notifiche personali** (formazione, chat): dopo aver creato il secret `FIREBASE_SERVICE_ACCOUNT`
   vai su GitHub → **Actions → Funzioni → Run workflow**. Il workflow passa la chiave alla funzione
   Supabase `notify` e la collega al database. Da quel momento le notifiche personali partono da sole.

Notifiche a tutto il club (argomento `milanac`, solo ai membri approvati):
- **Nuovo aggiornamento FC 27** – dopo la raccolta notizie (ogni 3 ore)
- **Nuovo evento in calendario** – entro 3 ore dalla creazione
- **Promemoria presenze** – alle 18:00 e alle 18:20 a chi non ha ancora risposto (serate dal
  lunedì al venerdì; sabato e domenica solo con un evento). Finché Firebase non è configurato
  li fa suonare il telefono stesso, con quelli delle partite (orari in `local_reminders.dart`)
- **Risultati da inserire** – il lunedì e il mercoledì alle 23:40, al Direttivo, se manca il
  risultato della serata (messaggio nella Sala Direttivo; senza Firebase, dal telefono)

Notifiche personali (funzione `notify`, a ogni telefono registrato):
- **Formazione pubblicata** – ai giocatori di quella squadra: "Sei titolare: DC" o "Stasera non sei tra
  i titolari" (a chi batte anche le palle inattive: "batti rigori e punizioni", se il testo resta corto);
  niente a chi non gioca e risulta assente
- **Messaggi in chat** – a tutti tranne l'autore e chi ha silenziato il canale; ritardi e assenze
  arrivano in automatico nel canale *Presenze*

Prove manuali: Actions → *Notizie* o *Promemoria presenze* → Run workflow con "Prova".

## 2. Privacy (obbligatoria per entrambi gli store)

1. In `env/prod.json` c'è `CONTACT_EMAIL` (milanacproclub@gmail.com): è il contatto
   dell'informativa nell'app e nella pagina pubblica.
2. **URL dell'informativa privacy** da mettere negli store: <https://milanacproclub.vercel.app/privacy>;
   **Termini d'uso**: <https://milanacproclub.vercel.app/termini>. Le pagine (`sito/privacy.html`,
   `sito/termini.html`) si generano da `assets/legal/` con `python3 tools/web/privacy_page.py`; la CI
   controlla che siano aggiornate. Gli stessi testi sono nell'app: nella schermata di accesso e in
   Impostazioni → **Privacy** e **Termini d'uso**. Se cambiano i Termini si cambia anche
   `termsVersion` (`lib/core/auth/terms.dart`): il server la segna con la data a chi si iscrive.
3. Nell'app è presente **Elimina il mio account** (richiesto da Apple), in fondo alle Impostazioni.
   Google Play chiede anche una pagina web per chi non ha più l'app:
   https://milanacproclub.vercel.app/elimina-account (`sito/elimina-account.html`). Chi scrive da lì
   si cancella dalla Rosa con "Elimina l'account", entro 30 giorni; poi gli si risponde.
4. **Servizio in primo piano di tipo microfono** (stanza vocale con lo schermo spento): su Google Play va
   dichiarato, le risposte sono nella sezione 3. Su iOS la modalità *audio* in background è già nell'Info.plist.

## 3. Android – Google Play

### Chiave di firma (una volta sola, da conservare per sempre!)
Una sola chiave privata firma sia gli **APK di prova** che i giocatori scaricano (workflow *CI*,
release "APK di prova") sia l'**App Bundle** per Google Play (workflow *Rilascio Android*).
Finché i secret non ci sono, gli APK di prova si firmano con la chiave di prova del repository
(`android/app/apk-di-prova.keystore`, password `android`): è pubblica, quindi chiunque potrebbe
firmare un APK modificato che si installa sopra il nostro come "aggiornamento" e ne eredita la
sessione. Con la chiave privata questo non è più possibile.

1. Su un computer con Java installato crea la chiave (ti chiede una password: sceglila lunga):
   ```bash
   keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias milanac
   base64 -w0 upload-keystore.jks > keystore.txt     # su Mac: base64 -i upload-keystore.jks -o keystore.txt
   ```
2. Secrets di GitHub (Settings → Secrets and variables → Actions → *New repository secret*):

   | Secret | Valore |
   |---|---|
   | `ANDROID_KEYSTORE_BASE64` | il contenuto di `keystore.txt` |
   | `ANDROID_KEYSTORE_PASSWORD` | la password della chiave |
   | `ANDROID_KEY_ALIAS` | `milanac` |
   | `ANDROID_KEY_PASSWORD` | la stessa password (keytool usa quella del file anche per la chiave) |

3. Rilancia **Actions → CI → Run workflow**: nel passo *Verifica la firma* deve comparire
   "Firma corretta (chiave privata)". Cancella `keystore.txt` dal computer.

⚠️ **Al cambio di chiave tutti reinstallano una volta.** Il primo APK firmato con la chiave privata
non si installa sopra quello vecchio (Android dice "App non installata" o "pacchetto in conflitto"):
ogni giocatore deve **disinstallare** l'app e installare il nuovo APK, poi rientrare con email e
password (i dati del club restano sul server; si perdono solo le preferenze del telefono, come
l'aspetto chiaro o scuro). Avvisa il club in chat prima di pubblicarlo. Dagli APK successivi gli
aggiornamenti tornano a installarsi sopra.

⚠️ Salva `upload-keystore.jks` e le password in un posto sicuro (es. gestore password): senza non potrai
pubblicare aggiornamenti (in quel caso si può chiedere a Google il reset della chiave di caricamento,
ma gli APK di prova andrebbero reinstallati di nuovo da tutti).

### Build
Actions → **Rilascio Android** → Run workflow → in fondo alla pagina dell'esecuzione scarica l'artifact
`milanac-android-N`: è uno zip, dentro c'è `app-release.aab`. **Solo quello** va su Play Console, mai un APK della CI
(ha l'avviso "C'è una versione nuova", vietato alle app del Play Store).

- **L'intro.** Quella di sempre mostra maglie, stemmi e sponsor di altri. I workflow dei negozi (*Rilascio Android* e
  *TestFlight*) la sostituiscono con `tools/video/negozi/intro.mp4`, fatta dei soli striscioni dei ragazzi.
- **Il codice per Google Play** riparte da 263630857, pubblicato il 29 dicembre 2026, e sale di uno a ogni esecuzione
  del workflow: Play segnala come errore un codice molto più alto del precedente (17367361), come il salto da 3 a
  263630857. Nelle Impostazioni dell'app si legge sempre il numero con data e ora.
- **Dall'APK al Play Store.** Android non installa una versione con un numero più basso di quella che c'è. Ogni unione in
  `main` pubblica un APK nuovo, con un numero più alto di quello di Play: finché i ragazzi stanno passando al Play Store
  si unisce con `[senza APK]` nel messaggio, e l'APK di prova resta quello di prima.

### Play Console, nell'ordine
I nomi dei menu sono quelli di dicembre 2026; tra parentesi la pagina della guida di Google
(`support.google.com/googleplay/android-developer/answer/NUMERO`).

1. **Verifiche dell'account**: nella Home completa quello che manca, nell'ordine email e documento, telefono Android
   (con l'app Play Console), numero di telefono (10841920, 14316361). Finché mancano non si può inviare niente.
2. **Professionista o no**: *Gestisci account → Dettagli account → Informazioni personali* → "non professionista".
   Il club non vende niente. Entro il 1° febbraio 2027 (17594752).
3. **Crea app**: nome "MILANAC Pro Club", pacchetto `com.milanacproclub.milanac` (poi non si cambia più), italiano,
   app, gratuita, email del club; in fondo si accettano le dichiarazioni (9859152). In *Home → Verifica dello
   sviluppatore Android* il pacchetto deve risultare registrato: se non lo è si registra a mano, con un APK firmato
   (16984799).
4. **La chiave del club** (facoltativo): se non gli si dà la nostra, Google firma con una sua e l'app del Play Store
   non si installa sopra l'APK, che va prima disinstallato (vedi *Dare a Google la chiave del club*, qui sotto).
   Conviene prima di caricare l'.aab: dopo si può ancora, ma il file va ricaricato e chi l'ha già presa dal Play Store
   la reinstalla (9859348). Con il test aperto o la produzione non si può più.
5. **Test interno** con una o due persone: *Testa e rilascia → Test → Test interni*. Senza aver compilato il resto non
   passa dalla revisione; ad app tutta configurata invece sì. La prima volta il link può metterci qualche ora, e per
   due giorni l'app può avere un nome provvisorio (9845334). Chi lo prova deve uscirne prima del test chiuso (riapre lo
   stesso link), altrimenti quello non gli arriva. Non conta per i 14 giorni.
6. **Contenuti app** (*Monitora e migliora → Norme e programmi → Contenuti app*, 9859455): le risposte sono qui sotto.
7. **Store**: *Aumenta il numero di utenti → Presenza nello Store → Impostazioni dello Store* (categoria Sport, email
   del club, sito <https://milanacproclub.vercel.app/assistenza>: la pagina iniziale nomina il gioco) e *Scheda dello Store principale* (testi nella sezione 5, icona 512×512, immagine 1024×500, da 2 a 8
   schermate). Per ogni immagine si dice se è fatta con l'intelligenza artificiale (9866151, 17262077).
8. **Test chiuso**: *Testa e rilascia → Test → Test chiusi → Gestisci canale*. Paesi: Italia e quelli degli account
   dei ragazzi. Tester: *Crea mailing list* con le email degli account Google, poi **spuntala** e *Salva modifiche*.
   *Crea nuova release* → carica l'.aab → Avanti → Salva.
9. **Panoramica della pubblicazione → Invia per la revisione** (9859654): senza questo a Google non arriva niente. Da
   qualche ora a 7 giorni, a volte di più. Mentre controllano non inviare altre modifiche: si torna in coda.
10. A "Pubblicata" copia il link dalla scheda Tester e mandalo: ognuno accetta e installa dal Play Store.
11. **12 persone per 14 giorni**: vale per gli account **personali** creati dopo il 13 novembre 2023 (14151465).
    Almeno 12 persone iscritte al test per 14 giorni di fila, contati da quando ciascuna accetta: chi esce riparte da
    zero. Conviene invitarne 15-20.
12. **Dashboard → Richiedi per la produzione**: tre pagine di domande, sul test, sull'app e su quanto è pronta;
    risposta in genere entro 7 giorni. Poi si spegne la password di iscrizione (sezione 7, seconda lista), e
    *Produzione* → paesi → *Crea nuova release* → *Aggiungi dalla raccolta* → Avanti → Salva → Invia per la revisione.

In tutto almeno 3-5 settimane. Dal 2027 Google vuole uno sviluppatore verificato anche per gli APK installati fuori dal
Play Store ([annuncio](https://developer.android.com/developer-verification)): la chiave dell'APK si può registrare già
adesso nella stessa pagina del punto 3.

#### Dare a Google la chiave del club
Il file cifrato lo prepara il workflow **Chiave per Google Play**, con gli stessi secret del rilascio: niente Java sul
computer, e il `.jks` non si carica mai da nessuna parte. Al computer, con Chrome, tutto di seguito: la chiave pubblica
di Google scade in fretta.

1. Play Console: *Protetto con Play → Protezione del Play Store → Gestisci la firma dell'app di Google Play → Cambia
   chiave* (9842756) → l'opzione con l'archivio chiavi Java (*Java Keystore*). Scarica `encryption_public_key.pem`,
   aprilo con Blocco note o TextEdit e copia tutto. Lo strumento PEPK e il comando mostrati lì non servono.
2. GitHub: Actions → **Chiave per Google Play** → Run workflow → incolla nel campo → Run workflow. **Mai una chiave
   ricevuta da qualcuno**: chi la dà può aprire il file che esce.
3. A spunta verde apri l'esecuzione e sotto *Artifacts* scarica `chiave-google-play.zip`, senza aprirlo.
4. Torna in Play Console, carica quel file, salta la nuova chiave di caricamento (è facoltativa) e premi *Salva*. Se
   dice che la chiave è scaduta, ricomincia dal punto 1.
5. L'impronta SHA-256 della *chiave di firma dell'app* deve cominciare come quella scritta nel riepilogo
   dell'esecuzione. Se è un'altra, Google sta ancora usando la sua.
6. Finito il passaggio, togli il workflow dal repository: chi può scriverci potrebbe usarlo per farsi dare la chiave.

Su Android 17 la firma è cambiata e Google non dice che cosa succede con una chiave nostra: prima di annunciarlo a
tutti prova l'aggiornamento su un telefono con Android 17 che ha già l'APK.

#### Contenuti app: le risposte
| Domanda | Risposta |
|---|---|
| Norme sulla privacy | <https://milanacproclub.vercel.app/privacy> |
| Annunci | No |
| Dettagli di accesso | Sì, una parte dell'app è limitata → *Aggiungi nuove istruzioni*: email e password dell'account di prova e il testo corto in inglese (sezione 6: qui entrano al massimo 500 caratteri) |
| Pubblico di destinazione | 13-15, 16-17 e 18+. Per iscriversi servono 14 anni: non è un'app per bambini |
| App di notizie, ID pubblicità (se compaiono) | No |
| Funzioni finanziarie, app per la salute, app governative | No |
| Autorizzazioni: servizi in primo piano | Compare dopo il primo .aab. Solo **Microfono**, uso *Accesso all'audio in background* o, se manca, le frasi qui sotto; e il link a un video |

**Servizio in primo piano, le frasi**: a che serve: "Chiamata vocale di gruppo avviata dall'utente nella chat del
club". Se parte in ritardo: "Chi entra nella stanza vocale non sente e non viene sentito". Se viene interrotto: "La
chiamata cade a schermo spento e bisogna rientrare a mano". Il video (mezzo minuto, su YouTube non in elenco) si gira
filmando il telefono con un altro telefono: la registrazione dello schermo si ferma quando lo schermo si blocca, e su
certi modelli durante le chiamate. Un canale della chat, le cuffie in alto, *Apri la stanza* (o *Entra nella stanza*, se
c'è già qualcuno); il microfono è già acceso, quindi il suo pulsante non si tocca; due parole, lo schermo che si spegne
e si riaccende, la notifica "Sei nella stanza vocale" che resta (serve il permesso delle notifiche).

**Classificazione dei contenuti** (questionario IARC), categoria *Tutti gli altri tipi di app*:
- violenza, sesso, linguaggio volgare, droghe, gioco d'azzardo: no;
- gli utenti possono comunicare o scambiarsi contenuti: **sì**; possono bloccare altri utenti e segnalare i
  contenuti: **sì**; la chat è moderata: **sì** (il Direttivo riceve le segnalazioni);
- l'app condivide la posizione, permette acquisti digitali o dà premi in denaro: no.

**Sicurezza dei dati**:
- L'app raccoglie dati: sì. Sono criptati in transito: sì. Se chiede anche se si possono cancellare alcuni dati senza
  eliminare l'account, è facoltativa: si lascia vuota.
- Creazione dell'account: *Nome utente e password* e *OAuth*. Indirizzo per eliminare l'account:
  <https://milanacproclub.vercel.app/elimina-account>
- Condivisi con terzi: no. Supabase, Agora, Firebase e GitHub lavorano per conto del club.

| Dato | Raccolto | Obbligatorio |
|---|---|---|
| Nome | sì | sì |
| Indirizzo email | sì | sì |
| ID utente | sì | sì |
| Altre informazioni (anno di nascita, città, nazionalità) | sì | sì (città e nazionalità sono facoltative) |
| Altri messaggi in-app | sì | no |
| Foto e video | sì | no |
| Registrazioni vocali o audio (vocali e replay) | sì | no |
| Altri contenuti generati dagli utenti (presenze, motto, note) | sì | no |
| Interazioni con l'app (fin dove hai letto nella chat) | sì | sì |
| Altre azioni (voti nei sondaggi, reazioni) | sì | no |
| Dati diagnostici (stanza vocale: Agora riceve modello, sistema, rete) | sì | no |
| ID dispositivo o altri ID (notifiche) | **no**, finché Firebase è spento | |

Finalità di tutti: *Funzionalità dell'app*; per nome, email, ID utente, altre informazioni e foto anche *Gestione
dell'account* (sono i dati del profilo); per i dati diagnostici anche *Analisi*. "Foto" e "Video" sono due caselle: si
spuntano tutte e due. Alla domanda "i dati sono elaborati in modo temporaneo?" la risposta è no: la voce della stanza
vocale passa e basta, ma vocali e replay restano sul server per qualche giorno.

## 4. iOS – App Store

1. developer.apple.com → *Identifiers* → App ID `com.milanacproclub.milanac` con le capability
   **Push Notifications** e **Sign in with Apple**.
2. appstoreconnect.apple.com → **Le mie app → +** → nuova app iOS, bundle `com.milanacproclub.milanac`, SKU `milanac`.
3. App Store Connect → *Utenti e accesso* → **Integrazioni → Chiavi API** → genera chiave (ruolo *App Manager*),
   scarica il `.p8` (Issuer ID e Key ID).
4. https://codemagic.io (gratuito: 500 min/mese su Mac) → accedi con GitHub → aggiungi `milanac-app` →
   *Teams → Integrations → App Store Connect* → aggiungi la chiave con il nome **`MILANAC ASC`**.
5. Codemagic → *Code signing identities*: genera/carica il certificato di distribuzione (Codemagic può crearlo
   automaticamente con la chiave API).
6. Avvia il workflow **iOS → TestFlight** (file `codemagic.yaml`): la build arriva su TestFlight.
7. **Accedi con Apple**: chi offre Google deve offrire anche Apple (linea guida 4.8). Si accende su Supabase con un
   interruttore (`docs/SETUP_SUPABASE.md`, punto 6) e il pulsante compare da solo. Provalo su un iPhone vero.
8. App Store Connect → compila la scheda (testi nella sezione 5, risposte qui sotto), scegli la build nella pagina
   della versione, poi **Aggiungi per la revisione** e infine **Invia per la revisione**: sono due passi, dopo il primo
   non è ancora partito niente. Per la privacy, finite le risposte, va premuto **Pubblica** in alto a destra.

#### Scheda e risposte
| Voce | Risposta |
|---|---|
| Schermate iPhone | da 1 a 10, 1206×2622 (la misura di iPhone 17 Pro, l'unica obbligatoria): Apple le adatta agli altri |
| Schermate iPad | da 1 a 10, 2064×2752 (13 pollici): servono perché l'app funziona anche su iPad |
| URL dell'assistenza | <https://milanacproclub.vercel.app/assistenza> |
| URL della privacy | <https://milanacproclub.vercel.app/privacy> |
| Categoria | Sport |
| Prezzo | Gratuita |
| Copyright | l'anno e il nome di chi pubblica, per esempio "2026 Mario Rossi" |
| Diritti sui contenuti | L'app mostra contenuti di terzi: sì (titoli, riassunti e foto delle notizie). Con il sì si dichiara di poterli usare: prima togli le foto e la fonte Reddit dal raccoglitore (`tools/news_fetcher`) |
| Crittografia | Già dichiarata nell'app (`ITSAppUsesNonExemptEncryption`): nessuna domanda |
| Stato di operatore (Unione europea) | *Business* → "This is not a trader account". Lo risponde il titolare dell'account |

**Età**: contenuti generati dagli utenti **sì**, messaggi e chat **sì**, social media no (non c'è un flusso pubblico
di contenuti), controlli dei genitori no, verifica dell'età no (l'app chiede l'anno ma non lo controlla), accesso
libero al web no, pubblicità no, gare e concorsi **frequenti** (partite e tornei), le voci nuove su posizione condivisa
e incontri no (entro il 12 gennaio 2027), tutto il resto "nessuno". Poi alza l'età a **16+** (*Scegli una
classificazione più alta*): i Termini chiedono 14 anni e Apple vuole un'età che li rispetti; 13+ non basta.

**Privacy dell'app** (le stesse voci di `ios/Runner/PrivacyInfo.xcprivacy`; se cambia una cambia l'altra):
nome, indirizzo email, ID utente, ID dispositivo, foto o video, dati audio, messaggi email o di testo, altri
contenuti dell'utente, interazione con il prodotto (fin dove hai letto), altri dati diagnostici (stanza vocale), altri
dati (anno di nascita, città, nazionalità). Per ognuno: *Funzionalità dell'app*, **collegato all'identità**,
**nessun tracciamento**.

### iPhone con TestFlight (consigliato: niente UDID)

I ragazzi installano l'app **TestFlight** dall'App Store e poi MILANAC con un invito via email o
con il **link pubblico**, fino a 10.000 persone. Gli aggiornamenti arrivano da soli. Ogni build
dura 90 giorni. Il workflow **TestFlight** usa la stessa chiave API del workflow iPhone
(`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`): nessun secret in più.

1. **Una volta sola**: appstoreconnect.apple.com → **App → + → Nuova app**, piattaforma iOS,
   bundle ID `com.milanacproclub.milanac`, nome MILANAC Pro Club. La chiave API non può crearla. Oggi lì l'app si chiama
   "MilanAc", che si legge come Milan AC: il nome si cambia in *Informazioni sull'app*.
2. **Una volta sola, per i tester esterni**: App Store Connect → l'app → **TestFlight → Informazioni sul test**
   (*Test Information*, nella colonna di sinistra): spunta *Accesso obbligatorio* e scrivi email e password
   dell'**account di prova** (sezione 6), con le note in inglese; controlla che ci sia il **contatto** per Apple (nome,
   cognome, telefono con +39, email). Descrizione, email per i commenti e indirizzo della privacy li scrive il
   workflow, se sono vuoti.
3. **GitHub → Actions → TestFlight → Run workflow** (*nuova build*). Il workflow sceglie un numero di build nuovo,
   compila, carica, aspetta che Apple elabori la build (10-30 minuti), la mette nel gruppo esterno **Club** (lo crea con
   il link pubblico attivo), scrive il **Cosa testare** (il testo del campo *novita*, o uno standard dove manca:
   scrivilo sempre) e la manda alla revisione beta. Apple dice: metà delle app in 24 ore, nove su dieci in 48. Le build
   dopo la prima, della stessa versione, di solito non la ripetono.
   - **stato** legge soltanto e dice a che punto è: le ultime build, i gruppi di tester, i campi ancora vuoti (solo i
     nomi, mai i valori). Si può lanciare quando si vuole, dura un minuto.
   - **solo revisione** rimanda ad Apple una build già caricata, senza ricompilare: serve dopo aver compilato i campi
     che mancavano.
   TestFlight avvisa i tester interni a **ogni** build caricata: caricane una sola, quando è definitiva. Le prove
   prima si fanno con l'IPA o con il workflow *iPhone*.
4. **Il link**: quando la build è verde (*In test*), TestFlight → gruppo **Club** → *Link pubblico* → copia e mandalo ai
   ragazzi. Prima dell'approvazione chi lo apre legge "Al momento non si accettano nuovi tester". Si apre dall'iPhone,
   installa TestFlight se manca e poi MILANAC. Il workflow non lo stampa nei log (sono pubblici). In alternativa si
   aggiungono le email nel gruppo.
5. Se la build è verde ma i ragazzi non la ricevono, premi **Avvisa i tester**. Se è **Rifiutata**, il motivo è in
   *Generali → App Review*: si risponde lì, e di solito serve una build nuova.

Senza le informazioni del passo 2 il workflow carica comunque la build e avvisa: i **tester
interni** (gli utenti del team su App Store Connect, fino a 100, senza revisione) la vedono subito, se il loro gruppo
ha la distribuzione automatica. Chi è tester interno non può essere anche esterno.

### iPhone senza App Store (ad hoc, con gli UDID)

Per far provare l'app ai membri senza App Store né TestFlight: i loro iPhone (UDID) si registrano
sull'account sviluppatore, GitHub compila un IPA firmato per quei telefoni (workflow **iPhone**) e un
sito come [Diawi](https://www.diawi.com) dà il link per installarlo da Safari. Massimo 100 iPhone
l'anno. Il repository è pubblico: gli UDID stanno solo nei secret, mai nei file.

**Modo semplice (consigliato): chiave API di App Store Connect.** Il workflow fa tutto da solo:
registra gli iPhone, crea l'identificativo `com.milanacproclub.milanac` se manca, firma con il
certificato di distribuzione gestito da Apple e il profilo Ad Hoc che Xcode crea con tutti gli iPhone
registrati.

1. appstoreconnect.apple.com → **Utenti e accesso → Integrazioni → App Store Connect API → Chiavi del
   team → +**: nome `GitHub MILANAC`, accesso **Admin** → *Genera*. Scarica il file `.p8` (si scarica
   una volta sola) e copia **ID chiave** e **ID emittente** (Issuer ID, in alto nella pagina).
2. **UDID**: ogni membro apre da Safari sull'iPhone un sito come <https://udid.tech>, installa il
   profilo che propone (Impostazioni → Profilo scaricato) e ti manda il codice UDID.
3. GitHub → *Settings → Secrets and variables → Actions → New repository secret*:
   - `ASC_KEY_ID`: l'ID chiave;
   - `ASC_ISSUER_ID`: l'ID emittente;
   - `ASC_KEY_P8`: il contenuto del file `.p8` (aprilo con TextEdit e incolla tutto, righe
     `BEGIN`/`END PRIVATE KEY` comprese);
   - `IOS_DISPOSITIVI`: una riga per iPhone, `Nome;UDID` (per esempio `Fabio;00008110-001A2B3C4D5E6F70`).
4. GitHub → *Actions → iPhone → Run workflow*: nella release
   [App per iPhone](https://github.com/lukerondo/milanac-app/releases/tag/iphone-di-prova) esce
   `MILANAC.ipa`, firmato per tutti gli iPhone registrati.
5. Carica `MILANAC.ipa` su Diawi (circa 32 MB: l'account gratuito accetta fino a 50 MB) e manda il
   link: si apre da **Safari** sull'iPhone → *Installa*. Valgono anche gli iPhone già registrati
   sull'account da prima (developer.apple.com → *Devices*).
6. **Nuovo membro**: aggiungi la sua riga al secret `IOS_DISPOSITIVI`, rilancia il workflow e ricarica
   l'IPA su Diawi. Il workflow si ferma con un errore se il profilo non comprende tutti gli iPhone
   registrati.

**In alternativa, certificato e profilo fatti a mano** su developer.apple.com (*Devices*, certificato
**Apple Distribution** esportato in `.p12` dal Portachiavi, profilo **Ad Hoc** con tutti i dispositivi)
e tre secret: `IOS_CERTIFICATO_P12` e `IOS_PROFILO_ADHOC` (i file in base64: `base64 -i FILE | pbcopy`
dal Terminale) e `IOS_CERTIFICATO_PASSWORD`. Se ci sono, il workflow usa questi.

Senza nessun secret il workflow pubblica `MILANAC-non-firmato.ipa`, da firmare con il proprio
certificato e profilo (per esempio con gli strumenti o i siti che firmano l'IPA per gli UDID).

## 5. Testi per gli store

Niente marchi di altri, né nei testi né nelle parole chiave né nelle schermate: nomi di giochi, di console, di
squadre vere, stadi. E niente "ufficiale": è la parola che fa pensare a un'app di un club professionistico
(linee guida Apple 2.3.7, 4.1 e 5.2.1). Se il nome venisse contestato lo stesso, tienine pronto uno di riserva.

**Nome** (30 caratteri al massimo): MILANAC Pro Club
**Sottotitolo iPhone** (30): Presenze, partite e carte
**Descrizione breve Google** (80): Presenze, partite, chat e carte dei giocatori del nostro club di calcio online.
**Parole chiave iPhone** (100): calcio,esports,squadra,formazione,torneo,rosa,chat,allenamento,tattica,lavagna,classifica,trofei
**Categoria**: Sport

**Descrizione**:
> MILANAC Pro Club è l'app con cui il nostro club di calcio online si organizza: chi c'è stasera, con chi si
> gioca, chi parte titolare.
>
> STASERA
> • Rispondi alla serata in un attimo: ci sono, arrivo tardi, non ci sono
> • Il promemoria arriva prima della chiusura, solo a chi non ha ancora risposto
>
> PARTITE
> • Calendario di partite, allenamenti e riunioni
> • Risultati con marcatori, foto e clip, e la locandina da condividere
> • Formazione sul campo, con il tuo ruolo di stasera
>
> LA TUA CARTA
> • Una carta con la tua foto, il tuo ruolo e i tuoi numeri nel club
> • Carte speciali per i momenti da ricordare
>
> INSIEME
> • Chat del club, messaggi vocali e stanza vocale
> • Lavagna tattica con voce e mosse
> • La bacheca dei trofei, stagione per stagione
>
> COME SI ENTRA
> Scarichi l'app e ti iscrivi. Se ti chiede la password del club, te la dà il Direttivo. Poi un suo membro accetta la
> tua richiesta. Bisogna avere almeno 14 anni.
>
> L'app è gratuita e senza pubblicità, fatta da un gruppo di amici. Non siamo affiliati a squadre professionistiche,
> case di videogiochi, console o organizzatori di tornei.

**Schermate**: nell'ordine Home, Presenze, La tua carta, Formazione, Carte speciali, Partita, Chat, Albo d'oro, con una
frase breve sopra ("La tua serata in un tocco", "Chi c'è stasera?", "La formazione in campo"). Si fanno in demo, con
giocatori e avversari inventati o con il permesso di chi si vede, e senza notizie di altri siti. Vanno rifatte quando
l'app cambia aspetto.

## 6. L'account per i revisori

Apple e Google provano l'app da soli: devono poter entrare, altrimenti la rifiutano. Serve una volta sola, e vale
anche per TestFlight.

1. Prima sistema quello che i revisori leggeranno (sezione 7: posta, regolamento, parole non ammesse): ogni nuova
   versione del regolamento ferma tutti finché non la riaccettano, questo account compreso.
2. Iscriviti dall'app con un'email del club diversa dalla tua (per esempio `milanacproclub+revisione@gmail.com`:
   i messaggi arrivano alla stessa casella) e la password di iscrizione del club; apri il link di conferma, completa i
   tre passi come **Giocatore** e accetta il regolamento.
3. **Accettalo** dalla Sala Direttivo → Rosa e squadre.
4. Rientra con quell'account: si deve aprire la Home, e in chat ci dev'essere qualche messaggio **di altri** ("Segnala"
   e "Blocca" compaiono solo su quelli).
5. Scrivi email e password in App Store Connect (*TestFlight → Informazioni sul test*, e per l'App Store
   *Informazioni per la revisione*) e in Play Console (*Contenuti app → Dettagli di accesso*). **Mai nel repository**: è
   pubblico.
6. Lascialo nella rosa e non cambiargli la password finché l'app è negli store: ricontrollano a ogni aggiornamento.

Se l'email di conferma non arriva: `docs/SETUP_SUPABASE.md`, punto 7.

Note per la revisione, da incollare (se *Continua con Apple* resta spento, via "and Apple" dall'ultima riga):
> The app organizes an amateur online football club: attendance, matches, lineups, chat. Every new member has to be
> approved by a manager (during the test phase, sign-up also asks for a club password); until then they see a "pending"
> page. Please use the demo account below: it is already approved and shows every feature a player has.
>
> User-generated content: long-press a chat message written by someone else to report it or to block its author; you can
> also report or block from the ⋮ menu on a person's card. Reports reach the club managers, who answer within 24 hours,
> and a list of banned words filters the chat.
>
> Account deletion: tap the profile photo (top right), then the gear icon, scroll to the bottom and tap "Elimina il mio
> account". On iPad in landscape, and on 13-inch iPads, the gear icon is at the bottom of the left menu.
>
> Attendance for tonight closes at 18:30 Italian time, Monday to Friday; after that you can still answer for the
> following evenings. The voice room uses the microphone only after the user joins it. Name and year of birth are asked
> to check the minimum age (14) and so that the managers recognize the person.
>
> We are a group of friends, not affiliated with any professional club or game publisher. Services used: Supabase
> (data), Agora (voice room), GitHub (a temporary server removes the background from profile photos and does not keep
> them), Google and Apple sign-in. No regional differences.

Per Play Console, dove entrano al massimo 500 caratteri:
> Club app. A manager has to approve every new member, so please use this demo account: it is already approved and shows
> everything a player sees. Report or block: long-press another person's chat message, or use the ⋮ menu on a person's
> card. Delete account: profile photo (top right), gear icon, then "Elimina il mio account" at the bottom. Voice room:
> open a chat channel and tap the headphones icon. Attendance for tonight closes at 18:30 Italian time.

Per l'App Store aggiungi i modelli di iPhone e le versioni di iOS su cui l'app è stata provata, e un breve video della
Sala Direttivo (l'account di prova è di un giocatore e non la vede).

## 7. Prima di inviare: la lista
Prima di tutto, anche per i test:
- [ ] Le **email arrivano**: senza un servizio di posta collegato Supabase scrive solo a chi fa parte del progetto
      (`docs/SETUP_SUPABASE.md`, punto 7). Iscriviti con un indirizzo mai usato e prova "Password dimenticata".
- [ ] Su iPhone c'è **Continua con Apple**, e su un iPhone vero porta dentro l'app (`docs/SETUP_SUPABASE.md`, punto 6).
- [ ] Il **regolamento** (Club → Regolamento e Storia, la matita) non nomina altri: "AC MILAN CLUB", "AC MILAN PRO
      CLUB", "ufficiale", "selezioni", e nella Storia via AC MILAN e "il più fedele possibile all'originale". Le
      correzioni al regolamento restano una bozza finché non premi **PUBBLICA**; poi lo riaccettano tutti.
- [ ] La **lista delle parole non ammesse** (Sala Direttivo → Moderazione) non è vuota: all'inizio lo è, e Apple chiede
      un filtro.
- [ ] La **password del Direttivo** non è più la prima, che è scritta nella storia pubblica di questo repository.
- [ ] L'account per i revisori entra, vede le partite e la chat ha messaggi di altri.
- [ ] La pagina della privacy online ha la stessa data di `assets/legal/privacy.md`: il sito si ripubblica a mano
      (`docs/SITO.md`).
- [ ] Il pacchetto viene da *Rilascio Android* o *TestFlight*: all'apertura si vedono solo striscioni e fumo rosso.

Prima di aprire l'app a tutti:
- [ ] La **password di iscrizione** è spenta (`docs/SETUP_SUPABASE.md`, punto 8b) e l'approvazione dei nuovi iscritti è
      accesa: si entra comunque solo quando il Direttivo accetta la richiesta.
- [ ] La **stanza vocale** è stata provata su un telefono vero, anche con lo schermo spento.
- [ ] Le schermate sono quelle della versione che si invia.

Durante la revisione: non rifiutare richieste d'ingresso di sconosciuti (può essere un revisore che si iscrive da solo)
e guarda Moderazione ogni giorno.

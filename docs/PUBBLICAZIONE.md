# Pubblicazione su Google Play e App Store

Identificativo dell'app (Android e iOS): **`com.milanacproclub.milanac`**
Nome sotto l'icona: **MILANAC** · Nome negli store: **MILANAC Pro Club**
Versione: in `pubspec.yaml` (`version:`), quella che legge chi installa. Il numero di build lo mette la data
(`tools/numero_build.sh`): cresce a ogni compilazione e gli store non lo rifiutano mai come "già usato".

**Che cosa vuole il club**: chiunque può scaricare l'app e iscriversi; nel club si entra quando un membro del
Direttivo accetta la richiesta. Va detto così ovunque, nei testi e ai revisori: un'app che si presenta come
"riservata ai soci" per Apple è un'app privata, e la rifiuta dallo store pubblico (linea guida 3.2).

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
   (Key ID e Team ID). Le app dei workflow *iPhone* e *TestFlight* per ora non ricevono le push:
   l'archivio non firmato non porta il permesso `aps-environment`, che va rimesso nella firma
   prima dell'esportazione quando si attivano. Fino ad allora su quegli iPhone il token non
   arriva e restano i promemoria del telefono.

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
3. Nell'app è presente **Elimina il mio account** (richiesto da Apple) – Impostazioni → Account.
   Google Play chiede anche una pagina web per chi non ha più l'app:
   https://milanacproclub.vercel.app/elimina-account (`sito/elimina-account.html`). Chi scrive da lì
   si cancella dalla Rosa con "Elimina l'account", entro 30 giorni; poi gli si risponde.
4. **Servizio in primo piano di tipo microfono** (stanza vocale con lo schermo spento): su Google
   Play va dichiarato in *Play Console → Contenuti dell'app → Servizi in primo piano* scegliendo
   "Microfono" e spiegando l'uso ("chiamata vocale di gruppo avviata dall'utente nella chat del
   club"). Su iOS la modalità *audio* in background è già nell'Info.plist.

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
Actions → **Rilascio Android** → Run workflow → scarica l'artifact `milanac-android-N` (file `.aab`).

### Play Console
1. **Crea app** → nome "MILANAC Pro Club", lingua italiano, App, Gratuita.
2. **Scheda dello store**: testi nella sezione 5, icona 512×512 (`assets/icon/icon.png` ridimensionata),
   immagine in primo piano 1024×500, da 2 a 8 schermate del telefono.
3. **Contenuti dell'app**: le risposte sono qui sotto.
4. **Test chiuso**: carica l'.aab. ⚠️ Gli account sviluppatore **personali** creati dopo il 13 novembre 2023
   devono fare un test chiuso con **almeno 12 tester iscritti per 14 giorni di fila** prima di chiedere la
   produzione: invita i giocatori del club (serve l'email con cui usano il Play Store). Conviene caricare
   presto il primo pacchetto: i 14 giorni partono da lì.
5. Dopo i 14 giorni: *Richiedi accesso alla produzione*, poi **Produzione** → nuova release → revisione.

⚠️ **Chi ha già l'APK di prova.** Se non gli si dà la nostra, Google firma l'app del Play Store con una chiave
sua: con due firme diverse non si installa sopra l'APK, e ognuno deve prima disinstallarlo. Per evitarlo dagli una
copia della nostra (`upload-keystore.jks`): *Protetta con Play → Distribuzione sul Play Store → Firma dell'app →
Cambia chiave*, e segui le istruzioni della pagina. Si può fare solo **prima** della prima release in test aperto o in
produzione ([guida di Google](https://support.google.com/googleplay/android-developer/answer/9842756)).

Dal 2027 Google vuole uno sviluppatore verificato anche per gli APK installati fuori dal Play Store
([annuncio](https://developer.android.com/developer-verification)): con l'app sul Play Store gli APK di prova
servono solo a provare una versione prima degli altri.

#### Contenuti dell'app: le risposte
| Domanda | Risposta |
|---|---|
| Norme sulla privacy | <https://milanacproclub.vercel.app/privacy> |
| Annunci | No |
| Accesso all'app | Alcune funzioni sono limitate: email e password dell'account di prova (sezione 6) |
| Pubblico di destinazione | 13-15, 16-17 e 18+. Per iscriversi servono 14 anni: non è un'app per bambini |
| App di notizie | No |
| ID pubblicità | No, l'app non lo usa |
| Funzioni finanziarie, app per la salute, app governative | No |
| Servizi in primo piano | Solo **Microfono**, con un video di mezzo minuto: apri la chat, entri nella stanza vocale, spegni lo schermo, resta la notifica "Sei nella stanza vocale". Testo: "Chiamata vocale di gruppo avviata dall'utente nella chat del club" |

**Stato di operatore commerciale** (*Gestisci account → Dettagli account*, una volta sola, entro il 1° febbraio 2027):
"Non sono un operatore". Il club non vende niente, e così telefono e indirizzo non finiscono sulla scheda dell'app.

**Classificazione dei contenuti** (questionario IARC), categoria *Tutti gli altri tipi di app*:
- violenza, sesso, linguaggio volgare, droghe, gioco d'azzardo: no;
- gli utenti possono comunicare o scambiarsi contenuti: **sì**; possono bloccare altri utenti e segnalare i
  contenuti: **sì**; la chat è moderata: **sì** (il Direttivo riceve le segnalazioni);
- l'app condivide la posizione, permette acquisti digitali o dà premi in denaro: no.

**Sicurezza dei dati**:
- L'app raccoglie dati: sì. Sono criptati in transito: sì. Si può chiedere di eliminarli: sì.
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
| Registrazioni vocali o sonore (vocali e replay) | sì | no |
| Altri contenuti generati dagli utenti (presenze, motto, note) | sì | no |
| ID dispositivo o altri ID (notifiche) | sì, solo con Firebase acceso | no |

Finalità di tutti: *Funzionalità dell'app*; per nome, email e ID utente anche *Gestione dell'account*. Alla domanda
"i dati sono elaborati in modo temporaneo?" la risposta è no: la voce della stanza vocale passa e basta, ma vocali e
replay restano sul server per qualche giorno.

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
7. App Store Connect → compila la scheda (testi nella sezione 5, risposte qui sotto) e invia per la revisione.

#### Scheda e risposte
| Voce | Risposta |
|---|---|
| Schermate iPhone | da 1 a 10, 1206×2622 (la misura di iPhone 17 Pro, l'unica obbligatoria): Apple le adatta agli altri |
| Schermate iPad | da 1 a 10, 2064×2752 (13 pollici): servono perché l'app funziona anche su iPad |
| URL dell'assistenza | <https://milanacproclub.vercel.app> |
| URL della privacy | <https://milanacproclub.vercel.app/privacy> |
| Categoria | Sport |
| Prezzo | Gratuita |
| Diritti sui contenuti | L'app mostra contenuti di terzi: sì (titoli e link delle notizie) |
| Crittografia | Già dichiarata nell'app (`ITSAppUsesNonExemptEncryption`): nessuna domanda |
| Stato di operatore (Unione europea) | Non sono un operatore |

**Età**: contenuti generati dagli utenti **sì**, messaggi e chat **sì**, social media no (non c'è un flusso pubblico
di contenuti), controlli dei genitori no, accesso libero al web no, pubblicità no, tutto il resto "nessuno". Poi alza
l'età a **13+** (*Scegli una classificazione più alta*): per iscriversi servono 14 anni.

**Privacy dell'app** (le stesse voci di `ios/Runner/PrivacyInfo.xcprivacy`; se cambia una cambia l'altra):
nome, indirizzo email, ID utente, ID dispositivo, foto o video, dati audio, messaggi email o di testo, altri
contenuti dell'utente, altri dati (anno di nascita, città, nazionalità). Per ognuno: *Funzionalità dell'app*,
**collegato all'identità**, **nessun tracciamento**.

### iPhone con TestFlight (consigliato: niente UDID)

I ragazzi installano l'app **TestFlight** dall'App Store e poi MILANAC con un invito via email o
con il **link pubblico**, fino a 10.000 persone. Gli aggiornamenti arrivano da soli. Ogni build
dura 90 giorni. Il workflow **TestFlight** usa la stessa chiave API del workflow iPhone
(`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`): nessun secret in più.

1. **Una volta sola**: appstoreconnect.apple.com → **App → + → Nuova app**, piattaforma iOS,
   bundle ID `com.milanacproclub.milanac`, nome MILANAC. La chiave API non può crearla.
2. **Una volta sola, per i tester esterni**: App Store Connect → l'app → **TestFlight →
   Informazioni sul test**: il **contatto** per Apple (nome, cognome, telefono, email) e un
   **account di prova** (sezione 6), perché l'app chiede l'accesso. Descrizione, email per i
   commenti e indirizzo della privacy li scrive il workflow, se sono vuoti.
3. **GitHub → Actions → TestFlight → Run workflow** (*nuova build*). Il workflow sceglie un numero
   di build nuovo, compila, carica, aspetta che Apple elabori la build (10-30 minuti), la mette
   nel gruppo esterno **Club** (lo crea con il link pubblico attivo), scrive il **Cosa testare**
   (il testo del campo *novita*, o uno standard dove manca: per i tester esterni Apple lo vuole)
   e la manda alla revisione beta. La prima revisione di solito richiede meno di un giorno, le
   successive spesso sono immediate.
   - **stato** legge soltanto e dice a che punto è: le ultime build, i gruppi di tester, i campi
     ancora vuoti (solo i nomi, mai i valori). Si può lanciare quando si vuole, dura un minuto.
   - **solo revisione** rimanda ad Apple una build già caricata, senza ricompilare: serve dopo
     aver compilato i campi che mancavano.
4. **Il link**: TestFlight → gruppo **Club** → *Link pubblico* → copia e mandalo ai ragazzi. Si
   apre dall'iPhone, installa TestFlight se manca e poi MILANAC. Il workflow non lo stampa nei log
   (sono pubblici). In alternativa si aggiungono le email nel gruppo.

Senza le informazioni del passo 2 il workflow carica comunque la build e avvisa: i **tester
interni** (gli utenti del team su App Store Connect, fino a 100, senza revisione) la vedono subito.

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
> • Rispondi alla serata con un tocco: ci sono, arrivo tardi, non ci sono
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
> Scarichi l'app, ti iscrivi e un membro del Direttivo accetta la tua richiesta. Bisogna avere almeno 14 anni.
>
> L'app è gratuita e senza pubblicità, fatta da un gruppo di amici. Non siamo affiliati a squadre professionistiche,
> case di videogiochi, console o organizzatori di tornei.

**Schermate**: nell'ordine Home, Presenze, La tua carta, Formazione, Carte speciali, Partita, Chat, Bacheca, con una
frase breve sopra ("La tua serata in un tocco", "Chi c'è stasera?", "La formazione in campo"). Si fanno in demo, con
giocatori e avversari inventati o con il permesso di chi si vede, e senza notizie di altri siti. Vanno rifatte quando
l'app cambia aspetto.

## 6. L'account per i revisori

Apple e Google provano l'app da soli: devono poter entrare, altrimenti la rifiutano. Serve una volta sola, e vale
anche per TestFlight.

1. Iscriviti dall'app con un'email del club diversa dalla tua (per esempio `milanacproclub+revisione@gmail.com`:
   i messaggi arrivano alla stessa casella), completa i tre passi come **Giocatore** e accetta il regolamento.
2. **Accettalo** dalla Sala Direttivo → Rosa e squadre.
3. Scrivi email e password in App Store Connect (*Informazioni per la revisione* e *TestFlight → Informazioni sul
   test*) e in Play Console (*Contenuti dell'app → Accesso all'app*). **Mai nel repository**: è pubblico.
4. Lascialo nella rosa finché l'app è negli store: ricontrollano a ogni aggiornamento.

Note per la revisione, da incollare:
> The app organizes an amateur online football club: attendance, matches, lineups, chat. Anyone can download it and
> sign up; a club manager then approves each request, so new accounts wait on a "pending" page. The demo account
> below is already approved and shows every feature a player has. User-generated content: long-press a chat message to
> report it or to block its author; reports reach the club managers, who answer within 24 hours. Account deletion:
> profile photo → Impostazioni → "Elimina il mio account". The voice room uses the microphone only after the user
> joins it.

## 7. Prima di inviare: la lista
- [ ] La **password di iscrizione** è spenta (Impostazioni → Password di iscrizione): entra comunque solo chi accetta
      il Direttivo, e così chi scarica l'app dallo store può davvero iscriversi.
- [ ] Le **email arrivano**: iscriviti con un indirizzo mai usato e prova "Password dimenticata". Senza un servizio
      di posta collegato, Supabase scrive solo a chi fa parte del progetto (`docs/SETUP_SUPABASE.md`, punto 7).
- [ ] Il **video d'apertura** non mostra maglie, stemmi, stadi o immagini di gioco di altri.
- [ ] Nel **regolamento** il party e il canale si chiamano ancora "AC MILAN CLUB" e "AC MILAN PRO CLUB": cambia nome a
      loro e al testo (Club → Regolamento e storia → *Modifica il regolamento*; tutti lo dovranno riaccettare), oppure
      lascialo sapendo che un revisore può contestarlo.
- [ ] La **stanza vocale** è stata provata su un telefono vero, anche con lo schermo spento.
- [ ] L'account per i revisori entra, vede le partite e la chat ha qualche messaggio.
- [ ] Le schermate sono quelle della versione che si invia.

# Pubblicazione su Google Play e App Store

Identificativo dell'app (Android e iOS): **`com.milanacproclub.milanac`**
Nome: **MILANAC** · Versione: in `pubspec.yaml` (`version: 1.0.0+1`)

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
2. **URL dell'informativa privacy** da mettere negli store: <https://milanacproclub.vercel.app/privacy>.
   La pagina (`sito/privacy.html`) si genera da `assets/legal/privacy.md` con
   `python3 tools/web/privacy_page.py`; la CI controlla che sia aggiornata. La stessa
   informativa è nell'app: foto in alto a destra → Impostazioni → **Privacy**.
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
2. **Scheda dello store**: testi qui sotto, icona 512×512 (`assets/icon/icon.png` ridimensionata),
   grafica in primo piano 1024×500, almeno 2 screenshot del telefono.
3. **Contenuti dell'app**: informativa privacy (link Gist), nessuna pubblicità, classificazione dei contenuti
   (questionario), pubblico di destinazione (13+ consigliato), **Sicurezza dei dati** (vedi sotto).
4. **Test chiuso**: carica l'.aab. ⚠️ Gli account sviluppatore personali creati dopo novembre 2023 devono
   fare un test chiuso con **almeno 12 tester per 14 giorni consecutivi** prima di poter pubblicare in
   produzione: invita i giocatori del club come tester (via email Google).
5. Dopo i 14 giorni: **Produzione** → nuova release → invia per la revisione.

Sicurezza dei dati (risposte):
- Raccoglie: nome, email, anno di nascita, foto e video, messaggi in-app, registrazioni audio (vocali della
  chat e replay della lavagna, che scadono), ID dispositivo per le notifiche. La stanza vocale passa da Agora
  in tempo reale e non viene registrata.
- Finalità: funzionalità dell'app, gestione account. Nessuna condivisione con terze parti per pubblicità.
- Dati criptati in transito: sì. L'utente può chiedere l'eliminazione: sì (dall'app).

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
7. App Store Connect → compila la scheda (testi sotto, screenshot 6,7" e 6,5"), **Privacy dell'app**,
   URL privacy, e invia per la revisione.

⚠️ **Account per i revisori Apple**: l'app è riservata ai membri del club (registrazione in tre passi e
regolamento da accettare). Crea un account di prova con email e password, completa la registrazione come
*Giocatore* e accetta il regolamento, poi **accettalo dalla Sala Direttivo** (Rosa e squadre → Accetta: i
nuovi giocatori entrano solo dopo l'approvazione del Direttivo). Scrivi email e password nelle **Note per la
revisione** di App Store Connect (idem nella sezione *Accesso all'app* della Play Console), con una riga che
spiega che l'app è riservata ai membri del club e che l'ingresso lo approva il Direttivo. Finita la revisione,
toglilo dalla Rosa.

### iPhone con TestFlight (consigliato: niente UDID)

I ragazzi installano l'app **TestFlight** dall'App Store e poi MILANAC con un invito via email o
con il **link pubblico**, fino a 10.000 persone. Gli aggiornamenti arrivano da soli. Ogni build
dura 90 giorni. Il workflow **TestFlight** usa la stessa chiave API del workflow iPhone
(`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`): nessun secret in più.

1. **Una volta sola**: appstoreconnect.apple.com → **App → + → Nuova app**, piattaforma iOS,
   bundle ID `com.milanacproclub.milanac`, nome MILANAC. La chiave API non può crearla.
2. **Una volta sola, per i tester esterni**: App Store Connect → l'app → **TestFlight →
   Informazioni sul test**: email per i commenti, descrizione, contatto per Apple e un **account
   di prova** (email e password di un account già iscritto al club: Apple deve poter entrare,
   e la registrazione chiede la password di iscrizione).
3. **GitHub → Actions → TestFlight → Run workflow**. Il workflow sceglie un numero di build
   nuovo, compila, carica, aspetta che Apple elabori la build (10-30 minuti), la mette nel gruppo
   esterno **Club** (lo crea con il link pubblico attivo) e la manda alla revisione beta. La prima
   revisione di solito richiede meno di un giorno, le successive spesso sono immediate.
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

**Nome**: MILANAC Pro Club
**Sottotitolo / breve descrizione (80 car.)**: L'app ufficiale del MILANAC Pro Club: rosa, partite, presenze e trofei.

**Descrizione**:
> L'app ufficiale del MILANAC Pro Club, il club rossonero di EA SPORTS FC Pro Clubs. Milano siamo noi!
>
> • Notizie su tornei FVPA, aggiornamenti di FC 27, Ultimate Team e Pro Clubs, con avviso quando esce un nuovo aggiornamento del gioco
> • Rosa completa con ruoli e data di ingresso
> • Formazione sul campo stile San Siro
> • Calendario di partite, allenamenti e riunioni
> • Risultati con gol, foto e highlights delle partite
> • Albo d'oro con la bacheca dei trofei stagione per stagione
> • Presenze della serata, con orario di arrivo e storico
> • Regolamento e storia del club
>
> L'accesso è riservato ai membri del club: ci si registra e si accetta il regolamento del club.

**Parole chiave (iOS)**: pro club, fc 27, ea fc, fvpa, clubs, milan, squadra, presenze, formazione
**Categoria**: Sport

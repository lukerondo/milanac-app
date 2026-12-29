# Configurazione Supabase – progetto MILANAC

Progetto: `https://bxtnvgnxfyzwamfdnmkx.supabase.co`
**URL di callback** da usare in TUTTI i provider (Google, Microsoft, Yahoo, Apple):

```
https://bxtnvgnxfyzwamfdnmkx.supabase.co/auth/v1/callback
```

## 1. Database (automatico, tramite GitHub)
Le tabelle vengono create dal workflow **Database** di GitHub Actions.

**Modo consigliato – token personale:**
1. https://supabase.com/dashboard/account/tokens → **Generate new token** → nome `GitHub milanac` → copia il token (`sbp_…`).
2. GitHub → milanac-app → Settings → Secrets and variables → Actions → New repository secret:
   nome `SUPABASE_ACCESS_TOKEN`, valore il token.
3. Actions → **Database** → Run workflow.

**In alternativa – password del database:**
1. Dashboard Supabase → pulsante **Connect** in alto → scheda **Connection String** → metodo **Session pooler**
   → copia l'URI, tipo `postgresql://postgres.bxtnvgnxfyzwamfdnmkx:[YOUR-PASSWORD]@aws-…pooler.supabase.com:5432/postgres`.
2. Sostituisci `[YOUR-PASSWORD]` con la password del database (se non la ricordi: **Project Settings → Database →
   Reset database password**).
3. GitHub → repository **milanac-app** → **Settings → Secrets and variables → Actions → New repository secret**:
   nome `SUPABASE_DB_URL`, valore l'URI completo con la password.
4. **Actions → Database → Run workflow**. Nel log compare `✓` per ogni file applicato.
   Le migrazioni future si applicano da sole quando arrivano su `main`; quelle già eseguite vengono saltate.

In alternativa, a mano: SQL Editor → incolla ed esegui in ordine i file di `supabase/migrations/`.

## 2. URL dell'app
**Authentication → URL Configuration → Redirect URLs** → *Add URL*:
```
com.milanacproclub.milanac://login-callback
```
Per la web app (`docs/SITO.md`) servono anche `https://milanacproclub.vercel.app/app/` e
`https://milanacproclub.vercel.app/app`: li aggiunge da solo il workflow **Database**
(`tools/db/auth_urls.py`, con il secret `SUPABASE_ACCESS_TOKEN`). Senza quel secret vanno
aggiunti a mano qui.

L'app chiede al server quali accessi sono attivi (`/auth/v1/settings`) e mostra solo quei
pulsanti: appena ne attivi uno compare da solo, senza una versione nuova. Fa eccezione Yahoo (punto 5).

## 3. Google
1. https://console.cloud.google.com → nuovo progetto "MILANAC"
2. *API e servizi → Schermata consenso OAuth* → Esterno, nome app "MILANAC Pro Club", la tua email
3. *Credenziali → Crea credenziali → ID client OAuth* → tipo **Applicazione web**
   - URI di reindirizzamento autorizzati: l'URL di callback sopra
4. Copia **Client ID** e **Client secret** → Supabase → *Authentication → Providers → Google* → abilita e incolla.

## 4. Microsoft (Hotmail / Outlook / Live)
1. https://portal.azure.com → **Microsoft Entra ID → Registrazioni app → Nuova registrazione**
   - Nome "MILANAC Pro Club"
   - Tipi di account: **Account in qualsiasi directory organizzativa e account Microsoft personali**
   - URI di reindirizzamento (Web): l'URL di callback sopra
2. *Certificati e segreti → Nuovo segreto client* → copia il **Valore**
3. Supabase → *Providers → Azure* → abilita: **Application (client) ID**, **Secret Value**,
   Azure Tenant URL: `https://login.microsoftonline.com/common`

## 5. Yahoo
1. https://developer.yahoo.com/apps/ → *Create an App*
   - Redirect URI: l'URL di callback sopra
   - API Permissions: **OpenID Connect Permissions** → Email, Profile
2. Supabase → *Authentication → Providers* → **Add custom provider** (OIDC)
   - Identificativo: `yahoo`  (l'app lo chiama `custom:yahoo`)
   - Issuer URL: `https://api.login.yahoo.com`
   - Client ID e Client Secret dell'app Yahoo
   - Scopes: `openid email profile`
3. I provider personalizzati non sono in quell'elenco: aggiungi `"YAHOO_LOGIN": "true"` a
   `env/prod.json`. Il pulsante arriva con la versione successiva.

## 6. Apple (obbligatorio per l'App Store)
L'app usa il pannello dell'iPhone, non il browser: basta un interruttore, senza chiavi da rinnovare.

1. https://developer.apple.com/account → *Certificates, IDs & Profiles* → *Identifiers* →
   `com.milanacproclub.milanac`: *Sign in with Apple* dev'essere spuntato (lo accendono da sole le build per iPhone).
2. Supabase → *Authentication → Sign In / Providers → Apple* → abilita, in **Client IDs** scrivi
   `com.milanacproclub.milanac` e salva. Il campo del secret resta vuoto: serve solo a chi entra dal browser.
3. Provalo su un iPhone vero con l'app di TestFlight, prima di mandarla ad Apple. Nel 2026 ad alcune app nuove il
   pannello rispondeva "Sign Up Not Completed" per un difetto dei server di Apple, e la revisione le respingeva
   (https://developer.apple.com/forums/thread/837986). Se succede, spegni l'interruttore: il pulsante sparisce.

Il pulsante compare da solo, solo su iPhone e iPad. Chi si iscrive così entra sempre da lì: sul sito e su Android
non c'è, e se ha nascosto l'email deve prima farsi mandare una password con "Password dimenticata".

## 7. Email e password (conferma dell'email, password dimenticata)
Supabase invia le email di conferma e di recupero, ma il suo server di posta è solo per le prove: scrive **solo a chi
fa parte del progetto**, due volte all'ora. Gli altri leggono "L'email non è partita". Serve la posta del club.

**Con il Gmail del club** (gratis, fino a 500 email al giorno):
1. https://myaccount.google.com/apppasswords con l'account del club → crea una **password per l'app** (16 lettere). La
   pagina c'è solo se è attiva la verifica in due passaggi.
2. Supabase → *Authentication → Emails → SMTP Settings* → *Enable Custom SMTP*: mittente l'indirizzo Gmail del club,
   nome `MILANAC Pro Club`, host `smtp.gmail.com`, porta `465`, utente lo stesso indirizzo, password quella del passo 1.
3. Cambiare la password dell'account Google annulla quella per l'app: va rifatta.

In alternativa un servizio SMTP, per esempio **Resend** (3.000 email al mese) o **Brevo** (300 al giorno): verifica il
dominio o l'indirizzo mittente, crea una chiave SMTP e scrivi host, porta, utente e password nella stessa pagina.

Poi:
- **Authentication → Sign In / Providers → Email**: lascia attivo *Confirm email* (chi si registra con email entra solo
  dopo aver aperto il link).
- **Authentication → URL Configuration**: l'URL di reindirizzamento `com.milanacproclub.milanac://login-callback`
  deve essere tra i *Redirect URLs* (serve anche ai link di conferma e di recupero password).
- Con la posta propria Supabase parte da 30 email all'ora: si alza in *Authentication → Rate Limits*.

**Un account la cui email non è arrivata** (per esempio quello dei revisori) si conferma a mano dall'SQL Editor:
```sql
update auth.users set email_confirmed_at = now()
where email = 'indirizzo@esempio.it' and email_confirmed_at is null;
```
Se l'account non è nemmeno nato, entro 30 minuti dalla password del club scritta nell'app si può crearlo da
*Authentication → Users → Add user → Create new user* con la stessa email e *Auto Confirm User*.

## 8. Password del Direttivo
Chi si registra scegliendo "Faccio parte del Direttivo" deve inserire la **password del Direttivo**
(è un'altra cosa rispetto alla password di iscrizione, qui sotto).
Nel database c'è solo il suo hash (`app_config`, chiave `direttivo_password_hash`).

> **Cambiala subito.** La password iniziale impostata dalla migrazione `0016` è scritta nella
> storia del repository (pubblico): chiunque la conosca può chiedere di entrare nel Direttivo.
> Dalla migrazione `0052` qualcuno del Direttivo lo deve accettare, ma cambiala lo stesso.

- Dall'app (serve la password attuale): Impostazioni → Account → *Password del Direttivo*.
- Dall'SQL Editor di Supabase (anche senza conoscere quella attuale):
  ```sql
  update public.app_config
  set value = extensions.crypt('NUOVA-PASSWORD', extensions.gen_salt('bf', 12))
  where key = 'direttivo_password_hash';
  ```
  (`set_direttivo_password` dall'SQL Editor non funziona: lì non c'è un utente collegato.)

Dopo il cambio controlla in Sala Direttivo → Rosa e squadre che nel Direttivo non ci sia
nessuno che non conosci. Non serve più nominare il primo Direttivo a mano: basta registrarsi
con la password.

## 8b. Password di iscrizione (chi può creare un account)
Per creare un account, dall'app o dalla web app, serve la **password del club** che il Direttivo
dà a voce a chi entra (migrazione `0037`). Nel database c'è solo cifrata (`app_config`, chiave
`signup_password_hash`): non sta in nessun file del repository, che è pubblico.

- **Finché non è impostata le iscrizioni sono chiuse**: nessuno può creare un account né
  completare la registrazione. Chi è già nel club continua a entrare come prima.
- **Impostarla o cambiarla** (solo Direttivo): Impostazioni → Account → *Password di
  iscrizione*. Da lì si possono anche chiudere le iscrizioni. Almeno 8 caratteri.
- Chi si registra con email la scrive nella schermata di accesso, creando l'account. Chi entra
  con Google, Microsoft, Yahoo o Apple la scrive al primo passo della registrazione.
- Dopo 5 errori dalla stessa origine si aspettano 15 minuti. Se in un'ora ci sono 40 errori in
  tutto si ferma, al primo errore, solo chi sbaglia: chi ha la password giusta entra lo stesso.
- Se gira troppo, cambiala: chi ha già l'account non deve riscriverla.
- Solo in emergenza, dall'SQL Editor: `insert into public.app_config (key, value) values
  ('signup_mode', 'aperte')` toglie il controllo; cancellando quella riga torna.

## 8c. Versione minima dell'app
Nei negozi le versioni vecchie restano sui telefoni a lungo. Se una non può più funzionare (è
cambiato qualcosa sul server), le si dice di aggiornarsi: chi ha un numero di build più basso
del minimo vede solo la pagina "Aggiorna l'app", con il pulsante giusto. Di serie il minimo non
c'è e non si ferma nessuno; il browser, il Mac e le build di sviluppo non si fermano mai.

Il numero è quello tra parentesi in fondo alle Impostazioni: 9 cifre, cioè anno, giorno dell'anno,
ore e minuti in cui è stata compilata l'app.
Dall'SQL Editor, uno per Android e uno per iPhone (`min_build_ios`):

```sql
insert into public.app_config (key, value) values ('min_build_android', '263581412')
on conflict (key) do update set value = excluded.value;
```

- Prima di metterlo controlla che la versione nuova **si possa già scaricare**: Google e Apple
  ci mettono ore, a volte giorni, e intanto chi è sotto il minimo resta fuori.
- Quello di Android vale anche per l'APK di prova: metti il più basso tra i numeri che vanno bene.
- Per toglierlo: `delete from public.app_config where key = 'min_build_android';`. Chi era fermo
  rientra appena riapre l'app.
- Su iPhone il pulsante apre TestFlight. Quando l'app sarà nell'App Store si mette in
  `env/prod.json` il suo numero (`"APP_STORE_ID": "1234567890"`, quello nel link della pagina)
  e il pulsante porta lì.

## 9. Azzeramento dei dati
La migrazione `0016` svuota presenze, formazioni, eventi, risultati, trofei, tattiche, chat e tornei,
e riporta tutti i profili alla registrazione: ogni membro ripassa dai tre passi e dal regolamento.
I file nei bucket (foto, clip, trofei) non vengono cancellati: se servono spazio, svuotali da
**Storage** nel pannello di Supabase.

## 9b. Copia dei dati (GitHub Actions)
Il piano gratuito di Supabase non fa copie: le fa il workflow **Copia dei dati** ogni domenica notte,
e **Azzeramento** prima di cancellare. Ogni copia contiene tutte le tabelle e gli account (non le
foto, i vocali e le clip), è cifrata e resta 90 giorni in fondo alla pagina dell'esecuzione
(*Artifacts*). La cifratura è obbligatoria perché il repository è pubblico: chiunque può scaricare
il file, solo chi ha la password lo apre.

**Da fare una volta sola:**
1. Scegli una password lunga e casuale (almeno 16 caratteri, meglio 30: falla generare al gestore di
   password) e **conservala fuori da GitHub**. Se si perde, le copie fatte fino a quel momento non
   si aprono più, e da GitHub non si può rileggere.
2. Repository → **Settings → Secrets and variables → Actions → New repository secret**, nome
   `BACKUP_PASSWORD`. Finché manca, la copia (e l'azzeramento) si ferma con un errore.
3. **Actions → Copia dei dati → Run workflow** per provarla subito.

**Tornare a una copia:** apri l'esecuzione che ti interessa (di *Copia dei dati* o di *Azzeramento*)
e copia le cifre in fondo al suo indirizzo; poi **Actions → Ripristino → Run workflow**, incolla il
numero e scrivi `RIPRISTINA`. Prima si salva com'è adesso, poi i dati tornano quelli di quel giorno:
quello che è stato scritto dopo si perde e chi si era iscritto dopo deve rifarlo. Chi nel frattempo
aveva eliminato l'account ritorna: va eliminato di nuovo. Le foto e i vocali già cancellati no.

Ogni tanto apri **Actions** e guarda che l'ultima copia sia verde (se fallisce, di solito GitHub
manda anche un'email). Copia, svuotamento e ripristino si provano a ogni modifica
(`tools/db/test/copia_test.py`, lanciato da `tools/db/test/run.sh`).

## 10. Notizie automatiche (GitHub Actions)
1. Su GitHub apri il repository **milanac-app** → **Settings → Secrets and variables → Actions**
2. **New repository secret**
   - Name: `SUPABASE_SECRET_KEY`
   - Secret: la chiave `sb_secret_…` (Supabase → Settings → API Keys)
3. Vai su **Actions → Notizie → Run workflow** per la prima raccolta.
   Nel log vedi, fonte per fonte, quante notizie sono arrivate (✓) o se è stata saltata (✗).
4. Da lì in poi parte da solo ogni 3 ore (alle :17).

> Nota: le esecuzioni programmate partono solo dal branch principale (`main`):
> il workflow si attiva da solo dopo il merge della pull request.

## 10b. Foto ritagliate per le carte (GitHub Actions)
Sulle carte il giocatore compare senza lo sfondo della sua foto. Il ritaglio lo fa il workflow
**Ritagli** (`tools/ritaglio_foto/ritaglia.py`), con lo stesso secret `SUPABASE_SECRET_KEY`
delle notizie: non c'è altro da configurare.

- Parte da solo ogni 15 minuti, solo per chi è già stato accettato nel club.
  Se non ci sono foto nuove finisce in pochi secondi; se ce ne
  sono le ritaglia (una ventina di secondi a foto, al massimo 20 per esecuzione) e salva il
  risultato accanto alla foto, nel bucket `avatars` (`profiles.avatar_cutout_path`).
- Nel frattempo, e per le foto che non si riescono a ritagliare bene (nessuna persona
  riconosciuta, contorno incerto), la carta mostra la foto intera. Le foto scartate stanno in
  `cutout_failures` con il motivo e non si riprovano; caricando un'altra foto si riparte.
- Per rifare un ritaglio: `update profiles set avatar_cutout_path = null where id = '…';` e, se
  era stata scartata, `delete from cutout_failures where avatar_path = '…';`.
- Per provarlo senza salvare nulla: **Actions → Ritagli → Run workflow** con *Prova senza
  salvare*. Nel log compaiono solo numeri, mai nomi o percorsi (i log sono pubblici).
- La foto viene scaricata sul server temporaneo di GitHub solo per il tempo del ritaglio
  (è scritto nell'informativa dell'app). Per spegnerlo: **Actions → Ritagli → Disable workflow**.

## 11. Lavori automatici delle presenze (pg_cron)
La migrazione `0017` attiva l'estensione **pg_cron** e programma `attendance_tick()` ogni minuto:
alle 18:00 (ora italiana) il promemoria a chi non ha risposto, alle 18:30 le assenze automatiche.
Dalla `0034` solo dal lunedì al venerdì (le serate del regolamento); sabato e domenica solo se
c'è un evento in calendario, per chi gioca nella sua squadra.
Se il workflow Database si ferma sulla riga `create extension if not exists pg_cron`, attiva
l'estensione a mano (Dashboard → **Database → Extensions** → cerca `pg_cron` → abilita) e rilancia
il workflow. Per controllare: SQL Editor → `select jobname, schedule from cron.job;` e
`select * from cron.job_run_details order by start_time desc limit 10;`.
Le notifiche (promemoria, assenze, eventi, video, notizie, carte speciali) partono dalla funzione
`notify`: il workflow **Funzioni** la ripubblica da solo quando il codice arriva su `main`.

## 12. Pulizia degli allegati della chat (pg_cron + funzione notify)
Foto e vocali della chat scadono dopo 60 giorni, i replay della lavagna dopo 3 (il messaggio
resta con "Allegato scaduto").
La migrazione `0018` programma `expire_attachments()` ogni notte alle 3:15 (ora del server):
toglie gli allegati scaduti dai messaggi, mette i file nella tabella `storage_cleanup` e chiama
la funzione `notify` con l'evento `cleanup`, che li elimina dal bucket `chat` con la chiave di
servizio (nessun segreto in più da configurare). I file dei messaggi eliminati seguono la stessa
strada. Se una notte la rimozione fallisce, le righe restano in coda e si riprova la notte dopo.
Dalla `0053`, alle 3:05, il lavoro `pulizia-notturna` mette in coda anche i file delle persone che
nessuno usa più (foto vecchie, allegati di messaggi mai partiti) e cancella le iscrizioni lasciate
a metà da 30 giorni.
Per controllare: SQL Editor → `select * from storage_cleanup;` (vuota = tutto pulito) e
`select jobname, schedule from cron.job;` (devono esserci `presenze`, `pulizia-cron`,
`pulizia-notturna` e `allegati-scaduti`).

## 13. Stanza vocale (Agora)
La voce non passa da Supabase: usa Agora (piano gratuito, 10.000 minuti-partecipante al mese;
4 persone per un'ora = 240 minuti). Senza i segreti qui sotto l'app funziona lo stesso ma, entrando
in una stanza, dice che la voce non è ancora attiva.
1. https://console.agora.io → account gratuito → **Create project**: nome `MILANAC`, caso d'uso
   *Voice call*, autenticazione **Secured mode: APP ID + Token**.
2. Dal progetto copia l'**App ID** e, sotto *Primary certificate*, l'**App Certificate**.
3. GitHub → milanac-app → **Settings → Secrets and variables → Actions** → due secret:
   `AGORA_APP_ID` e `AGORA_APP_CERTIFICATE`.
4. **Actions → Funzioni → Run workflow**: carica i segreti in Supabase e pubblica le funzioni
   `notify` e `voice-token` (il log dice "Stanza vocale: segreti Agora impostati").
   In alternativa al passo 3, i due codici si possono incollare direttamente nel modulo
   *Run workflow* (campi *App ID di Agora* e *App Certificate di Agora*): finiscono solo tra i
   segreti delle funzioni su Supabase e non compaiono nel log.
L'App Certificate non sta mai nell'app: i biglietti d'ingresso (token validi un'ora, rinnovati
dall'app) li firma la funzione `voice-token` solo per chi è entrato nella stanza. Per controllare: `select jobname from
cron.job;` deve mostrare anche `stanze-vocali` (chiude le stanze abbandonate) e
`select * from voice_rooms where closed_at is null;` elenca le stanze aperte adesso.
Sul telefono l'app chiede il permesso del microfono la prima volta che si entra.

## 14. Notifiche nel browser (Web Push)
La web app riceve le stesse notifiche dei telefoni senza Firebase: la funzione `notify` le
cifra e le spedisce al servizio push del browser (Chrome, Edge, Firefox, Safari). Non c'è
niente da configurare a mano.
- **Chiavi**: la prima volta il workflow **Funzioni** genera la coppia (VAPID). La privata
  finisce solo tra i segreti della funzione (`VAPID_PRIVATE_KEY`), la pubblica nel database
  (`app_config`, chiave `vapid_public_key`), da dove la legge la web app. Alle esecuzioni
  successive il log dice "chiavi già presenti, restano quelle".
- **Iscrizioni**: una riga per browser nella tabella `web_push_subscriptions` (migrazione
  `0039`). Ognuno vede e toglie solo le proprie; uscendo dall'account il browser smette di
  riceverle. Per controllare: `select count(*) from web_push_subscriptions;`.
- **Rigenerare le chiavi** (solo se la privata fosse andata persa): **Actions → Funzioni →
  Run workflow** con *Rigenera le chiavi delle notifiche nel browser*. I browser già
  iscritti si iscrivono di nuovo da soli alla prossima apertura dell'app.
- Le notifiche dei telefoni restano su Firebase (`FIREBASE_SERVICE_ACCOUNT`): le due strade
  sono indipendenti, una funziona anche senza l'altra.

## Sicurezza
- La chiave **publishable** (`sb_publishable_…`) è nel repository: va bene, è pensata per stare nell'app.
- La chiave **secret** (`sb_secret_…`) NON va mai messa nell'app né nel repository:
  servirà solo come *secret* di GitHub Actions per il job delle notizie.

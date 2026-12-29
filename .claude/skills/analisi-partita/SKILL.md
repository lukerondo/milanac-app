---
name: analisi-partita
description: Analizza una partita di Pro Clubs del MILANAC o del MILANAC Futuro e prepara il resoconto in PDF con i voti da 1 a 10. Da usare quando arrivano un pacchetto del gestionale ("MILANAC analisi ….zip"), i fotogrammi o il filmato di una partita, o la tattica del capitano in PDF, e quando si chiede di correggere un resoconto già fatto.
---

# Analisi di una partita

Dal pacchetto di immagini e dalla tattica del capitano a un PDF con un voto da 1 a 10 per ogni giocatore e il perché in 5 righe al massimo. La domanda a cui rispondere è una: **ognuno ha rispettato il ruolo, le strategie e gli schemi previsti?**

## Regole che valgono sempre

- **Niente di vero nel repository, che è pubblico.** Immagini, nomi, voti, tattiche e PDF stanno nella cartella di lavoro temporanea. Mai in un commit, in un artifact o in una ricerca sul web.
- **Si scrive solo quello che si è visto.** Ogni affermazione ha un minuto del filmato che la prova. Se una cosa non si vede, si dice. Chi si è visto troppo poco prende `null`, cioè senza voto.
- **Le immagini sono ferme e senza audio.** Una corsa, un dribbling o un contrasto tra due immagini si deducono: dirlo nei limiti.
- **Il risultato si guarda alla fine.** Trascina i giudizi: chi vince sembra bravo.
- **Le sanzioni le decide il Direttivo.** Si cita l'articolo del regolamento, non si propone la pena.
- Tutto in italiano semplice, tono da allenatore che vuole far crescere. Mai ironia sui giocatori. Le statistiche di EA non si scaricano con programmi: le sue regole lo vietano. Si leggono dalle schermate del filmato.

## 1. Aprire il materiale

```
python3 gestionale/strumenti/fogli.py apri LAVORO pacchetto1.zip pacchetto2.zip
python3 gestionale/strumenti/fogli.py foglio LAVORO
```

`LAVORO` è una cartella fuori dal repository, **nuova per ogni filmato**: due partite nella stessa cartella si mescolano. Se manca una parte dello zip, o la tattica del capitano, chiederla prima di dare voti: senza sapere il compito un voto non vuol dire niente. Il PDF della tattica va letto anche come immagini, perché gli schemi sono disegni.

`partita.json` contiene l'`id` dell'analisi, avversario, data, tipo di partita e la rosa con `id`, nome, nome online (`gamertag`), ruolo e numero. Va lasciato accanto ad `analisi.json`: `resoconto.js` li confronta e si ferma se un `id` è di un altro giocatore, se il filmato non è quello o se un minuto è oltre la fine.

## 2. Il compito di ognuno, prima di guardare la partita

Dalla tattica scrivere in `LAVORO/compiti.md`, per ogni giocatore: che cosa fa con la palla, che cosa fa senza, le palle inattive. Per ogni schema: **che cosa si deve vedere nelle immagini per dire che è riuscito**. Quello che la tattica non dice non si può pretendere. I nomi dei ruoli e dei compiti del gioco sono in [ruoli.md](ruoli.md).

## 3. Chi è chi

La lobby, all'inizio del filmato, mostra il campo con nome online e ruolo di ognuno: è la distinta. Abbinare i nomi online alla rosa. In campo si riconoscono dal nome sopra la testa, dal numero e dal colore dell'indicatore; la barra in basso a sinistra è di chi registra, non di chi ha la palla; il radar mostra tutti ma senza nomi.

Ogni abbinamento va confermato in almeno tre momenti lontani tra loro. Se uno resta incerto **si chiede**, non si tira a indovinare: un voto alla persona sbagliata rovina tutto il lavoro.

## 4. Guardare la partita

1. Tutti i fogli, in ordine, dal primo all'ultimo. Annotare in `LAVORO/episodi.md` minuto, fase (costruzione, attacco, difesa, transizione, palla inattiva), chi è fuori posto, chi fa la cosa giusta.
2. Le azioni che contano con `fogli.py zoom LAVORO 12:34`, e con `--area` per nomi e numeri.
3. Per ogni giocatore almeno sei osservazioni sparse nella partita, con e **senza** la palla. Il lavoro senza palla si vede meno e pesa di più nel giudizio sul ruolo.
4. Le schermate finali a piena risoluzione: possesso, tiri, e per ogni compagno la valutazione del gioco, passaggi, contrasti, palle perse e recuperate. La valutazione va nel campo `gioco`. In Club non tiene conto della posizione, ed è più generosa della nostra: di solito sta tra 7 e 7,5.

## 5. Il voto

Si parte da 6: **ha fatto quello che la tattica gli chiedeva**. Poi si sale o si scende per gli episodi annotati, mai per l'impressione generale.

| Voto | Quando |
|---|---|
| 9 - 10 | Compito rispettato sempre e giocate che decidono la partita. Rarissimo |
| 8 | Compito rispettato, pochissimi errori, incide spesso |
| 7 | Rispetta le consegne e aggiunge qualcosa |
| 6 | Fa quello che gli è chiesto, senza errori pesanti |
| 5 | Esce spesso dalla posizione, o sbaglia le scelte che la tattica chiede |
| 4 | Compito ignorato, o errori che costano gol |
| 1 - 3 | Solo per chi abbandona il ruolo o gioca contro la squadra |
| senza voto | In campo o visibile per meno di un quarto della partita |

- Vale il mezzo voto. Ogni voto ha almeno un momento del filmato; oltre 7,5 e sotto 5 ne servono tre. Da 7 in su il compito è `si`.
- L'errore facile pesa più di quello difficile: sbagliare un passaggio senza pressione è peggio che perdere un contrasto due contro uno.
- Un gol non salva chi ha ignorato il compito, e un gol subito non condanna chi era al suo posto.
- `compito`: `si`, `parte`, `no`. `certezza`: `alta` con molti episodi chiari, `media`, `bassa` se si è visto poco.
- Portiere: posizione, uscite, parate, scelta del rinvio. Difensori: linea, marcatura, uscite, primo passaggio. Centrocampisti: copertura, distanze, cambio di lato. Attaccanti: ampiezza, movimenti, pressing.

**Il perché**, 420 caratteri al massimo: il compito in poche parole, che cosa ha fatto davvero, una cosa da migliorare. Frasi brevi, senza sigle inglesi, senza genere quando si può. Niente numeri che non si sono contati.

## 6. Il controllo, prima di scrivere il PDF

- Riaprire con `zoom` **ogni** momento citato: si vede quello che c'è scritto? È quel giocatore? Se no, togliere la frase.
- Farlo rifare a un agente che riceve immagini, compiti e affermazioni, ma non i voti, con l'ordine di smentire.
- Coprire i nomi e rileggere i perché: due giocatori con lo stesso testo hanno avuto poca attenzione.
- Il voto regge anche a risultato capovolto? Se no, è il risultato che ha parlato.

## 7. Il resoconto

Scrivere `LAVORO/analisi.json`. Il formato completo è nell'esempio, `gestionale/strumenti/esempio/dati.js`; i controlli in `controlla()` di `gestionale/chiavetta/MILANAC/app/dati.js`.

```json
{"tipo": "milanac-analisi", "versione": 1, "id": "2026-12-29-2148", "creata": "2026-12-30T10:20",
 "data": "2026-12-29T21:48", "partita": "campionato", "squadra": "milanac", "avversario": "…",
 "risultato": {"noi": 3, "loro": 1}, "competizione": "…", "modulo": "4-2-3-1", "tattica": "nome del PDF del capitano",
 "video": [{"file": "EA SPORTS FC 27_20261229214812.mp4"}],
 "sintesi": "…", "limiti": "…",
 "schemi": [{"nome": "…", "esito": "parte", "nota": "…", "momenti": [{"t": 754, "testo": "…"}]}],
 "voti": [{"giocatore": "id della rosa", "nome": "…", "ruolo": "CDC", "voto": 6.5, "compito": "si", "certezza": "alta",
           "motivo": "…", "momenti": [{"t": 754, "testo": "…"}], "regole": ["3"], "gioco": 7.4}]}
```

- `id` è quello di `partita.json`. Se non c'è: giorno e ora della partita, come nell'esempio qui sopra.
- `t` è in secondi del **filmato originale**: è il numero nel nome del fotogramma.
- Partita in due filmati: due cartelle di lavoro, `analisi.json` nella prima, due voci in `video`, e nei momenti del secondo `"video": 1` accanto a `t`. Senza, il minuto apre il primo.
- `file` è il nome esatto del filmato, preso da `partita.json`: è quello che lega il resoconto al video sulla chiavetta.
- `regole` cita per numero gli articoli del regolamento (`app/regolamento.js`), solo quando c'entrano davvero.
- `limiti` dice ogni quanti secondi si è guardato, che cosa non si è visto, chi è stato difficile seguire.

```
node gestionale/strumenti/resoconto.js LAVORO/analisi.json LAVORO
pdftoppm -r 80 -png "LAVORO/Resoconto MILANAC ….pdf" LAVORO/pagina
```

Guardare le pagine una per una. Poi mandare il PDF come file: chi lo riceve lo scarica e riapre il gestionale, che lo prende dai Download.

Nel messaggio: chi ha rispettato di più e di meno le consegne, lo schema che non ha funzionato, i dubbi rimasti. Se il capitano corregge qualcosa, tenere lo stesso `id`, cambiare `creata` e rifare il PDF: il gestionale mostra solo l'ultimo.

In una conversazione nuova `analisi.json` non c'è più, ma i dati sono dentro al PDF: ripartire da lì, senza riscriverli a mano.

```
node gestionale/strumenti/resoconto.js leggi "Resoconto MILANAC ….pdf" > LAVORO/analisi.json
```

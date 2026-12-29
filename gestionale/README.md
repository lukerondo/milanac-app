# Gestionale delle partite

Una pagina che vive su una chiavetta USB: a sinistra i filmati della PS5 per mese e settimana, al centro la rosa con le carte e i voti partita per partita, a destra il regolamento. Funziona senza internet e senza installare niente.

**Filmati, voti, rosa vera, foto e tattiche stanno solo sulla chiavetta: questo repository è pubblico e contiene solo il programma.** Le cartelle `Dati`, `Resoconti`, `Rosa`, `Tattiche`, `Regolamento` e `Video` qui non devono esistere; una prova lo controlla.

## Che cosa c'è

| Percorso | A che cosa serve |
|---|---|
| `chiavetta/` | Quello che finisce sulla chiavetta. `Apri MILANAC.bat` elenca i file e apre `MILANAC/Gestionale.html` |
| `chiavetta/MILANAC/app/` | La pagina: `dati.js` (funzioni senza pagina), `chiavetta.js` (permessi e salvataggi), `pacchetto.js` (immagini dal filmato), `pagina.js`, `stile.css` |
| `strumenti/resoconto.js` | Da un'analisi in JSON al resoconto in PDF, con i dati nascosti in fondo |
| `strumenti/fogli.py` | Dai pacchetti mandati in chat ai fogli di immagini da guardare |
| `strumenti/regolamento.py` | Porta qui il regolamento dell'app; con `--check` controlla che sia lo stesso |
| `strumenti/confeziona.py` | Fa lo zip da estrarre sulla chiavetta |
| `strumenti/esempio/` | Giocatori, partite, voti e filmato inventati, mostrati finché la chiavetta è vuota |
| `prove/` | Prove dei dati, della pagina nel browser e dell'avvio su Windows |

Come si analizza una partita è scritto in `.claude/skills/analisi-partita/`.

## Prove

```
node --test gestionale/prove/dati.test.js gestionale/prove/pagina.test.js   # serve Playwright
node --test gestionale/prove/avvio.test.js                                  # solo su Windows
python3 gestionale/prove/fogli_test.py                                      # serve Pillow
python3 gestionale/strumenti/regolamento.py --check
```

## Perché è fatto così

- **Avvio con un `.bat`.** Windows non fa partire un programma da una chiavetta: serve un doppio clic. Un `.exe` senza firma verrebbe bloccato e PowerShell è limitato su molti PC nuovi; i comandi di base no.
- **Dati in file `.js`.** Una pagina aperta da una cartella non può leggere altri file, ma può caricare script. L'avvio scrive l'elenco nel commento di una funzione, così nessun nome di file può rompere lo script.
- **Voti dentro ai PDF.** In fondo al resoconto ci sono i dati in base64, su righe che cominciano con `%MILANAC-DATI:`. Il file da mandare ai giocatori e quello che il gestionale legge sono lo stesso.
- **Pacchetto di immagini.** Un filmato pesa gigabyte e in chat non si allega: la pagina ne ricava un'immagine ogni due secondi, in zip da 24 MB al massimo.

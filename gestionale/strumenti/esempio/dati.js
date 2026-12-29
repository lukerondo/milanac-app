/* L'esempio che il gestionale mostra finché la chiavetta è vuota. Giocatori, avversari, partite e voti
   sono inventati. Da qui crea.js ricava app/esempio.js, i resoconti in PDF e il filmato. */
'use strict';

const LIMITI = 'Ho guardato un\'immagine ogni due secondi, senza audio: i movimenti rapidi tra un\'immagine e l\'altra non si vedono. '
  + 'Quando la palla è lontana, chi sta fuori dall\'inquadratura si segue solo dal radar.';

const rosa = [
  ['e01', 'Neri', 'Saracinesca1', 'POR', 1, ['milanac'], 82, null, 0, { TUF: 82, PRE: 79, RIN: 75, RIF: 85, VEL: 50, PIA: 80 }],
  ['e02', 'Costa', 'Costa_Fascia', 'TD', 2, ['milanac'], 76, null, 0, { VEL: 84, TIR: 58, PAS: 72, DRI: 74, DIF: 74, FIS: 72 }],
  ['e03', 'Bianchi', 'Muro_Rossonero', 'DC', 4, ['milanac'], 78, null, 0, { VEL: 70, TIR: 44, PAS: 62, DRI: 60, DIF: 80, FIS: 82 }],
  ['e04', 'Fontana', 'Fontana_5', 'DC', 5, ['milanac'], 81, null, 0, { VEL: 74, TIR: 48, PAS: 70, DRI: 66, DIF: 83, FIS: 84 }],
  ['e05', 'Greco', 'GrecoSx', 'TS', 3, ['milanac', 'futuro'], 74, null, 0, { VEL: 82, TIR: 55, PAS: 71, DRI: 73, DIF: 72, FIS: 70 }],
  ['e06', 'Moretti', 'Diga_Moretti', 'CDC', 6, ['milanac'], 84, null, 0, { VEL: 72, TIR: 66, PAS: 81, DRI: 77, DIF: 85, FIS: 84 }],
  ['e07', 'Villa', 'Villa14', 'CDC', 14, ['milanac', 'futuro'], 72, null, 0, { VEL: 73, TIR: 62, PAS: 70, DRI: 69, DIF: 71, FIS: 75 }],
  ['e08', 'Conti', 'Conti_Regia', 'COC', 10, ['milanac'], 88, null, 0, { VEL: 80, TIR: 84, PAS: 90, DRI: 89, DIF: 52, FIS: 66 }],
  ['e09', 'Ferri', 'Ferri_7', 'AD', 7, ['milanac'], 79, null, 0, { VEL: 88, TIR: 75, PAS: 73, DRI: 82, DIF: 38, FIS: 64 }],
  ['e10', 'Riva', 'Riva_Ala', 'AS', 11, ['milanac'], 83, null, 0, { VEL: 90, TIR: 78, PAS: 77, DRI: 86, DIF: 40, FIS: 63 }],
  ['e11', 'Rossi', 'Diavolo_9', 'ATT', 9, ['milanac'], 86, 'neroOro', 3, { VEL: 85, TIR: 90, PAS: 72, DRI: 84, DIF: 36, FIS: 80 }],
  ['e12', 'Sala', 'Sala_Porta', 'POR', 12, ['futuro'], 64, null, 0, { TUF: 65, PRE: 62, RIN: 60, RIF: 68, VEL: 44, PIA: 63 }],
  ['e13', 'Longhi', 'Longhi15', 'DC', 15, ['futuro'], 63, null, 0, { VEL: 61, TIR: 35, PAS: 52, DRI: 50, DIF: 65, FIS: 70 }],
  ['e14', 'Verdi', 'Futuro_23', 'CC', 23, ['futuro'], 66, null, 0, { VEL: 68, TIR: 60, PAS: 68, DRI: 67, DIF: 61, FIS: 65 }],
  ['e15', 'Galli', 'Gallo_19', 'ATT', 19, ['futuro'], 73, 'blu', 2, { VEL: 82, TIR: 74, PAS: 60, DRI: 72, DIF: 30, FIS: 68 }],
].map(([id, nome, gamertag, ruolo, numero, squadre, overall, speciale, bonus, statistiche]) => (
  { id, nome, gamertag, ruolo, numero, squadre, overall, speciale, bonus, statistiche, foto: null, ritaglio: false }));

const chi = (id) => rosa.find((g) => g.id === id);
/** Un voto: giocatore, numero, compito (si, parte, no), certezza, perché, momenti [secondi, testo], articoli citati. */
const v = (id, voto, compito, certezza, motivo, momenti = [], regole = [], gioco = undefined) => ({
  giocatore: id, nome: chi(id).nome, ruolo: chi(id).ruolo, voto, compito, certezza, motivo,
  momenti: momenti.map(([t, testo]) => ({ t, testo })), regole, gioco,
});
// Il voto del gioco si legge nelle schermate di fine partita: nell'esempio ce l'ha solo l'ultima.
const GIOCO = { e01: 6.8, e02: 7.1, e03: 7.4, e04: 8.3, e05: 7.6, e06: 7.9, e07: 7.0, e08: 8.8, e09: 7.7, e10: 7.5, e11: 9.2 };
const s = (nome, esito, nota, momenti = []) => ({ nome, esito, nota, momenti: momenti.map(([t, testo]) => ({ t, testo })) });

const TATTICA = 'Tattica 4-2-3-1 di esempio.pdf';
const comune = { tipo: 'milanac-analisi', versione: 1, esempio: true, modulo: '4-2-3-1', tattica: TATTICA, limiti: LIMITI, video: [{ file: 'partita.mp4' }] };

const analisi = [
  {
    ...comune, id: '2026-12-28-2145', creata: '2026-12-29T11:20', data: '2026-12-28T21:45', squadra: 'milanac', partita: 'campionato',
    competizione: '12ª giornata', avversario: 'Dinamo Pixel', risultato: { noi: 3, loro: 1 },
    sintesi: 'Vittoria meritata, nata dal pressing: due gol su tre arrivano entro dieci secondi da una palla recuperata alta. La costruzione dal basso funziona quando Moretti si abbassa tra i centrali. Il punto debole sono i terzini: quando salgono insieme la difesa resta in tre contro tre, e da lì nasce il gol subito.',
    schemi: [
      s('Costruzione dal basso con il CDC tra i centrali', 'si', 'Fatta quasi sempre: Moretti scende e i due centrali si allargano. L\'uscita è pulita, soprattutto a sinistra.', [[4, 'Moretti scende, uscita a sinistra']]),
      s('Pressing nei cinque secondi dopo la palla persa', 'si', 'I tre dietro la punta accorciano subito. Il primo gol e il terzo nascono così.', [[17, 'recupero alto e tiro']]),
      s('Un terzino sale, l\'altro resta', 'parte', 'Rispettata nel secondo tempo. Nel primo Costa e Greco salgono insieme almeno tre volte.', [[31, 'due terzini alti, campo aperto']]),
      s('Angolo: primo palo Fontana, secondo Rossi', 'si', 'Quattro angoli su cinque battuti come previsto. Uno porta al gol di Fontana.', [[59, 'colpo di testa di Fontana']]),
    ],
    voti: [
      v('e01', 6.5, 'si', 'alta', 'Resta dove deve stare ed esce bene due volte sui lanci alle spalle della difesa. Sul gol il tiro parte da pochi metri e può fare poco. Da migliorare i rinvii: in tre casi calcia lungo quando la tattica chiede di giocare corto sui centrali.', [[8, 'gioca corto su Bianchi']]),
      v('e02', 5.5, 'parte', 'alta', 'Doveva restare quando sale Greco. Nel primo tempo non lo fa e dalla sua fascia parte l\'azione del gol subito. Dopo l\'intervallo resta più basso, chiude due cross e la difesa smette di soffrire: è la strada giusta.', [[31, 'sale insieme a Greco']], ['3']),
      v('e03', 7, 'si', 'alta', 'Si allarga in costruzione come chiesto e non perde palloni pericolosi. In marcatura sceglie bene quando uscire e quando aspettare. Un solo ritardo, sul lancio che porta al gol, ma è rimasto da solo contro due.', [[6, 'si allarga e riceve']]),
      v('e04', 7.5, 'si', 'alta', 'Guida la linea e segna di testa sul primo palo, proprio come preparato. In copertura rimedia due volte alle salite dei terzini. Sbaglia un passaggio in verticale nel finale, senza conseguenze.', [[59, 'gol sul primo palo']]),
      v('e05', 6, 'parte', 'media', 'Spinge molto e mette in mezzo tre buoni palloni, uno diventa il secondo gol. Però sale anche quando tocca a Costa, e nel primo tempo la fascia resta scoperta. Nella ripresa rispetta di più l\'alternanza.', [[45, 'cross per il secondo gol']]),
      v('e06', 8, 'si', 'alta', 'Il migliore. Si abbassa tra i centrali a ogni ripartenza da dietro e fa uscire la palla pulita. Quando la squadra attacca resta lui davanti alla difesa. Ferma quattro contropiedi, due con un anticipo e due rallentando l\'avversario.', [[4, 'scende tra i centrali'], [20, 'anticipo e palla recuperata'], [37, 'rientra per rallentare il contropiede']], ['3']),
      v('e07', 6, 'si', 'media', 'Lavora per gli altri: copre la zona quando Moretti si abbassa e pressa con i tempi giusti. Con la palla rischia poco e la dà quasi sempre indietro. Può osare di più il passaggio tra le linee per Conti.', [[18, 'accorcia in pressing con gli attaccanti']]),
      v('e08', 7.5, 'si', 'alta', 'Si muove tra le linee come previsto e riceve spesso già girato verso la porta. Due passaggi decisivi, uno dopo il pressing. Cala nell\'ultimo quarto d\'ora, quando smette di rientrare sul loro mediano.', [[47, 'riceve tra le linee']]),
      v('e09', 5.5, 'parte', 'media', 'La consegna era tenere la fascia per allargare la difesa. Si accentra troppo presto e finisce nella zona di Conti, così a destra manca lo sfogo. Bene invece nel pressing: il primo recupero alto è suo.', [[17, 'primo a pressare']], ['3']),
      v('e10', 7, 'si', 'alta', 'Resta largo fino all\'ultimo passaggio e così apre lo spazio per Greco e Conti. Salta l\'uomo cinque volte su sette. In fase difensiva rientra sempre fino a metà campo. Gli manca il gol: due buoni tiri, tutti e due centrali.', [[43, 'largo, uno contro uno']]),
      v('e11', 8, 'si', 'alta', 'Due gol e tanto lavoro senza palla. Guida il pressing sul portiere e tiene bassi i loro centrali, che è il compito che aveva. Sul secondo gol attacca lo spazio dietro il difensore con il tempo perfetto.', [[22, 'primo gol'], [49, 'attacca lo spazio e segna'], [17, 'pressa il portatore di palla']]),
    ],
  },
  {
    ...comune, id: '2026-12-22-2150', creata: '2026-12-23T10:05', data: '2026-12-22T21:50', squadra: 'futuro', partita: 'coppa',
    competizione: 'Ottavi di finale', avversario: 'Real Brianza', risultato: { noi: 2, loro: 0 },
    sintesi: 'Partita ordinata e vinta con pazienza. La squadra aspetta bassa, come chiesto, e riparte sulle fasce. Pochi rischi dietro. Da migliorare i tempi del passaggio dopo il recupero: in cinque casi la palla torna subito agli avversari.',
    schemi: [
      s('Blocco basso e ripartenza sulle fasce', 'si', 'Le linee restano strette e i due gol nascono da ripartenze.', [[22, 'ripartenza e gol']]),
      s('Primo passaggio in avanti dopo il recupero', 'parte', 'Fatto metà delle volte: spesso il primo passaggio è affrettato e va fuori misura.'),
    ],
    voti: [
      v('e12', 7, 'si', 'alta', 'Porta inviolata e due parate importanti nel primo tempo. Comanda bene la linea bassa. Con i piedi gioca semplice, come gli era stato chiesto, e non rischia mai.', [[37, 'parata sul tiro da vicino']]),
      v('e13', 6.5, 'si', 'media', 'Sempre dentro il blocco, non si fa portare fuori posizione. Vince quasi tutti i duelli di testa. In impostazione cerca il lancio lungo troppo spesso, quando a due passi c\'è Villa libero.', [[34, 'resta in linea nel blocco basso']]),
      v('e05', 6.5, 'si', 'media', 'Prestato al Futuro, gioca da terzino bloccato e lo fa con disciplina. Sale solo in due occasioni e in una nasce il secondo gol. Attento sul loro esterno più veloce.', [[45, 'sale e mette in mezzo']]),
      v('e07', 7, 'si', 'alta', 'Dà equilibrio davanti alla difesa e ruba sei palloni. Rispetto alle ultime partite gioca più in verticale, e la squadra riparte meglio. Una sola palla persa in zona pericolosa.', [[20, 'recupera e fa ripartire']]),
      v('e14', 5.5, 'parte', 'media', 'Doveva accompagnare la ripartenza e poi rientrare. Accompagna bene, ma tre volte resta alto e lascia Villa da solo. Quando torna in posizione la squadra non soffre più.', [[31, 'resta alto dopo la ripartenza']], ['3']),
      v('e15', 7.5, 'si', 'alta', 'Attacca la profondità come da consegna e segna due volte in ripartenza. Tiene palla per far salire i compagni. Può aiutare di più sul primo pressing, dove spesso parte in ritardo.', [[22, 'primo gol in ripartenza']]),
    ],
  },
  {
    ...comune, id: '2026-12-21-2140', creata: '2026-12-22T12:40', data: '2026-12-21T21:40', squadra: 'milanac', partita: 'coppa',
    competizione: 'Quarti di finale', avversario: 'Sporting Joypad', risultato: { noi: 1, loro: 2 },
    sintesi: 'Sconfitta di misura con due errori precisi. Il pressing parte a metà: quando la prima linea sale e il centrocampo no, gli avversari trovano spazio alle spalle. Buona la reazione nella ripresa, ma il gol arriva tardi.',
    schemi: [
      s('Pressing nei cinque secondi dopo la palla persa', 'no', 'Le linee sono lunghe: attaccanti alti, mediani fermi. Da qui i due gol subiti.', [[31, 'spazio alle spalle dei mediani']]),
      s('Costruzione dal basso con il CDC tra i centrali', 'si', 'Uscite pulite anche sotto pressione.', [[4, 'uscita dal basso']]),
      s('Esterni larghi, COC tra le linee', 'parte', 'A sinistra sì, a destra Ferri si accentra.'),
    ],
    voti: [
      v('e01', 6, 'si', 'media', 'Incolpevole sul primo gol, poteva coprire meglio il suo palo sul secondo. Due buone uscite nel finale tengono aperta la partita.', [[38, 'il secondo gol, sul suo palo']]),
      v('e02', 6.5, 'si', 'media', 'Tiene la posizione per tutta la gara e concede poco dalla sua parte. Quando sale lo fa al momento giusto. Gli manca solo più precisione nell\'ultimo passaggio.', [[10, 'tiene la posizione a destra']]),
      v('e04', 6, 'si', 'alta', 'Buona partita rovinata da un\'uscita sbagliata, che apre la strada al secondo gol. Per il resto guida bene la linea e non perde un duello aereo.', [[33, 'esce e lascia il varco']]),
      v('e06', 6, 'parte', 'alta', 'In costruzione è perfetto. Nel pressing resta fermo quando gli attaccanti salgono, e in mezzo si apre un buco. Era una consegna precisa e pesa sul risultato.', [[31, 'non accompagna il pressing']], ['3']),
      v('e08', 6.5, 'si', 'alta', 'Il più pericoloso dei nostri. Riceve tra le linee e tira tre volte, una finisce sul palo. Dopo il gol avversario prova a fare tutto da solo e la manovra rallenta.', [[47, 'riceve tra le linee']]),
      v('e09', 5, 'no', 'media', 'Per la seconda partita di fila lascia la fascia e si accentra subito. La squadra perde ampiezza e il loro terzino non è mai costretto a difendere. La consegna era il contrario.', [[17, 'si accentra e lascia la fascia']], ['3']),
      v('e10', 6.5, 'si', 'media', 'Largo e disponibile per tutta la partita. Crea due occasioni e rientra in difesa. Nel finale è stanco e perde due palloni che si potevano evitare.', [[43, 'largo, punta il terzino']]),
      v('e11', 6.5, 'si', 'alta', 'Segna di testa e tiene in partita la squadra. Pressa da solo per lunghi tratti, senza l\'aiuto dei compagni. Sbaglia una buona occasione al limite dell\'area.', [[22, 'il gol']]),
    ],
  },
  {
    ...comune, id: '2026-12-16-2205', creata: '2026-12-17T09:30', data: '2026-12-16T22:05', squadra: 'milanac', partita: 'campionato',
    competizione: '11ª giornata', avversario: 'Atletico Divano', risultato: { noi: 2, loro: 2 },
    sintesi: 'Primo tempo ben giocato e avanti di due gol. Poi la squadra si abbassa troppo e smette di pressare: il pareggio arriva da due cross. La tattica era giusta, è mancata la continuità.',
    schemi: [
      s('Pressing nei cinque secondi dopo la palla persa', 'parte', 'Ottimo per un tempo, sparito nella ripresa.', [[17, 'pressing riuscito']]),
      s('Un terzino sale, l\'altro resta', 'si', 'Alternanza rispettata per tutta la gara.'),
    ],
    voti: [
      v('e02', 6, 'si', 'media', 'Rispetta l\'alternanza con Greco e non lascia mai scoperta la fascia. Sul secondo cross è in posizione, ma arriva tardi sul pallone.', [[45, 'resta basso mentre sale Greco']]),
      v('e03', 6, 'si', 'alta', 'Ordinato per un\'ora. Nel finale soffre il loro attaccante più forte di testa e perde due duelli in area. In costruzione non sbaglia niente.', [[6, 'si allarga e riceve']]),
      v('e06', 7.5, 'si', 'alta', 'Presente ovunque nel primo tempo, con cinque palloni recuperati. Quando la squadra si abbassa resta da solo a fare schermo. È tra i pochi a chiedere ai compagni di salire.', [[20, 'palla recuperata']]),
      v('e07', 5.5, 'parte', 'media', 'Bene finché la squadra è corta. Nella ripresa si schiaccia sulla linea difensiva e lascia venti metri vuoti davanti. Da lì partono tutti e due i cross del pareggio.', [[34, 'schiacciato sulla linea dei difensori']], ['3']),
      v('e08', 7, 'si', 'alta', 'Un gol e un passaggio decisivo nel primo tempo, sempre tra le linee. Nella ripresa tocca pochi palloni, anche perché nessuno glieli porta.', [[47, 'passaggio decisivo']]),
      v('e09', 6.5, 'si', 'media', 'Finalmente largo come chiesto: il primo gol parte da una sua sovrapposizione. Può tirare di più quando arriva al limite dell\'area.', [[43, 'largo sulla fascia destra']]),
      v('e11', 7, 'si', 'alta', 'Segna e fa salire la squadra con spalle alla porta. Nel secondo tempo resta isolato e non riceve più palloni giocabili.', [[49, 'il gol']]),
    ],
  },
  {
    ...comune, id: '2026-12-14-2130', creata: '2026-12-15T09:10', data: '2026-12-14T21:30', squadra: 'milanac', partita: 'allenamento',
    competizione: '', avversario: '', risultato: null,
    sintesi: 'Allenamento sulla costruzione dal basso e sui calci d\'angolo. L\'uscita con Moretti tra i centrali è già naturale. Sugli angoli i movimenti sono giusti, i tempi ancora no.',
    schemi: [
      s('Costruzione dal basso con il CDC tra i centrali', 'si', 'Dieci uscite pulite su dodici.', [[4, 'uscita pulita']]),
      s('Angolo: primo palo Fontana, secondo Rossi', 'parte', 'Le posizioni ci sono, la partenza è spesso in anticipo.', [[59, 'angolo provato']]),
    ],
    voti: [
      v('e01', 7, 'si', 'media', 'Gioca sempre corto e sceglie bene il lato libero. In questo esercizio è quello che sbaglia meno.', [[1, 'gioca corto sul lato libero']]),
      v('e03', 6.5, 'si', 'alta', 'Si allarga con i tempi giusti e chiama il passaggio. Due volte aspetta troppo prima di dare la palla.', [[6, 'si allarga e chiama palla']]),
      v('e04', 7, 'si', 'alta', 'Sicuro in uscita e presente sul primo palo in ogni angolo provato. Parte un attimo prima del tiro: da sistemare.', [[59, 'primo palo']]),
      v('e06', 7.5, 'si', 'alta', 'È il perno dell\'esercizio: scende, riceve e gira la palla in due tocchi. Aiuta i compagni a capire quando muoversi.', [[4, 'scende tra i centrali']]),
      v('e09', 5.5, 'parte', 'media', 'Deve restare largo e invece viene incontro al pallone. È lo stesso errore visto in partita, vale la pena parlarne con il capitano.', [[17, 'viene incontro al pallone']], ['3']),
    ],
  },
  {
    ...comune, id: '2026-11-30-2210', creata: '2026-12-01T10:00', data: '2026-11-30T22:10', squadra: 'milanac', partita: 'amichevole',
    competizione: '', avversario: 'Virtus Controller', risultato: { noi: 4, loro: 0 },
    sintesi: 'Amichevole dominata contro un avversario che lascia molto spazio. Utile per provare il 4-2-3-1: distanze giuste tra i reparti e tanti tiri. Da rivedere con un avversario che pressa.',
    schemi: [s('Esterni larghi, COC tra le linee', 'si', 'Tre gol su quattro nascono da questa disposizione.', [[45, 'cross e gol']])],
    voti: [
      v('e02', 6.5, 'si', 'media', 'Sale con giudizio e trova spesso Ferri libero sulla fascia. Poco impegnato in difesa.', [[28, 'sale con il pallone']]),
      v('e06', 7, 'si', 'alta', 'Ordine e palloni puliti. Con questo avversario poteva anche accompagnare di più l\'azione.', [[8, 'riceve e gira la palla']]),
      v('e08', 8, 'si', 'alta', 'Tre passaggi decisivi, tutti ricevendo tra le linee e girandosi subito. È il movimento che la tattica gli chiede.', [[47, 'uno dei tre passaggi decisivi'], [17, 'si alza per ricevere'], [44, 'si stacca tra le linee']]),
      v('e09', 6.5, 'si', 'media', 'Largo e veloce, mette in difficoltà il terzino. Un gol sbagliato da buona posizione.', [[43, 'largo sulla fascia']]),
      v('e10', 7.5, 'si', 'alta', 'Un gol e due cross vincenti partendo sempre dalla linea laterale. Partita modello per il suo ruolo.', [[43, 'uno contro uno']]),
      v('e11', 8, 'si', 'alta', 'Tre gol e movimenti sempre diversi: una volta sul primo palo, una sul secondo, una in profondità.', [[49, 'terzo gol'], [22, 'primo gol'], [59, 'secondo gol, sul secondo palo']]),
    ],
  },
];

const byte = (gb) => Math.round(gb * 1024 ** 3);
const video = [
  { percorso: 'app/esempio/partita.mp4', byte: byte(9.8) },
  { percorso: 'app/esempio/partita.mp4', nome: 'EA SPORTS FC 27_20261229214812.mp4', byte: byte(2.1), esempio: true },
  { percorso: 'app/esempio/partita.mp4', nome: 'EA SPORTS FC 27_20261223220340.mp4', byte: byte(1.9), esempio: true },
];

analisi[0].voti.forEach((x) => { x.gioco = GIOCO[x.giocatore]; });

module.exports = { rosa, analisi, video, TATTICA };

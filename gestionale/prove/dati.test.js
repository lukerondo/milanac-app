/* Prove delle funzioni senza pagina: node --test gestionale/prove/dati.test.js */
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const D = require('../chiavetta/MILANAC/app/dati.js');
const P = require('../chiavetta/MILANAC/app/pacchetto.js');
const finta = require('./chiavetta_finta.js');
const esempio = require('../strumenti/esempio/dati.js');
const { confronta } = require('../strumenti/resoconto.js');

const iso = (d) => (d ? D.scriviData(d) : null);

test('la data si legge dal nome del filmato', () => {
  assert.equal(iso(D.dataDaNome('EA SPORTS FC 27_20261229214530.mp4')), '2026-12-29T21:45');
  assert.equal(iso(D.dataDaNome('EA SPORTS FC™ 27_20261229214530_1.webm')), '2026-12-29T21:45');
  assert.equal(iso(D.dataDaNome('Resoconto MILANAC 2026-12-28 21.45 Dinamo Pixel.pdf')), '2026-12-28T21:45');
  assert.equal(iso(D.dataDaNome('allenamento 2026-11-03.mp4')), '2026-11-03T00:00');
  // I filmati registrati sul PC: OBS, il ripetitore di OBS, lo strumento di cattura di Windows.
  assert.equal(iso(D.dataDaNome('2026-12-29 21-48-12.mp4')), '2026-12-29T21:48');
  assert.equal(iso(D.dataDaNome('Replay 2026-12-29 21-48-12.mkv')), '2026-12-29T21:48');
  assert.equal(iso(D.dataDaNome('Registrazione schermo 2026-12-29 214812.mp4')), '2026-12-29T21:48');
  assert.equal(D.dataDaNome('EA SPORTS FC 27_20261399994530.mp4'), null);
  assert.equal(D.dataDaNome('finale.mp4'), null);
});

test('le date di Windows, italiane e americane', () => {
  assert.equal(iso(D.dataDiWindows('29/12/2026 21:45')), '2026-12-29T21:45');
  assert.equal(iso(D.dataDiWindows('05/12/2026 09:05')), '2026-12-05T09:05');
  assert.equal(iso(D.dataDiWindows('12/05/2026 09:05 PM')), '2026-12-05T21:05');
  assert.equal(iso(D.dataDiWindows('12/05/2026 12:05 AM')), '2026-12-05T00:05');
  assert.equal(iso(D.dataDiWindows('2026-12-29 21:45')), '2026-12-29T21:45');
  assert.equal(D.dataDiWindows('ieri'), null);
});

test('mesi e settimane, dalla più recente, da lunedì a domenica', () => {
  const v = ['2026-12-27T22:00', '2026-12-28T21:00', '2027-01-02T21:00', '2026-11-30T21:00', '2026-12-01T21:00'].map((x) => ({ data: D.leggiData(x), x }));
  const g = D.raggruppa(v);
  assert.deepEqual(g.map((m) => [m.titolo, m.quante, m.settimane.map((s) => s.titolo)]), [
    ['Gennaio 2027', 1, ['28 dic - 3 gen']],
    ['Dicembre 2026', 3, ['28 dic - 3 gen', '21-27 dicembre', '30 nov - 6 dic']],
    ['Novembre 2026', 1, ['30 nov - 6 dic']],
  ]);
});

test('tempi scritti a mano e mostrati', () => {
  assert.equal(D.tempo(754), '12:34');
  assert.equal(D.tempo(3723), '1:02:03');
  assert.equal(D.leggiTempo('12:34'), 754);
  assert.equal(D.leggiTempo('1:02:03'), 3723);
  for (const no of ['1:75', 'abc', '', '1:2:3:4', '-5']) assert.equal(D.leggiTempo(no), null, no);
});

test('gli indirizzi reggono spazi, accenti e segni', () => {
  assert.equal(D.indirizzo('../PS5/CREATE/Video Clips/a & b #1 100%.mp4'), '../PS5/CREATE/Video%20Clips/a%20%26%20b%20%231%20100%25.mp4');
  assert.equal(D.indirizzo('E:\\PS5\\più.mp4'), 'file:///E:/PS5/pi%C3%B9.mp4');
});

test('l\'elenco della chiavetta: percorsi, doppioni, cestino, file vuoti', () => {
  const testo = ['@radice E:\\', '@libero 123', '@video', '10|29/12/2026 21:50|E:\\PS5\\a.mp4', '10|29/12/2026 21:50|E:\\PS5\\A.MP4', '0|29/12/2026 21:50|E:\\vuoto.mp4',
    '9|29/12/2026 21:50|E:\\$RECYCLE.BIN\\S-1\\$R1.mp4', '9|29/12/2026 21:50|E:\\a\\._b.mp4', '9|29/12/2026 21:50|E:\\MILANAC\\app\\esempio\\partita.mp4',
    '9||E:\\senza data.mp4', 'riga che non c\'entra', '@tattiche', '5|29/12/2026 21:50|E:\\MILANAC\\Tattiche\\x|y.pdf'].join('\r\n');
  const c = D.leggiCartella(testo);
  assert.deepEqual(c.video.map((v) => [v.percorso, v.data]), [['../PS5/a.mp4', '2026-12-29T21:50'], ['../senza data.mp4', null]]);
  assert.deepEqual(c.tattiche.map((v) => v.percorso), ['../MILANAC/Tattiche/x|y.pdf']);
  assert.equal(c.libero, 123);
  // Se il gestionale sta in una sottocartella, i filmati fuori di lì tengono il percorso intero.
  const s = D.leggiCartella('@radice E:\\Club\n@video\n1||E:\\Club\\a.mp4\n1||E:\\Club2\\b.mp4\n1||E:\\PS5\\c.mp4');
  assert.deepEqual(s.video.map((v) => v.percorso), ['../a.mp4', 'E:\\Club2\\b.mp4', 'E:\\PS5\\c.mp4']);
});

test('un nome di file non può rompere lo script dell\'elenco', () => {
  const w = {};
  new Function('w', 'w.X=function(){/*\r\n@video\r\n9||E:\\`${alert(1)}` \' " \\u0041.mp4\r\n*/};')(w); // eslint-disable-line no-new-func
  assert.equal(D.leggiCartella(`@radice E:\\\n${D.testoDi(w.X)}`).video[0].percorso, '../`${alert(1)}` \' " /u0041.mp4');
  assert.equal(D.testoDi(undefined), '');
});

test('i dati vanno nel PDF e tornano uguali, anche con gli accenti', () => {
  const a = { ...esempio.analisi[0], sintesi: 'Perché così? “Più” è meglio: €10, ™ e 😀.' };
  const pdf = `%PDF-1.4\nroba\n${D.righePerPdf(a).join('\n')}\nstartxref\n1\n%%EOF\n`;
  const [b] = D.leggiAnalisi([{ pdf: 'x.pdf', dati: D.datiNelPdf(pdf) }]);
  assert.equal(b.sintesi, a.sintesi);
  assert.equal(b.voti.length, 11);
  assert.equal(b.pdf, 'x.pdf');
  assert.ok(D.righePerPdf(a).every((r) => r.length < 3100), 'righe corte per il comando findstr');
  assert.equal(D.datiNelPdf(pdf.replace(/%MILANAC-DATI:2.*\n/, '')), null, 'un pezzo mancante si vede');
  assert.deepEqual(D.leggiAnalisi(['non è base64!', Buffer.from('{}').toString('base64')]), []);
});

test('un\'analisi sbagliata viene fermata con parole chiare', () => {
  const buona = esempio.analisi[0];
  assert.deepEqual(D.controlla(buona), []);
  const con = (cambio) => D.controlla({ ...structuredClone(buona), ...cambio }).join(' | ');
  const voto = (cambio) => con({ voti: [{ ...buona.voti[0], ...cambio }] });
  assert.match(voto({ voto: 11 }), /da 1 a 10/);
  assert.match(voto({ voto: 7.3 }), /mezzo punto/);
  assert.equal(voto({ voto: null, compito: null }), '');
  assert.match(voto({ motivo: 'x'.repeat(421) }), /massimo è 420/);
  assert.match(voto({ motivo: 'Bravo.' }), /manca il perché/);
  assert.match(voto({ ruolo: 'LIBERO' }), /ruolo sconosciuto/);
  assert.match(voto({ gioco: 12 }), /voto dato dal gioco/);
  assert.match(voto({ momenti: [{ t: 5, testo: 'x', video: 3 }] }), /video che non c'è/);
  assert.match(con({ voti: [buona.voti[0], buona.voti[0]] }), /due voti/);
  assert.match(con({ limiti: '' }), /limiti/);
  assert.match(con({ avversario: '' }), /avversario/);
  // Ogni voto si deve poter controllare sul filmato.
  const m = { t: 5, testo: 'x' };
  assert.match(voto({ voto: 6, momenti: [] }), /serve almeno un momento/);
  assert.match(voto({ voto: 8, compito: 'si', momenti: [m, m] }), /almeno tre momenti/);
  assert.match(voto({ voto: 4.5, compito: 'no', momenti: [m] }), /almeno tre momenti/);
  assert.match(voto({ voto: 7, compito: 'parte', momenti: [m] }), /compito deve essere rispettato/);
  assert.match(voto({ regole: '3' }), /elenco di numeri/);
  for (const a of esempio.analisi) assert.deepEqual(D.controlla(a), [], a.id);
});

test('l\'analisi si confronta con il pacchetto da cui viene', () => {
  const a = structuredClone(esempio.analisi[0]);
  const scheda = { id: a.id, video: 'partita.mp4', durata: 70, rosa: esempio.rosa.map((g) => ({ id: g.id, nome: g.nome, gamertag: g.gamertag })) };
  assert.deepEqual(confronta(a, scheda), []);
  const con = (cambio) => { const b = structuredClone(a); cambio(b); return confronta(b, scheda).join(' | '); };
  const [uno, due] = a.voti;
  assert.match(con((b) => { b.voti[0].giocatore = due.giocatore; }), new RegExp(`${uno.nome}: l'id ${due.giocatore} nella rosa è di ${due.nome}`));
  assert.match(con((b) => { b.voti[0].giocatore = 'zzz'; }), /non è nella rosa/);
  assert.match(con((b) => { b.voti[0].giocatore = ''; }), /manca il suo id/);
  assert.match(con((b) => { b.video = [{ file: 'altra.mp4' }]; }), /non contiene il filmato del pacchetto: partita\.mp4/);
  assert.match(con((b) => { b.voti[0].momenti = [{ t: 71, testo: 'x' }]; }), /1:11 è oltre la fine del filmato \(1:10\)/);
  assert.match(con((b) => { b.id = 'un-altro-id'; }), /"id" deve restare/);
  assert.deepEqual(confronta(a, { video: 'partita.mp4' }), [], 'senza rosa si controlla il resto');
});

test('un campo sbagliato in un resoconto non ferma gli altri', () => {
  const buona = esempio.analisi[0];
  const prova = (a, come) => {
    const [b] = D.leggiAnalisi([Buffer.from(JSON.stringify(a)).toString('base64')]);
    if (!b) return;
    const p = D.partite({ analisi: [b] });
    assert.equal(p.length, 1, come);
    for (const g of D.giocatori(esempio.rosa, p)) for (const v of g.voti) assert.ok(Array.isArray(v.regole) && Array.isArray(v.momenti) && typeof v.motivo === 'string', come);
  };
  for (const a of finta.rovinate(buona)) prova(a.analisi, a.come);
  const [b] = D.leggiAnalisi([Buffer.from(JSON.stringify({ ...buona, voti: [{ ...buona.voti[0], regole: '3', voto: '8' }] })).toString('base64')]);
  assert.deepEqual(b.voti[0].regole, ['3'], 'quello che si capisce si tiene');
  assert.equal(b.voti[0].voto, null);
});

test('un resoconto rifatto prende il posto del vecchio', () => {
  const vecchia = { ...esempio.analisi[0], creata: '2026-12-29T10:00', pdf: 'a.pdf' };
  const nuova = { ...esempio.analisi[0], creata: '2026-12-29T18:00', pdf: 'a (1).pdf', sintesi: 'Nuova' };
  for (const ordine of [[vecchia, nuova], [nuova, vecchia]]) {
    const p = D.partite({ video: [], analisi: ordine });
    assert.equal(p.length, 1);
    assert.equal(p[0].analisi.sintesi, 'Nuova');
    assert.deepEqual(D.resocontiValidi([{ percorso: 'a.pdf' }, { percorso: 'a (1).pdf' }, { percorso: 'altro.pdf' }], ordine).map((r) => r.percorso), ['a (1).pdf', 'altro.pdf']);
  }
});

test('partite, voti e giocatori si uniscono', () => {
  const video = [{ percorso: '../PS5/partita.mp4', byte: 5 }, { percorso: '../copia/partita.mp4', byte: 9 }, { percorso: '../PS5/EA SPORTS FC 27_20261229214812.mp4', byte: 7 }];
  const p = D.partite({ video, analisi: esempio.analisi, modifiche: { video: { 'ea sports fc 27_20261229214812.mp4': { tipo: 'coppa', avversario: 'Pixel', risultato: { noi: 1, loro: 0 }, squadra: 'milanac' } } } });
  assert.equal(p.length, 7);
  assert.equal(D.titolo(p[0]), 'Pixel');
  assert.equal(D.esito(p[0].risultato), 'V');
  assert.equal(p[1].video[0].percorso, '../copia/partita.mp4', 'di due copie vale la più grande');
  const g = D.giocatori(esempio.rosa, p);
  const moretti = g.find((x) => x.nome === 'Moretti');
  assert.equal(moretti.partite, 5);
  assert.equal(D.numero(moretti.media, 1), '7,2');
  assert.deepEqual(moretti.voti.map((v) => v.voto), [8, 6, 7.5, 7.5, 7]);
  // La media è arrotondata una volta sola: 6,95 si legge 7,0 e ha il colore di un 7.
  assert.equal(D.media([7, 7, 7, 7, 7, 7, 7, 7, 7, 6.5]), 7);
  assert.equal(D.fascia(D.media([7, 7, 7, 7, 7, 7, 7, 7, 7, 6.5])), 'buono');
  assert.equal(D.media([]), null);
});

test('un voto non finisce mai alla persona sbagliata', () => {
  const p = D.partite({ analisi: esempio.analisi });
  const vero = esempio.rosa.find((x) => x.nome === 'Moretti');
  const quanti = (g) => g.map((x) => [x.id, !!x.fuoriRosa, x.voti.length]);
  // Moretti è andato via e ne è arrivato un altro: i voti restano a chi li ha presi.
  const dopo = D.giocatori([...esempio.rosa.filter((x) => x !== vero), { id: 'nuovo', nome: 'Moretti', ruolo: 'ATT' }], p).filter((x) => x.nome === 'Moretti');
  assert.deepEqual(quanti(dopo), [['nuovo', false, 0], [vero.id, true, 5]]);
  // Senza l'id nel voto si guarda il nome, poi il nome online; tra due uguali non si sceglie.
  const senzaId = (nome) => D.partite({ analisi: [{ ...esempio.analisi[0], voti: [{ ...esempio.analisi[0].voti[0], giocatore: '', nome }] }] });
  const rosa = [{ id: 'a', nome: 'Rossi', gamertag: 'Bianchi' }, { id: 'b', nome: 'Bianchi', gamertag: 'bb_7' }, { id: 'c', nome: 'Verdi', gamertag: 'x' }, { id: 'd', nome: 'Verdi', gamertag: 'y' }];
  const diChi = (nome) => quanti(D.giocatori(rosa, senzaId(nome)).filter((x) => x.voti.length))[0].slice(0, 2);
  assert.deepEqual(diChi('Bianchi'), ['b', false], 'il nome vale più del nome online di un altro');
  assert.deepEqual(diChi('BB_7'), ['b', false]);
  assert.deepEqual(diChi('Verdi'), ['n-verdi', true]);
});

test('il regolamento scritto in Blocco note', () => {
  const a = D.leggiRegolamento('\uFEFF# 1. Patto\r\n\r\n**Rispetto** prima.\r\n\r\nAltro.\r\n# 2. Orari\r\nAlle 21:30.');
  assert.deepEqual(a, [{ titolo: '1. Patto', testo: '**Rispetto** prima.\n\nAltro.' }, { titolo: '2. Orari', testo: 'Alle 21:30.' }]);
  assert.deepEqual(D.leggiRegolamento(''), []);
});

test('lo zip del pacchetto si apre con gli attrezzi di tutti', async () => {
  const z = new P.Zip(new Date(2026, 11, 29, 21, 45, 30));
  z.aggiungi('f_00000.00.webp', new Uint8Array([1, 2, 3, 250]));
  z.aggiungi('più.txt', 'così');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'zip-'));
  const f = path.join(dir, 'a.zip');
  // Si richiude con altri dati quante volte serve: le immagini restano quelle.
  z.riponi();
  z.chiudi([['partita.json', 'prima']]);
  fs.writeFileSync(f, Buffer.from(await z.chiudi([['partita.json', 'dopo']]).arrayBuffer()));
  const py = 'import zipfile,sys;z=zipfile.ZipFile(sys.argv[1]);assert z.testzip() is None;print(ascii([(i.filename,i.date_time) for i in z.infolist()]),b" ".join(map(z.read,z.namelist()[1:])).decode().encode("ascii","backslashreplace").decode())';
  const python = process.platform === 'win32' ? 'python' : 'python3';
  assert.equal(execFileSync(python, ['-I', '-c', py, f]).toString().trim(), "[('f_00000.00.webp', (2026, 12, 29, 21, 45, 30)), ('pi\\xf9.txt', (2026, 12, 29, 21, 45, 30)), ('partita.json', (2026, 12, 29, 21, 45, 30))] cos\\xec dopo");
  fs.rmSync(dir, { recursive: true });
  assert.equal(P.crc32(new TextEncoder().encode('123456789')), 0xcbf43926);
  assert.deepEqual(P.tempi(10, 16, 2), [10, 12, 14]);
  assert.equal(P.nomeFotogramma(754), 'f_00754.00');
});

test('nel programma non ci sono dati veri', () => {
  const m = path.join(finta.RADICE, 'MILANAC');
  for (const d of ['Dati', 'Resoconti', 'Rosa', 'Tattiche', 'Regolamento', 'Video']) {
    const dentro = fs.existsSync(path.join(m, d)) ? fs.readdirSync(path.join(m, d)) : [];
    assert.deepEqual(dentro, [], `${d} deve essere vuota: il repository è pubblico`);
  }
});

test('l\'avvio è scritto come lo vuole Windows', () => {
  const b = fs.readFileSync(path.join(finta.RADICE, 'Apri MILANAC.bat'), 'latin1');
  assert.ok(/^[\x09\x0a\x0d\x20-\x7e]*$/.test(b), 'solo lettere senza accento');
  const salti = [...b.matchAll(/goto (\w+)|call :(\w+)/g)].map((x) => x[1] || x[2]);
  for (const s of salti) assert.ok(new RegExp(`^:${s}\\r?$`, 'm').test(b), `manca :${s}`);
});

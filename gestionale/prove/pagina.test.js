/* Prove della pagina in un browser vero, aperta da una cartella come sulla chiavetta.
     node --test gestionale/prove/pagina.test.js */
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const finta = require('./chiavetta_finta.js');
const { tmp, piena, vuota, apri, titolo, avvisi, mai, filmato } = require('./pagina_attrezzi.js')(test);

test('chiavetta vuota: si vede l\'esempio, dichiarato', async () => {
  const p = await apri(vuota);
  assert.match(await p.locator('.nastro').textContent(), /^Esempio\. Giocatori, partite e voti qui sono inventati/);
  assert.equal(await p.locator('.tessera').count(), 15);
  assert.equal(await p.locator('#elenco .riga').count(), 8);
  await p.click('#apri-guida');
  await titolo(p, 'Come si usa');
  assert.equal(await p.locator('.guida > li').count(), 6);
  assert.equal(await p.locator('.versione').textContent(), 'Versione: di prova');
  assert.equal(await p.evaluate(() => [document.scrollingElement.scrollTop, document.body.scrollTop, document.querySelector('.testata').getBoundingClientRect().top].join()), '0,0,0');
  await p.getByRole('button', { name: 'Torna ai tuoi dati' }).click();
  assert.match(await p.locator('.invito').textContent(), /Scarica la rosa per il gestionale/);
  await p.getByRole('button', { name: 'Guarda un esempio' }).click();
  assert.equal(await p.locator('.tessera').count(), 15);
  await p.fine();
});

test('chiavetta piena: filmati, resoconti, rosa e regolamento veri', async () => {
  const p = await apri(piena);
  assert.equal(await p.locator('.nastro').count(), 0, 'niente esempio');
  assert.match(await p.locator('#chiavetta').textContent(), /^3 video, 7 MB\. Liberi /);
  const righe = await p.locator('#elenco .riga-testo b').allTextContents();
  assert.ok(righe.includes('Video delle 21:48') && righe.includes('Vero Filmato') && righe.includes('Dinamo Pixel'), righe.join());
  assert.deepEqual(await p.locator('.mese h2').allTextContents(), ['Dicembre 20267', 'Novembre 20262']);
  assert.equal(await p.locator('#destra summary').first().textContent(), '1. Il nostro patto');
  assert.match(await p.locator('#destra').textContent(), /Rispetto prima di tutto, perché siamo/);
  await p.fill('#sinistra input[type=search]', 'novembre');
  assert.equal(await p.locator('#elenco .riga').count(), 2);
  await p.fill('#sinistra input[type=search]', 'pixel');
  assert.deepEqual(await p.locator('#elenco .riga-testo b').allTextContents(), ['Dinamo Pixel']);
  await p.fill('#sinistra input[type=search]', '');
  await p.getByRole('button', { name: /^Da analizzare/ }).click();
  assert.equal(await p.locator('#elenco .riga').count(), 2);
  await p.getByRole('tab', { name: /Resoconti/ }).click();
  assert.equal(await p.locator('#elenco .riga').count(), 7);
  await p.getByRole('tab', { name: /Tattiche/ }).click();
  assert.deepEqual(await p.locator('#elenco .riga-testo b').allTextContents(), ['4-2-3-1 dell\'inverno']);
  await p.fine();
});

test('dalla carta al voto, dal voto al punto del filmato', async () => {
  const p = await apri(piena);
  await p.locator('.tessera[aria-label^="Moretti"]').click();
  await titolo(p, 'Moretti');
  assert.equal(await p.locator('.giudizio').count(), 6);
  assert.match(await p.locator('.dati').textContent(), /Media voto7,3 su 10Partite con voto6Voto più alto8/);
  const vero = p.locator('.giudizio', { hasText: 'Vero Filmato' });
  await vero.locator('.momenti a').nth(1).click();
  await titolo(p, 'MILANAC 3-1 Vero Filmato');
  await p.waitForFunction(() => { const v = document.querySelector('.lettore video'); return v.readyState >= 1 && Math.abs(v.currentTime - 20) < 0.6; });
  await p.locator('.schemi .momenti a').first().click();
  await p.waitForFunction(() => { const v = document.querySelector('.lettore video'); return v.currentTime >= 3.9 && v.currentTime < 12; });
  // Dal voto all'articolo del regolamento; qui il regolamento è un altro e il 3 non c'è: nessun pulsante a vuoto.
  assert.equal(await p.locator('.citata').count(), 0);
  await p.goBack();
  await titolo(p, 'Moretti');
  // Un filmato che non è più sulla chiavetta: i voti restano, e lo si dice.
  await p.locator('.giudizio', { hasText: 'Dinamo Pixel' }).locator('h2 a').click();
  await titolo(p, 'MILANAC 3-1 Dinamo Pixel');
  assert.match(await p.locator('.problema').textContent(), /Non trovo il filmato/);
  await p.fine();
});

test('un nome di filmato pieno di segni si apre lo stesso', async () => {
  const p = await apri(piena);
  await p.locator('#elenco .riga', { hasText: 'dom 20 dic' }).click();
  await p.waitForFunction(() => document.querySelector('.lettore video').readyState >= 1);
  assert.equal(await p.locator('.problema').isVisible(), false);
  await p.fine();
});

test('gestionale sul PC, filmati sulla chiavetta: si vedono', { skip: !process.env.CHIAVETTA && 'solo su Windows, con due dischi' }, async () => {
  const dove = path.join(tmp, 'pc');
  finta.crea(dove);
  const radice = `${dove}\\`;
  const filmato2 = path.join(piena, finta.PS5, 'EA SPORTS FC 27_20261229214812.mp4');
  fs.writeFileSync(path.join(dove, 'MILANAC/Dati/elenco.js'), `window.MILANAC_CARTELLA=function(){/*\r\n@radice ${radice}\r\n@video\r\n1790123|29/12/2026 22:05|${filmato2}\r\n*/};\r\n`);
  assert.notEqual(path.parse(dove).root, path.parse(filmato2).root);
  const p = await apri(dove);
  await p.locator('#elenco .riga', { hasText: 'Video delle 21:48' }).click();
  await p.waitForFunction(() => document.querySelector('.lettore video').readyState >= 1);
  assert.equal(await p.locator('.problema').isVisible(), false);
  await p.fine();
});

test('la regola citata si apre a destra e la testata resta al suo posto', async () => {
  for (const [largo, alto] of [[1366, 768], [1920, 1080]]) {
    const p = await apri(vuota, { largo, alto });
    await p.evaluate(() => { location.hash = '#giocatore/e09'; });
    await p.locator('.citata').first().click();
    await p.waitForTimeout(80);
    assert.match(await p.locator('#destra .citato summary').textContent(), /^3\. /);
    assert.equal(await p.evaluate(() => document.querySelector('.testata').getBoundingClientRect().top), 0);
    await p.fine();
  }
});

test('un resoconto senza i voti dentro lo dice', async () => {
  const dove = path.join(tmp, 'muta');
  finta.crea(dove, { resoconti: false });
  const nome = 'Resoconto MILANAC 2026-12-29 21.48 Senza Voti.pdf';
  fs.writeFileSync(path.join(dove, 'MILANAC/Resoconti', nome), '%PDF-1.4 ristampato');
  finta.comeAvvio(dove, { nuovi: [nome] });
  const p = await apri(dove, { prima: mai });
  assert.match((await avvisi(p)).join('\n'), /In Resoconto MILANAC 2026-12-29 21\.48 Senza Voti\.pdf non trovo i voti: si apre, ma non aggiorna le carte/);
  await p.getByRole('tab', { name: /Resoconti/ }).click();
  assert.match(await p.locator('#elenco .riga').textContent(), /Dentro non ci sono i voti/);
  await p.setInputFiles('#scegli-file', path.join(dove, 'MILANAC/Resoconti', nome));
  await p.waitForFunction(() => document.querySelectorAll('#avvisi .avviso').length >= 4);
  assert.match((await avvisi(p)).join('\n'), /Resoconto aggiunto/);
  await p.fine();
});

test('con la sola tattica del capitano non si vede più l\'esempio', async () => {
  const dove = path.join(tmp, 'tattica');
  finta.crea(dove, { resoconti: false, rosa: false });
  fs.rmSync(path.join(dove, 'PS5'), { recursive: true });
  fs.rmSync(path.join(dove, 'MILANAC/Video'), { recursive: true });
  finta.comeAvvio(dove);
  const p = await apri(dove);
  assert.equal(await p.locator('.nastro').count(), 0);
  assert.doesNotMatch(await p.locator('#sinistra').textContent(), /null/);
  await p.getByRole('tab', { name: /Tattiche/ }).click();
  assert.deepEqual(await p.locator('#elenco .riga-testo b').allTextContents(), ['4-2-3-1 dell\'inverno']);
  await p.fine();
});

test('file aggiunti a mano: resoconto, tattica, rosa, regolamento, e uno sbagliato', async () => {
  const p = await apri(vuota, { prima: mai });
  const rosa = path.join(tmp, 'Rosa MILANAC 2026-12-29.json');
  fs.writeFileSync(rosa, JSON.stringify(finta.laRosa()));
  const reg = path.join(tmp, 'regole.txt');
  fs.writeFileSync(reg, '# 1. Solo questo\n\nPuntuali.');
  const no = path.join(tmp, 'altro.json');
  fs.writeFileSync(no, '{"a":1}');
  const word = path.join(tmp, 'Tattica del capitano.docx');
  fs.writeFileSync(word, 'PK');
  await p.setInputFiles('#scegli-file', [rosa, reg, no, word, filmato('EA SPORTS FC 27_20261229214812.mp4'), path.join(finta.ESEMPIO, 'Tattica 4-2-3-1 di esempio.pdf'), path.join(finta.ESEMPIO, 'Resoconto MILANAC 2026-12-28 21.45 Dinamo Pixel.pdf')]);
  await p.waitForFunction(() => document.querySelectorAll('#avvisi .avviso').length >= 7);
  const testi = (await avvisi(p)).join('\n');
  assert.match(testi, /Rosa aggiornata, ma solo finché questa finestra è aperta\. Per tenerlo copia il file nella cartella MILANAC, dentro Rosa\./);
  assert.match(testi, /altro\.json non è un resoconto, una tattica, la rosa o un regolamento/);
  assert.match(testi, /capitano\.docx: qui serve un PDF/);
  assert.match(testi, /214812\.mp4: un filmato non si aggiunge da qui\. Copialo nella cartella MILANAC, dentro Video/);
  await titolo(p, 'MILANAC 3-1 Dinamo Pixel');
  assert.equal(await p.locator('#destra summary').count(), 1);
  assert.equal(await p.locator('.nastro').count(), 0);
  await p.fine();
});

test('una rosa rovinata non blocca il resto', async () => {
  const p = await apri(piena, { prima: () => { Object.defineProperty(window, 'MILANAC_ROSA', { get: () => function r() { /*{"tipo":"milanac-ro*/ }, set() {} }); } });
  assert.match((await avvisi(p)).join(), /Il file della rosa non si legge/);
  assert.ok(await p.locator('.tessera').count() >= 15, 'i giocatori con un voto si vedono lo stesso');
  await p.fine();
});

test('due con lo stesso nome, uno prestato all\'altra squadra, un regolamento suo', async () => {
  const base = require('../strumenti/esempio/dati.js').analisi[0];
  const voto = (giocatore, nome, altro) => ({ ...base.voti[0], giocatore, nome, regole: ['3'], ...altro });
  const dove = path.join(tmp, 'omonimi');
  finta.conResoconti(dove, [
    { ...base, esempio: undefined, id: 'futuro-1', squadra: 'futuro', avversario: 'Uno', voti: [voto('a', 'Rossi', { voto: 6 }), voto('b', 'Rossi', { voto: 7, ruolo: 'ATT' })] },
  ], {
    giocatori: [{ id: 'a', nome: 'Rossi', ruolo: 'POR', squadre: ['milanac'] }, { id: 'b', nome: 'Rossi', ruolo: 'ATT', squadre: ['futuro'] }, { id: 'c', nome: 'Verdi', ruolo: 'DC', squadre: ['milanac'] }],
    regolamento: '# 1. Orari\n\nAlle 21:30.\n\n# 2. Dinamiche di gioco\n\nOgnuno il suo ruolo.\n\n# 3. Multe\n\nUna pizza.',
  });
  const p = await apri(dove);
  await p.click('.squadre button:nth-child(3)');
  assert.equal(await p.locator('.tessera').count(), 2, 'chi ha giocato con il FUTURO si vede anche se è del MILANAC');
  await p.locator('#elenco .riga').first().click();
  assert.deepEqual(await p.locator('.voti h3 a').evaluateAll((n) => n.map((a) => a.getAttribute('href'))), ['#giocatore/a', '#giocatore/b']);
  // L'articolo 3 dell'app qui è il 2: conta il titolo, non il numero.
  assert.equal(await p.locator('.citata').first().textContent(), '2. Dinamiche di gioco');
  await p.locator('.citata').first().click();
  assert.equal(await p.locator('#destra .citato summary').textContent(), '2. Dinamiche di gioco');
  await p.fine();
});

test('un resoconto rovinato non blocca la pagina', async () => {
  const base = require('../strumenti/esempio/dati.js').analisi[0];
  const dove = path.join(tmp, 'rovinati');
  // Tutti in una volta: ogni partita ha un campo sbagliato diverso, ed è la sola a poterne soffrire.
  const casi = finta.rovinate({ ...base, esempio: undefined });
  finta.conResoconti(dove, casi.map(({ analisi, come }, i) => (/^id /.test(come) ? analisi : { ...analisi, id: `prova-${i}` })), { giocatori: finta.laRosa().giocatori });
  const p = await apri(dove);
  const quante = await p.locator('#elenco .riga').count();
  assert.ok(quante > casi.length - 12, `${quante} partite per ${casi.length} resoconti`);
  // Le si apre tutte, e tutte le schede dei giocatori.
  const vuote = await p.evaluate(async () => {
    const guai = [];
    const dove2 = [...document.querySelectorAll('#elenco .riga, .tessera')].map((a) => a.getAttribute('href'));
    for (const h of dove2) {
      location.hash = h;
      await new Promise((ok) => { window.addEventListener('hashchange', () => setTimeout(ok), { once: true }); });
      if (!document.querySelector('#centro .giudizio, #centro .voti, #centro .giudizi, #centro .niente')) guai.push(h);
    }
    return guai;
  });
  assert.deepEqual(vuote.slice(0, 3), []);
  await p.fine();
});

test('tornando indietro si ritrova il punto dov\'eri, e un indirizzo storto non rompe niente', async () => {
  const p = await apri(vuota);
  await p.evaluate(() => { document.getElementById('centro').scrollTop = 420; document.querySelectorAll('.tessera')[12].click(); });
  await p.waitForFunction(() => location.hash.startsWith('#giocatore') && document.getElementById('centro').scrollTop === 0);
  await p.goBack();
  await p.waitForFunction(() => document.querySelector('.tessera') && document.getElementById('centro').scrollTop === 420);
  await p.evaluate(() => { location.hash = '#giocatore/%E0%A4%A'; });
  await titolo(p, 'La rosa');
  await p.fine();
});

test('ogni larghezza: niente che esce, niente scritte minuscole', async () => {
  for (const [largo, alto] of [[1920, 1080], [1366, 768], [1024, 768], [800, 900], [390, 800]]) {
    const p = await apri(vuota, { largo, alto });
    for (const dove of ['#rosa', '#giocatore/e08', '#partita/a-2026-12-28-2145', '#partita/v-ea sports fc 27_20261229214812.mp4', '#guida']) {
      await p.evaluate((h) => { location.hash = h; }, dove);
      await p.waitForTimeout(60);
      const guai = await p.evaluate(() => {
        const visto = (e) => e.getClientRects().length && !e.closest('.solo-voce,.nascosto,.carta,video');
        const elenco = [];
        for (const c of document.querySelectorAll('.colonna')) if (visto(c) && c.scrollWidth > c.clientWidth + 1) elenco.push(`${c.id} scorre di lato`);
        for (const e of document.querySelectorAll('body *')) {
          if (!visto(e)) continue;
          const r = e.getBoundingClientRect();
          if (r.width && r.right > innerWidth + 1) elenco.push(`${e.tagName}.${e.className} esce`);
          if ([...e.childNodes].some((n) => n.nodeType === 3 && n.data.trim()) && parseFloat(getComputedStyle(e).fontSize) < 13) elenco.push(`"${e.textContent.slice(0, 20)}" è piccola`);
        }
        return elenco.slice(0, 4);
      });
      assert.deepEqual(guai, [], `${largo} ${dove}`);
    }
    // Le linguette restano nella colonna anche dopo cento partite.
    const troppo = await p.evaluate(() => {
      const numeri = [...document.querySelectorAll('.sinistra .linguette .quanti')];
      for (const q of numeri) q.textContent = q === numeri[1] ? '99' : '100';
      const l = document.querySelector('.sinistra .linguette');
      return l.scrollWidth - l.clientWidth;
    });
    assert.ok(troppo <= 0, `${largo}: le linguette escono di ${troppo} px`);
    await p.fine();
  }
});

test('la pagina non parla con internet', async () => {
  const p = await apri(piena);
  const fuori = [];
  p.on('request', (r) => { if (!/^(file|data|blob):/.test(r.url())) fuori.push(r.url()); });
  await p.reload();
  const esito = await p.evaluate(() => fetch('https://example.com').then(() => 'passata', () => 'bloccata'));
  assert.equal(esito, 'bloccata');
  assert.deepEqual(fuori, []);
  p.errori = p.errori.filter((e) => !/Content Security Policy|Refused to connect|violates/.test(e));
  await p.fine();
});

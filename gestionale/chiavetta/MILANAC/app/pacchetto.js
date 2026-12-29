/* MILANAC, gestionale delle partite: il pacchetto per l'analisi.
   Un filmato della PS5 pesa gigabyte e in chat non si può allegare. Qui la pagina ne ricava i
   fotogrammi e li mette in uno o più file zip abbastanza leggeri, con i dati della partita e la rosa.
   Lavora tutto sul PC: il filmato non cambia e non va su internet. */
(function (radice) {
  'use strict';

  const LIMITE = 24 * 1024 * 1024; // peso massimo di ogni zip: gli allegati grandi in chat non arrivano
  const QUALITA = 0.62;

  // ---------------------------------------------------------------- zip senza compressione

  const TABELLA = Uint32Array.from({ length: 256 }, (_, n) => {
    let c = n;
    for (let k = 0; k < 8; k += 1) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    return c >>> 0;
  });
  function crc32(byte) {
    let c = 0xffffffff;
    for (let i = 0; i < byte.length; i += 1) c = TABELLA[(c ^ byte[i]) & 255] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  }

  /** Uno zip che contiene i file così come sono (le immagini sono già compresse). */
  class Zip {
    constructor(quando) {
      const d = quando || new Date();
      this.ora = (d.getHours() << 11) | (d.getMinutes() << 5) | (d.getSeconds() >> 1);
      this.giorno = ((d.getFullYear() - 1980) << 9) | ((d.getMonth() + 1) << 5) | d.getDate();
      this.pezzi = [];
      this.indice = [];
      this.byte = 0;
      this.quanti = 0;
    }

    aggiungi(nome, contenuto) {
      const dati = typeof contenuto === 'string' ? new TextEncoder().encode(contenuto) : contenuto;
      const n = new TextEncoder().encode(nome);
      const crc = crc32(dati);
      const testa = new DataView(new ArrayBuffer(30));
      const coda = new DataView(new ArrayBuffer(46));
      const comuni = (v, da) => {
        v.setUint16(da, 20, true); // versione
        v.setUint16(da + 2, 0x0800, true); // nomi in UTF-8
        v.setUint16(da + 6, this.ora, true);
        v.setUint16(da + 8, this.giorno, true);
        v.setUint32(da + 10, crc, true);
        v.setUint32(da + 14, dati.length, true);
        v.setUint32(da + 18, dati.length, true);
        v.setUint16(da + 22, n.length, true);
      };
      testa.setUint32(0, 0x04034b50, true);
      comuni(testa, 4);
      coda.setUint32(0, 0x02014b50, true);
      coda.setUint16(4, 20, true);
      comuni(coda, 6);
      coda.setUint32(42, this.byte, true);
      this.pezzi.push(testa.buffer, n, dati);
      this.indice.push(coda.buffer, n);
      this.byte += 30 + n.length + dati.length;
      this.quanti += 1;
    }

    /** Quello che c'è passa dalla memoria della pagina a quella del browser, che può metterlo su disco. */
    riponi() { this.pezzi = [new Blob(this.pezzi)]; }

    /** Il file finito, con in fondo gli [altri], coppie nome e testo. Si può rifare con altri diversi. */
    chiudi(altri = []) {
      const z = Object.assign(new Zip(), this, { pezzi: [...this.pezzi], indice: [...this.indice] });
      for (const [nome, testo] of altri) z.aggiungi(nome, testo);
      const indice = new Blob(z.indice);
      const fine = new DataView(new ArrayBuffer(22));
      fine.setUint32(0, 0x06054b50, true);
      fine.setUint16(8, z.quanti, true);
      fine.setUint16(10, z.quanti, true);
      fine.setUint32(12, indice.size, true);
      fine.setUint32(16, z.byte, true);
      return new Blob([...z.pezzi, indice, fine.buffer], { type: 'application/zip' });
    }
  }

  // ---------------------------------------------------------------- fotogrammi

  const evento = (oggetto, nome, millisecondi) => new Promise((ok, no) => {
    const fine = (esito, valore) => {
      clearTimeout(timer);
      oggetto.removeEventListener(nome, bene);
      oggetto.removeEventListener('error', male);
      esito(valore);
    };
    const bene = () => fine(ok);
    const male = () => fine(no, new Error('illeggibile'));
    const timer = setTimeout(() => fine(no, new Error('fermo')), millisecondi);
    oggetto.addEventListener(nome, bene);
    oggetto.addEventListener('error', male);
  });

  /** Apre il filmato scelto e dice quanto dura. Da chiudere con .chiudi(). */
  async function apri(file) {
    const video = document.createElement('video');
    video.muted = true;
    video.preload = 'auto';
    const url = URL.createObjectURL(file);
    video.src = url;
    const chiudi = () => { video.removeAttribute('src'); video.load(); URL.revokeObjectURL(url); };
    try {
      await evento(video, 'loadedmetadata', 60000);
      if (!Number.isFinite(video.duration)) {
        // I WebM senza durata scritta: si va in fondo e la durata compare.
        video.currentTime = 1e7;
        await evento(video, 'durationchange', 60000);
      }
      if (!video.videoWidth) throw new Error('illeggibile');
    } catch (e) {
      chiudi();
      throw e;
    }
    return { video, durata: video.duration, larghezza: video.videoWidth, altezza: video.videoHeight, chiudi };
  }

  async function vaiA(video, t) {
    if (Math.abs(video.currentTime - t) < 0.001 && video.readyState >= 2) return;
    const arrivato = evento(video, 'seeked', 30000);
    video.currentTime = t;
    await arrivato;
  }

  /** I tempi dei fotogrammi: ogni [passo] secondi da [da] ad [a]. */
  function tempi(da, a, passo) {
    const elenco = [];
    for (let i = 0; da + i * passo < a - 0.05 && i < 20000; i += 1) elenco.push(Math.round((da + i * passo) * 100) / 100);
    return elenco;
  }

  const nomeFotogramma = (t) => `f_${t.toFixed(2).padStart(8, '0')}`;

  /** Prepara gli zip. [nome] è quello del filmato sulla chiavetta, anche se il file scelto ne ha un altro: è
      quello che lega il resoconto alla partita. [avanza] riceve {fatti, totale, byte, mancano}; [fermo] dice se smettere.
      Restituisce quante parti sono, ognuna sotto il limite di peso, e chiudi(scheda) che ne dà i Blob: la scheda
      della partita arriva alla fine perché chi aspetta intanto la compila, e può correggerla anche dopo. */
  async function prepara({ file, nome, da, a, passo, larghezza, avanza, fermo, limite }) {
    const aperto = await apri(file);
    try {
      const { video } = aperto;
      const fine = Math.min(a || aperto.durata, aperto.durata);
      const elenco = tempi(da || 0, fine, passo);
      const largo = Math.min(larghezza, aperto.larghezza);
      const alto = Math.round((largo * aperto.altezza) / aperto.larghezza);
      const tela = document.createElement('canvas');
      tela.width = largo;
      tela.height = alto;
      const penna = tela.getContext('2d', { alpha: false });
      const parti = [new Zip()];
      const inizio = performance.now();
      let byte = 0;
      let immagine;
      const scatta = async () => {
        penna.drawImage(video, 0, 0, largo, alto);
        immagine = await new Promise((ok) => { tela.toBlob(ok, 'image/webp', QUALITA); });
        if (!immagine) throw new Error('illeggibile');
        return new Uint8Array(await immagine.arrayBuffer());
      };
      let prima = new Uint8Array();
      for (let i = 0; i < elenco.length; i += 1) {
        if (fermo && fermo()) return null;
        await vaiA(video, elenco[i]);
        let dati = await scatta();
        // Ogni tanto il browser dà ancora il fotogramma di prima: se è identico si torna sul punto e si riscatta.
        if (dati.length === prima.length && dati.every((n, k) => n === prima[k])) {
          await vaiA(video, Math.max(0, elenco[i] - 0.02));
          await vaiA(video, elenco[i]);
          dati = await scatta();
        }
        prima = dati;
        let zip = parti[parti.length - 1];
        if (zip.quanti && zip.byte + dati.length > (limite || LIMITE)) { zip.riponi(); zip = new Zip(); parti.push(zip); }
        zip.aggiungi(`${nomeFotogramma(elenco[i])}.${immagine.type === 'image/webp' ? 'webp' : 'png'}`, dati);
        byte += dati.length;
        if (avanza) {
          const passati = (performance.now() - inizio) / 1000;
          avanza({ fatti: i + 1, totale: elenco.length, byte, mancano: (passati / (i + 1)) * (elenco.length - i - 1) });
        }
      }
      parti[parti.length - 1].riponi();
      const chiudi = (scheda) => parti.map((zip, i) => zip.chiudi([
        ['partita.json', JSON.stringify({
          tipo: 'milanac-pacchetto', versione: 1, ...scheda,
          video: nome || file.name, durata: Math.round(aperto.durata * 100) / 100, da: da || 0, a: fine, passo,
          larghezza: largo, altezza: alto, originale: `${aperto.larghezza}x${aperto.altezza}`,
          fotogrammi: elenco.length, parte: i + 1, parti: parti.length,
        }, null, 1)],
        ['LEGGIMI.txt', 'Pacchetto del gestionale MILANAC: i fotogrammi di una partita.\r\n'
          + 'Il nome di ogni immagine è il secondo del video (f_00754.00 = 12:34).\r\n'
          + 'Per analizzarla: skill "analisi-partita" del repository lukerondo/milanac-app.\r\n'],
      ]));
      return { quante: parti.length, chiudi };
    } finally {
      aperto.chiudi();
    }
  }

  const Pacchetto = { LIMITE, Zip, crc32, tempi, nomeFotogramma, apri, prepara };
  if (typeof module !== 'undefined' && module.exports) module.exports = Pacchetto;
  else radice.Pacchetto = Pacchetto;
})(typeof window === 'undefined' ? globalThis : window);

#!/usr/bin/env node
// Disegna le scene del club (immagini originali, generate da qui) e le salva in PNG;
// tools/scene/genera.sh le converte in WebP dentro assets/scene/.
//
// - stadio: lo stadio di notte visto dal campo (testata della Home e del Club);
// - una scena per ogni tessera del Club: coppa, lavagna, tabellone, schermo, vinile,
//   libro del regolamento. Il soggetto sta a destra e in alto: in basso a sinistra
//   l'app scrive il titolo.
//
// Uso: node tools/scene/genera.js <cartella di uscita>   (serve Playwright con Chromium)
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..', '..');
const b64 = f => fs.readFileSync(path.join(root, f)).toString('base64');
const font = peso => `@font-face{font-family:Oswald;font-weight:${peso};src:url(data:font/ttf;base64,${b64(`assets/fonts/Oswald-${peso}.ttf`)})}`;
const stemma = `data:image/png;base64,${b64('assets/images/stemma_256.png')}`;

// Lo stadio: 1200×760 pixel. Le tessere: disegnate in 260×190 e rese molto più grandi
// (la conversione le riduce: bordi puliti anche sui piani inclinati).
const STADIO = { W: 1200, H: 760 };
const W = 260, H = 190, SCALA = 4.6;

// Lo stadio di notte, disegnato nella pagina sul canvas.
function scena({ W, H }) {
  const c = document.createElement('canvas');
  c.width = W; c.height = H;
  document.body.style.margin = 0;
  document.body.appendChild(c);
  const g = c.getContext('2d');
  // Numeri a caso sempre uguali.
  let s = 20250110;
  const rnd = () => { s |= 0; s = s + 0x6D2B79F5 | 0; let t = Math.imul(s ^ s >>> 15, 1 | s); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
  const horizon = H * .735;             // dove finisce la tribuna e comincia il campo
  const lerp = (a, b, t) => a + (b - a) * t;
  // Il tetto: un arco appena concavo, più vicino (più alto) ai lati.
  const roofY = x => { const k = (x / W - .5) * 2; return H * .43 - k * k * H * .115; };
  const roofH = x => { const k = Math.abs(x / W - .5) * 2; return H * (.036 + .03 * k * k); };
  const standTop = x => roofY(x) + roofH(x) + H * .012;
  const standBottom = x => { const k = (x / W - .5) * 2; return horizon + k * k * H * .035; };

  // Cielo.
  let q = g.createLinearGradient(0, 0, 0, H);
  q.addColorStop(0, '#070708'); q.addColorStop(.3, '#0d0b09'); q.addColorStop(.56, '#1f170c'); q.addColorStop(1, '#0b0b0c');
  g.fillStyle = q; g.fillRect(0, 0, W, H);
  // Chiarore dietro il tetto.
  g.globalCompositeOperation = 'lighter';
  for (const [x, y, r, a] of [[.5, .47, .50, .26], [.06, .24, .26, .20], [.94, .24, .26, .20]]) {
    const rg = g.createRadialGradient(W * x, H * y, 0, W * x, H * y, W * r);
    rg.addColorStop(0, `rgba(214,179,84,${a})`); rg.addColorStop(.45, `rgba(150,110,40,${a * .35})`); rg.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = rg; g.fillRect(0, 0, W, H);
  }
  g.globalCompositeOperation = 'source-over';

  // Le torri dietro la tribuna, con la rampa a spirale.
  const torre = (x, w, top) => {
    const tg = g.createLinearGradient(x - w / 2, 0, x + w / 2, 0);
    tg.addColorStop(0, '#060606'); tg.addColorStop(.3, '#241c11'); tg.addColorStop(.48, '#33291a'); tg.addColorStop(.72, '#17120c'); tg.addColorStop(1, '#050505');
    const e = w * .09;
    g.fillStyle = tg; g.beginPath(); g.moveTo(x - w / 2, top); g.quadraticCurveTo(x, top + e * 2, x + w / 2, top); g.lineTo(x + w / 2, horizon); g.lineTo(x - w / 2, horizon); g.closePath(); g.fill();
    // La rampa a spirale: fascia scura con il parapetto illuminato.
    for (let y = top + 14; y < horizon; y += 17) {
      g.lineWidth = 6; g.strokeStyle = 'rgba(0,0,0,.45)'; g.beginPath(); g.moveTo(x - w / 2, y + 6); g.quadraticCurveTo(x, y + 15, x + w / 2, y + 1); g.stroke();
      const rg = g.createLinearGradient(x - w / 2, 0, x + w / 2, 0); rg.addColorStop(0, 'rgba(232,201,106,.03)'); rg.addColorStop(.45, 'rgba(232,201,106,.34)'); rg.addColorStop(1, 'rgba(232,201,106,.02)');
      g.lineWidth = 1.6; g.strokeStyle = rg; g.beginPath(); g.moveTo(x - w / 2, y + 2); g.quadraticCurveTo(x, y + 11, x + w / 2, y - 3); g.stroke();
    }
    g.fillStyle = '#1a1510'; g.beginPath(); g.ellipse(x, top, w / 2, e, 0, 0, 7); g.fill();
    g.strokeStyle = 'rgba(232,201,106,.4)'; g.lineWidth = 1.4; g.stroke();
  };
  torre(W * .055, 92, H * .20); torre(W * .945, 92, H * .20);
  torre(W * .285, 62, H * .325); torre(W * .715, 62, H * .325);

  // La tribuna: due anelli, scura in alto (sotto il tetto) e illuminata in basso.
  g.beginPath(); g.moveTo(0, standTop(0));
  for (let x = 0; x <= W; x += 8) g.lineTo(x, standTop(x));
  for (let x = W; x >= 0; x -= 8) g.lineTo(x, standBottom(x));
  g.closePath();
  q = g.createLinearGradient(0, H * .4, 0, horizon);
  q.addColorStop(0, '#0c0a09'); q.addColorStop(.45, '#1a120d'); q.addColorStop(1, '#2b1a12');
  g.fillStyle = q; g.fill();
  g.save(); g.clip();
  // Il pubblico: migliaia di puntini nelle file, rossi, neri e qualche oro.
  const file = 46;
  for (let r = 0; r < file; r++) {
    const t = r / file, size = lerp(1.1, 2.5, t);
    for (let x = rnd() * 6; x < W; x += lerp(4.2, 6.2, t) * (.7 + rnd() * .6)) {
      const y = lerp(standTop(x), standBottom(x), t) + (rnd() - .5) * 3;
      if (t > .47 && t < .53) continue;                       // il corridoio tra i due anelli
      const luce = (.16 + .62 * Math.pow(t, 1.1)) * (.55 + rnd() * .6);
      const k = rnd();
      const col = k < .52 ? [196, 34, 40] : k < .74 ? [40, 32, 30] : k < .9 ? [222, 196, 150] : [232, 201, 106];
      g.fillStyle = `rgba(${col[0]},${col[1]},${col[2]},${(luce * (k < .9 ? .8 : 1)).toFixed(3)})`;
      g.beginPath(); g.arc(x, y, size * (.7 + rnd() * .5), 0, 7); g.fill();
    }
  }
  // Bandiere e sciarpe: macchie morbide rossonere.
  g.filter = 'blur(5px)';
  for (let i = 0; i < 26; i++) {
    const x = rnd() * W, t = .58 + rnd() * .36, y = lerp(standTop(x), standBottom(x), t);
    g.fillStyle = rnd() < .6 ? 'rgba(198,28,35,.34)' : 'rgba(8,8,9,.5)';
    g.save(); g.translate(x, y); g.rotate((rnd() - .5) * .5); g.fillRect(-26 - rnd() * 26, -8, 52 + rnd() * 40, 14 + rnd() * 12); g.restore();
  }
  g.filter = 'none';
  // Il corridoio tra i due anelli.
  g.strokeStyle = 'rgba(232,201,106,.35)'; g.lineWidth = 2; g.beginPath();
  for (let x = 0; x <= W; x += 8) { const y = lerp(standTop(x), standBottom(x), .5); x ? g.lineTo(x, y) : g.moveTo(x, y); }
  g.stroke();
  g.restore();

  // Il tetto: soletta scura e travi rosse a traliccio.
  g.beginPath();
  for (let x = 0; x <= W; x += 8) x ? g.lineTo(x, roofY(x)) : g.moveTo(x, roofY(x));
  for (let x = W; x >= 0; x -= 8) g.lineTo(x, roofY(x) + roofH(x));
  g.closePath(); g.fillStyle = '#120d0b'; g.fill();
  const passo = 30;
  for (const [col, w, d] of [['rgba(24,6,7,.95)', 6.4, 2.2], ['#8f1319', 3.6, 0], ['rgba(226,70,62,.55)', 1.5, .9]]) {
    g.strokeStyle = col; g.lineWidth = w; g.lineCap = 'round'; g.beginPath();
    for (let x = -passo; x < W + passo; x += passo) {
      g.moveTo(x, roofY(x) + d); g.lineTo(x + passo / 2, roofY(x + passo / 2) + roofH(x + passo / 2) + d);
      g.lineTo(x + passo, roofY(x + passo) + d);
    }
    g.stroke();
    for (const e of [0, 1]) { g.beginPath(); for (let x = 0; x <= W; x += 8) { const y = roofY(x) + (e ? roofH(x) : 0) + d; x ? g.lineTo(x, y) : g.moveTo(x, y); } g.stroke(); }
  }

  // Il campo: strisce d'erba in prospettiva, con la luce dei fari.
  g.save(); g.beginPath(); g.moveTo(0, standBottom(0));
  for (let x = 0; x <= W; x += 8) g.lineTo(x, standBottom(x));
  g.lineTo(W, H); g.lineTo(0, H); g.closePath(); g.clip();
  q = g.createLinearGradient(0, horizon, 0, H);
  q.addColorStop(0, '#255330'); q.addColorStop(.3, '#153a21'); q.addColorStop(.75, '#0b1f13'); q.addColorStop(1, '#08130c');
  g.fillStyle = q; g.fillRect(0, horizon - 4, W, H);
  const vx = W * .5, vy = horizon - H * .16;
  for (let i = -16; i < 16; i++) {
    if (i % 2) continue;
    const a = 150;
    g.beginPath();
    const at = (n, y) => vx + (n * a) * (y - vy) / (H - vy);
    g.moveTo(at(i, horizon), horizon); g.lineTo(at(i + 1, horizon), horizon); g.lineTo(at(i + 1, H), H); g.lineTo(at(i, H), H); g.closePath();
    g.fillStyle = 'rgba(230,240,190,.045)'; g.fill();
  }
  // Linea laterale e linea di metà campo.
  g.strokeStyle = 'rgba(245,241,230,.42)'; g.lineWidth = 2.4;
  g.beginPath(); for (let x = 0; x <= W; x += 8) { const y = standBottom(x) + H * .028; x ? g.lineTo(x, y) : g.moveTo(x, y); } g.stroke();
  g.lineWidth = 4; g.strokeStyle = 'rgba(245,241,230,.24)'; g.beginPath(); g.moveTo(vx, horizon + H * .028); g.lineTo(vx, H); g.stroke();
  g.beginPath(); g.ellipse(vx, H * 1.02, W * .235, H * .13, 0, 0, 7); g.stroke();
  g.restore();
  // I tabelloni luminosi a bordo campo.
  for (const [w, col] of [[16, 'rgba(20,16,10,1)'], [10, 'rgba(203,166,70,.92)']]) {
    g.strokeStyle = col; g.lineWidth = w; g.lineCap = 'butt'; g.beginPath();
    for (let x = 0; x <= W; x += 8) { const y = standBottom(x) + 2; x ? g.lineTo(x, y) : g.moveTo(x, y); } g.stroke();
  }
  g.fillStyle = '#15110a'; g.font = '600 9.5px Oswald'; g.textAlign = 'center'; g.textBaseline = 'middle';
  for (let x = 60; x < W; x += 150) g.fillText(x % 300 === 60 ? 'MILANO SIAMO NOI' : 'MILANAC PRO CLUB', x, standBottom(x) + 2.5);

  // I fari: file di lampade sotto il tetto, con l'alone e i fasci verso il campo.
  g.globalCompositeOperation = 'lighter';
  const fari = [];
  for (let x = W * .03; x < W; x += W * .0588) fari.push(x);
  const ray = (x, y, dx, len, w0, w1, a) => {
    const lg = g.createLinearGradient(x, y, x + dx, y + len);
    lg.addColorStop(0, `rgba(255,236,190,${a})`); lg.addColorStop(.5, `rgba(232,201,106,${a * .35})`); lg.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = lg; g.beginPath(); g.moveTo(x - w0, y); g.lineTo(x + w0, y); g.lineTo(x + dx + w1, y + len); g.lineTo(x + dx - w1, y + len); g.closePath(); g.fill();
  };
  g.filter = 'blur(7px)';
  for (const x of fari) { const y = roofY(x) + roofH(x) + 4, k = (x / W - .5) * 2; ray(x, y, -k * W * .16, H * .42, 5, 46, .085); }
  // Fasci verso il cielo, dalle torri.
  for (const [x, y, dx] of [[.055, .2, .16], [.055, .2, .30], [.945, .2, -.16], [.945, .2, -.30], [.285, .325, .07], [.715, .325, -.07]]) ray(W * x, H * y, W * dx, -H * .42, 6, 60, .15);
  g.filter = 'none';
  const lampada = (x, y, r, a) => {
    const rg = g.createRadialGradient(x, y, 0, x, y, r);
    rg.addColorStop(0, `rgba(255,250,235,${a})`); rg.addColorStop(.12, `rgba(255,232,170,${a * .7})`); rg.addColorStop(.4, `rgba(214,170,80,${a * .18})`); rg.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = rg; g.fillRect(x - r, y - r, 2 * r, 2 * r);
  };
  for (const x of fari) { const y = roofY(x) + roofH(x) + 3; lampada(x, y, 52, .55); lampada(x, y, 9, 1); }
  // I gruppi di fari sulle torri.
  for (const [x, y, n] of [[.055, .2, 4], [.945, .2, 4], [.285, .325, 3], [.715, .325, 3]]) {
    lampada(W * x, H * y, 210, .42);
    for (let i = 0; i < n; i++) for (let j = 0; j < 2; j++) lampada(W * x + (i - (n - 1) / 2) * 17, H * y - 4 + j * 13, 15, .95);
  }
  // I flash del pubblico.
  for (let i = 0; i < 46; i++) { const x = rnd() * W, t = .12 + rnd() * .8, y = lerp(standTop(x), standBottom(x), t); lampada(x, y, 7 + rnd() * 9, .5 + rnd() * .5); }
  // Nebbia: nuvole larghe e leggere.
  g.filter = 'blur(38px)';
  for (let i = 0; i < 26; i++) { g.fillStyle = `rgba(214,179,110,${.025 + rnd() * .035})`; g.beginPath(); g.ellipse(rnd() * W, H * (.18 + rnd() * .55), 90 + rnd() * 210, 24 + rnd() * 46, 0, 0, 7); g.fill(); }
  g.filter = 'none';
  g.globalCompositeOperation = 'source-over';
  // Ai bordi un po' di buio.
  const vg = g.createRadialGradient(W / 2, H * .55, W * .3, W / 2, H * .55, W * .72);
  vg.addColorStop(0, 'rgba(0,0,0,0)'); vg.addColorStop(1, 'rgba(0,0,0,.55)'); g.fillStyle = vg; g.fillRect(0, 0, W, H);
}

// ------------------------------------------------------------------ tessere del Club
const oro = (id, x1 = 0, y1 = 0, x2 = 1, y2 = 0) => `<linearGradient id="${id}" x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}"><stop offset="0" stop-color="#5f4712"/><stop offset=".16" stop-color="#c9a23d"/><stop offset=".3" stop-color="#fff0b8"/><stop offset=".42" stop-color="#e3bd59"/><stop offset=".62" stop-color="#8f6e1c"/><stop offset=".8" stop-color="#d9b657"/><stop offset="1" stop-color="#4f3a0d"/></linearGradient>`;

// Coppa: corpo tornito, manici, base con la targhetta, raggi e scintille.
const albo = `<svg viewBox="0 0 260 190" width="${W}" height="${H}">
<defs>${oro('m')}${oro('h', 0, 0, 1, 1)}
<radialGradient id="ag" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#f1d382" stop-opacity=".5"/><stop offset=".5" stop-color="#d6b354" stop-opacity=".14"/><stop offset="1" stop-color="#d6b354" stop-opacity="0"/></radialGradient>
<linearGradient id="ray" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f1d382" stop-opacity="0"/><stop offset="1" stop-color="#f1d382" stop-opacity=".22"/></linearGradient>
<linearGradient id="ba" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#050505"/><stop offset=".35" stop-color="#3a3530"/><stop offset=".6" stop-color="#15130f"/><stop offset="1" stop-color="#050505"/></linearGradient>
<filter id="b2"><feGaussianBlur stdDeviation="2.4"/></filter></defs>
<g transform="translate(186 78)">
 <g filter="url(#b2)">${Array.from({ length: 16 }, (_, i) => `<path d="M0 0 L-7 -150 L7 -150 Z" fill="url(#ray)" transform="rotate(${i * 22.5 + 6})" opacity="${i % 2 ? .5 : 1}"/>`).join('')}</g>
 <circle r="104" fill="url(#ag)"/>
 <path d="M-33 -36 C-66 -40 -66 8 -22 16" fill="none" stroke="url(#h)" stroke-width="7.5" stroke-linecap="round"/>
 <path d="M33 -36 C66 -40 66 8 22 16" fill="none" stroke="url(#h)" stroke-width="7.5" stroke-linecap="round"/>
 <path d="M-37 -50 L37 -50 C38 -6 26 24 9 33 L9 46 L-9 46 L-9 33 C-26 24 -38 -6 -37 -50 Z" fill="url(#m)"/>
 <ellipse cy="-50" rx="37" ry="8.5" fill="#6b5015"/><ellipse cy="-50" rx="37" ry="8.5" fill="none" stroke="#ffe9a8" stroke-width="1.6"/>
 <ellipse cy="-48.6" rx="31" ry="6" fill="#2b2008"/>
 <path d="M-24 -38 C-23 -8 -17 12 -9 23" fill="none" stroke="#fff" stroke-opacity=".65" stroke-width="3.4" stroke-linecap="round"/>
 <path d="M-13 46 L13 46 L18 56 L-18 56 Z" fill="url(#m)"/>
 <rect x="-27" y="56" width="54" height="25" rx="3" fill="url(#ba)" stroke="#8f6e1c" stroke-width=".8"/>
 <rect x="-17" y="62" width="34" height="13" rx="1.6" fill="url(#m)"/>
 <path d="M0 -26 l4.2 8.6 9.4 1.3 -6.8 6.6 1.6 9.4 -8.4 -4.4 -8.4 4.4 1.6 -9.4 -6.8 -6.6 9.4 -1.3 Z" fill="#6b5015" opacity=".75"/>
 <path d="M0 -27.2 l4.2 8.6 9.4 1.3 -6.8 6.6 1.6 9.4 -8.4 -4.4 -8.4 4.4 1.6 -9.4 -6.8 -6.6 9.4 -1.3 Z" fill="#fff3c4"/>
 ${[[-58, -58, 5], [62, -66, 7], [70, 20, 4], [-74, 6, 4]].map(([x, y, r]) => `<path transform="translate(${x} ${y})" d="M0 ${-r} Q0 0 ${r} 0 Q0 0 0 ${r} Q0 0 ${-r} 0 Q0 0 0 ${-r} Z" fill="#fff6d8"/>`).join('')}
</g></svg>`;

// Lavagna: il campo in prospettiva con i gettoni d'oro e le frecce.
const tattiche = `<div style="position:absolute;inset:0;perspective:420px;perspective-origin:62% 20%">
<div style="position:absolute;left:56px;top:-8px;width:230px;height:236px;transform:rotateX(52deg) rotateZ(-18deg);transform-style:preserve-3d;border-radius:8px;background:repeating-linear-gradient(0deg,#17402500 0 24px,#ffffff0b 24px 48px),radial-gradient(circle at 60% 40%,#2c6b3f,#123322 62%,#0a1e14);box-shadow:0 0 0 2px #e8c96a88,0 0 60px #d6b35455,0 30px 50px #000">
<svg viewBox="0 0 230 236" width="230" height="236" style="position:absolute;inset:0"><g fill="none" stroke="#f0dca0" stroke-opacity=".75" stroke-width="1.8"><rect x="8" y="8" width="214" height="220"/><path d="M8 118H222"/><circle cx="115" cy="118" r="30"/><rect x="65" y="8" width="100" height="42"/><rect x="65" y="186" width="100" height="42"/><rect x="92" y="8" width="46" height="16"/></g>
<g fill="none" stroke="#fff3c4" stroke-width="4" stroke-linecap="round"><path d="M66 150 C56 116 72 92 96 76" stroke-dasharray="9 8"/><path d="M168 138 C186 104 174 74 150 58"/><path d="M96 76 l-12 1 M96 76 l-4 11"/><path d="M150 58 l1 12.5 M150 58 l12.5 2"/></g></svg></div></div>
<svg viewBox="0 0 260 190" width="260" height="190" style="position:absolute;inset:0"><defs><radialGradient id="tk" cx=".36" cy=".26" r=".9"><stop offset="0" stop-color="#fff2bd"/><stop offset=".4" stop-color="#dcb655"/><stop offset="1" stop-color="#6d5113"/></radialGradient><radialGradient id="tn" cx=".36" cy=".26" r=".9"><stop offset="0" stop-color="#ff7b72"/><stop offset=".45" stop-color="#c61c23"/><stop offset="1" stop-color="#4d070b"/></radialGradient></defs>
${[[134, 128, 11, 'tk', 9], [208, 116, 11, 'tk', 7], [176, 92, 9.5, 'tk', 10], [150, 72, 8.5, 'tn', ''], [214, 74, 8.5, 'tn', '']].map(([x, y, r, f, n]) => `<ellipse cx="${x + 3}" cy="${y + r * .95}" rx="${r}" ry="${r * .42}" fill="#000" opacity=".55"/><circle cx="${x}" cy="${y}" r="${r}" fill="url(#${f})" stroke="#fff6d8" stroke-opacity=".75" stroke-width="1"/><text x="${x}" y="${y + r * .38}" text-anchor="middle" font-family="Oswald" font-weight="700" font-size="${r * 1.05}" fill="#1c1404">${n}</text>`).join('')}</svg>`;

// Tornei: il tabellone a eliminazione che porta allo scudetto.
const nodo = (x, y, w, on) => `<rect x="${x}" y="${y}" width="${w}" height="15" rx="4" fill="${on ? 'url(#on)' : '#1b1a1c'}" stroke="${on ? '#ffe9a8' : '#4b4538'}" stroke-width=".9"/><rect x="${x + 5}" y="${y + 6}" width="${w * .5}" height="3" rx="1.5" fill="${on ? '#33260a' : '#6d675c'}"/><rect x="${x + w - 9}" y="${y + 5}" width="4.5" height="5" rx="1" fill="${on ? '#33260a' : '#8b8577'}"/>`;
const tornei = `<svg viewBox="0 0 260 190" width="260" height="190"><defs>${oro('on', 0, 0, 0, 1)}${oro('sc')}
<radialGradient id="tg" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#e8c96a" stop-opacity=".42"/><stop offset="1" stop-color="#e8c96a" stop-opacity="0"/></radialGradient><filter id="gl"><feGaussianBlur stdDeviation="2.6"/></filter></defs>
<circle cx="224" cy="78" r="78" fill="url(#tg)"/>
<g fill="none" stroke="#5b5342" stroke-width="1.6"><path d="M126 34H140V52H150M126 62H140"/><path d="M126 100H140V118H150M126 128H140V118"/><path d="M190 52H200V84"/><path d="M190 118H200V84H206"/></g>
<g fill="none" stroke="#f1d382" stroke-width="3.2" filter="url(#gl)" opacity=".9"><path d="M126 34H140V48H150M190 48H200V80H206"/></g>
<g fill="none" stroke="#ffe9a8" stroke-width="1.9"><path d="M126 34H140V48H150M190 48H200V80H206"/></g>
${nodo(86, 26, 40, 1)}${nodo(86, 55, 40, 0)}${nodo(86, 92, 40, 0)}${nodo(86, 121, 40, 0)}${nodo(150, 41, 40, 1)}${nodo(150, 110, 40, 0)}
<g transform="translate(226 80)"><path d="M-20 -24 L0 -30 L20 -24 L20 4 C20 18 8 26 0 31 C-8 26 -20 18 -20 4 Z" fill="url(#sc)" stroke="#fff0b8" stroke-width="1.4"/><path d="M-13.5 -18 L0 -22 L13.5 -18 L13.5 3 C13.5 12 6 18 0 22 C-6 18 -13.5 12 -13.5 3 Z" fill="#17120a"/><text y="9" text-anchor="middle" font-family="Oswald" font-weight="700" font-size="24" fill="#f6d77f">1</text></g></svg>`;

// Mondo Proclub: lo schermo con il pulsante e le orbite del globo.
const mondo = `<svg viewBox="0 0 260 190" width="260" height="190" style="position:absolute;inset:0"><defs><radialGradient id="gg" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#e8c96a" stop-opacity=".34"/><stop offset="1" stop-color="#e8c96a" stop-opacity="0"/></radialGradient></defs><circle cx="184" cy="80" r="108" fill="url(#gg)"/>
<g fill="none" stroke="#e8c96a" stroke-opacity=".42" stroke-width="1.3" transform="translate(184 80) rotate(-18)"><circle r="76"/><ellipse rx="76" ry="24"/><ellipse rx="76" ry="52"/><ellipse rx="26" ry="76"/><ellipse rx="54" ry="76"/></g></svg>
<div style="position:absolute;inset:0;perspective:520px;perspective-origin:60% 40%"><div style="position:absolute;left:112px;top:36px;width:138px;height:84px;border-radius:9px;transform:rotateY(-24deg) rotateX(7deg);background:linear-gradient(150deg,#3b1013,#1a0b0c 45%,#0d2417);box-shadow:0 0 0 2.4px #d9b657,0 0 0 5px #15120c,0 0 0 6px #6b5015,-16px 26px 34px #000c;overflow:hidden">
<svg viewBox="0 0 138 84" width="138" height="84"><g stroke="#f0dca0" stroke-opacity=".34" fill="none" stroke-width="1.2"><path d="M0 60H138M69 60V84"/><ellipse cx="69" cy="84" rx="30" ry="13"/></g><path d="M0 0H138V34C90 24 48 24 0 34Z" fill="#fff" opacity=".07"/><circle cx="69" cy="40" r="21" fill="#d6b354"/><circle cx="69" cy="40" r="21" fill="none" stroke="#fff0b8" stroke-width="1.4"/><path d="M62.6 29.6 L81 40 L62.6 50.4 Z" fill="#17120a"/><rect x="8" y="72" width="122" height="3.2" rx="1.6" fill="#fff" opacity=".22"/><rect x="8" y="72" width="52" height="3.2" rx="1.6" fill="#e8c96a"/></svg></div></div>`;

// Colonna sonora: il vinile con l'etichetta d'oro e l'equalizzatore.
const musica = `<svg viewBox="0 0 260 190" width="260" height="190"><defs>${oro('eq', 0, 1, 0, 0)}<radialGradient id="vg" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#e8c96a" stop-opacity=".36"/><stop offset="1" stop-color="#e8c96a" stop-opacity="0"/></radialGradient>
<linearGradient id="sh" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".0"/><stop offset=".46" stop-color="#fff" stop-opacity=".22"/><stop offset=".54" stop-color="#fff" stop-opacity=".22"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient><linearGradient id="fade" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffe9a8"/><stop offset="1" stop-color="#8f6e1c" stop-opacity=".12"/></linearGradient></defs>
<circle cx="190" cy="80" r="112" fill="url(#vg)"/>
<g>${[16, 30, 46, 28, 58, 74, 50, 86, 62, 40, 70, 92, 60, 36, 52, 26, 40, 18].map((h, i) => `<rect x="${72 + i * 10.6}" y="${138 - h}" width="6.4" height="${h}" rx="2" fill="url(#fade)" opacity=".5"/>`).join('')}</g>
<g transform="translate(192 78) rotate(-14) scale(1 .94)"><circle r="63" fill="#000" opacity=".5" transform="translate(-5 9)"/><circle r="62" fill="#0c0c0d" stroke="#5b4a1e" stroke-width="1.2"/>${[56, 51, 46, 41, 36, 31].map(r => `<circle r="${r}" fill="none" stroke="#fff" stroke-opacity=".10" stroke-width="1"/>`).join('')}
<g fill="url(#sh)"><path d="M0 0 L-62 -14 A63 63 0 0 1 -36 -51 Z"/><path d="M0 0 L62 14 A63 63 0 0 1 36 51 Z"/></g><circle r="25" fill="#d6b354"/><circle r="25" fill="none" stroke="#fff0b8" stroke-width="1.2"/><image href="${stemma}" x="-19" y="-19" width="38" height="38"/><circle r="2.6" fill="#0b0b0c"/></g>
<g stroke-linecap="round"><path d="M250 12 L238 66 L222 92" fill="none" stroke="#8d8676" stroke-width="4"/><path d="M250 12 L238 66 L222 92" fill="none" stroke="#f5f1e6" stroke-width="1.4"/><rect x="211" y="88" width="16" height="9" rx="2.4" transform="rotate(28 219 92)" fill="#d6b354"/></g></svg>`;

// Regolamento: il libro del club, copertina nera e tagli dorati.
const regolamento = `<svg viewBox="0 0 260 190" width="260" height="190" style="position:absolute;inset:0"><defs><radialGradient id="rg" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#e8c96a" stop-opacity=".34"/><stop offset="1" stop-color="#e8c96a" stop-opacity="0"/></radialGradient></defs><circle cx="188" cy="82" r="112" fill="url(#rg)"/></svg>
<div style="position:absolute;inset:0;perspective:560px;perspective-origin:70% 30%"><div style="position:absolute;left:140px;top:14px;width:94px;height:128px;transform:rotateX(16deg) rotateY(-30deg) rotateZ(5deg);transform-style:preserve-3d">
<div style="position:absolute;inset:0;transform:translateZ(-22px);background:#070707;border-radius:3px 7px 7px 3px;box-shadow:-26px 34px 36px #000d"></div>
<div style="position:absolute;top:3px;bottom:3px;right:-11px;width:22px;transform:rotateY(90deg) translateZ(0px);background:repeating-linear-gradient(90deg,#fff0b8 0 1px,#b8952f 1px 2.4px)"></div>
<div style="position:absolute;left:0;right:3px;bottom:-11px;height:22px;transform:rotateX(-90deg);background:repeating-linear-gradient(0deg,#e8cf8a 0 1px,#8f6e1c 1px 2.4px)"></div>
<div style="position:absolute;top:0;bottom:0;left:-11px;width:22px;transform:rotateY(-90deg);background:linear-gradient(90deg,#1c0a0b,#5a0f14,#1c0a0b)"></div>
<div style="position:absolute;inset:0;border-radius:3px 7px 7px 3px;background:linear-gradient(135deg,#2c2723,#121112 40%,#0a0a0b);box-shadow:inset 0 0 0 1px #6b5015">
<div style="position:absolute;inset:7px;border:1.4px solid #d9b657;border-radius:4px"></div><div style="position:absolute;inset:11px;border:.6px solid #d9b65788;border-radius:3px"></div>
<img src="${stemma}" style="position:absolute;left:21px;top:20px;width:52px"><div style="position:absolute;left:0;right:0;top:80px;text-align:center;font:700 9.6px Oswald;letter-spacing:1.4px;color:#e8c96a">REGOLAMENTO</div><div style="position:absolute;left:30px;right:30px;top:98px;height:1px;background:#d9b657"></div><div style="position:absolute;left:0;right:0;top:102px;text-align:center;font:700 7px Oswald;letter-spacing:1.6px;color:#c9c3b8">E STORIA</div>
<div style="position:absolute;inset:0;background:linear-gradient(118deg,#fff0 30%,#ffffff26 44%,#fff0 56%);border-radius:inherit"></div></div></div></div>`;

const tessere = { albo_doro: albo, tattiche, tornei, mondo, musica, regolamento };

(async () => {
  const out = process.argv[2] || '.';
  const browser = await chromium.launch();

  const campo = await browser.newPage({ viewport: { width: STADIO.W, height: STADIO.H }, deviceScaleFactor: 1 });
  await campo.setContent(`<html><head><style>${font(600)}</style></head><body style="background:#000;font:600 10px Oswald">.</body></html>`);
  await campo.evaluate(async () => {
    await document.fonts.load('600 10px Oswald');
    await document.fonts.ready;
    document.body.innerHTML = '';
  });
  await campo.evaluate(scena, STADIO);
  await campo.screenshot({ path: path.join(out, 'stadio.png') });

  const pagina = await browser.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: SCALA });
  for (const [nome, corpo] of Object.entries(tessere)) {
    await pagina.setContent(`<html><head><style>${font(700)}*{margin:0;padding:0;box-sizing:border-box}body{width:${W}px;height:${H}px;overflow:hidden;position:relative;background:radial-gradient(circle at 74% 42%,#2a2214,#16130e 46%,#0e0d0c)}svg{display:block}</style></head><body><span style="font:700 1px Oswald;position:absolute">.</span>${corpo}</body></html>`);
    await pagina.evaluate(() => document.fonts.ready);
    await pagina.waitForTimeout(120);
    await pagina.screenshot({ path: path.join(out, `${nome}.png`) });
  }
  await browser.close();
})();

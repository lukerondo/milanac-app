/// Versione dei Termini d'uso: la data scritta in cima a `assets/legal/termini.md`. Quando
/// cambia il testo si cambiano tutte e due (lo controlla `test/termini_test.dart`). Il server
/// la tiene insieme al giorno in cui chi si iscrive li ha accettati.
const termsVersion = '2026-12-24';

/// Età minima per iscriversi, la stessa di `complete_registration` (migrazione 0052).
const minimumAge = 14;

const tooYoungText = 'Per iscriverti devi avere almeno $minimumAge anni.';

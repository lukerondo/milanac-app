/* "Come si usa": i percorsi della PS5 sono quelli delle pagine di assistenza PlayStation in italiano. */
window.MILANAC_VERSIONE = 'di prova'; // giorno e ora li scrive confeziona.py nello zip
window.MILANAC_GUIDA = [
  {
    titolo: 'Prepara chiavetta e rosa, una volta sola',
    testo: ['Se leggi qui il gestionale è già al suo posto. Controlla solo il formato della chiavetta: tasto destro sulla chiavetta, Proprietà, e accanto a File system deve esserci scritto exFAT. Con FAT32 i filmati oltre i 4 GB non si copiano, con NTFS la PS5 non la legge.',
      'Se il formato è un altro copia tutto sul PC, poi tasto destro sulla chiavetta, Formatta, exFAT, Avvia, e rimetti i file: formattare cancella quello che c\'è dentro. Con 128 GB ci stanno circa 40 partite.',
      'Porta dentro i giocatori: sul PC entra nell\'app MILANAC con un account del Direttivo, apri Sala Direttivo, Rosa e squadre, tocca i tre puntini in alto a destra e scegli Scarica la rosa per il gestionale. Alla prossima apertura il gestionale prende il file da solo dai Download. Rifallo quando cambia la rosa.'],
  },
  {
    titolo: 'Imposta PS5 e gioco, una volta sola',
    testo: ['Sulla PS5: Impostazioni, Catture e trasmissioni, Catture, Formato clip video. Scegli MP4 a 1920 x 1080 e spegni l\'audio del microfono e della chat vocale, così le voci del gruppo non finiscono nei filmati.',
      'Nel gioco, tra le impostazioni della visuale: telecamera Co-op per i Club con altezza 20 e zoom 0, che fa vedere quasi tutto il campo, e nomi sopra la testa sempre accesi e grandi. Conta solo per chi registra.'],
  },
  {
    titolo: 'Registra la partita',
    testo: ['Nella lobby del Club, quando si vedono i nomi con i ruoli, premi il tasto Crea e scegli Avvia nuova registrazione. Una partita dura circa 20 minuti con lobby e fine gara; il limite è un\'ora.',
      'Alla fine apri le prestazioni e scorrile una per una, compagno per compagno. Poi ferma la registrazione.',
      'Te ne sei dimenticato? A fine partita premi Crea e scegli Salva gioco recente.'],
  },
  {
    titolo: 'Copia i filmati e apri il gestionale',
    testo: ['Sulla PS5: Galleria multimediale, scegli il filmato, Altro, Copia su unità USB. Non cambiargli nome: dentro ci sono il giorno e l\'ora.',
      'Metti la chiavetta nel PC e fai doppio clic su Apri MILANAC. Windows non lascia partire da solo un programma da una chiavetta, ma può aprirti la cartella: Impostazioni, Bluetooth e dispositivi, AutoPlay, Unità rimovibile, Apri cartella.',
      'Se invece registri direttamente sul PC, per esempio con OBS, scegli come cartella delle registrazioni Video, dentro MILANAC, e il formato MP4: il filmato è già al suo posto e non c\'è niente da copiare.'],
  },
  {
    titolo: 'Prepara l\'analisi',
    testo: ['Apri la partita a sinistra e scrivi che cos\'è, la squadra, l\'avversario e il risultato: si salvano da soli. Puoi farlo anche mentre il pacchetto si prepara.',
      'Poi scegli Prepara il pacchetto: si apre una finestra per indicare il filmato, premi Ctrl+V e Invio. Il gestionale ne ricava le immagini che servono: lavora il PC, niente va su internet.',
      'Manda a Claude il pacchetto e la tattica del capitano in PDF, nella conversazione dove lavori all\'app MILANAC: in una chat qualunque non conosce il metodo dei voti. Più la tattica dice chi deve fare che cosa, più il voto è giusto: in Tattiche, nell\'esempio, ce n\'è una da imitare.'],
  },
  {
    titolo: 'Leggi i voti',
    testo: ['Scarica il resoconto in PDF e riapri il gestionale: lo prende da solo dai Download e aggiorna i voti di tutti.',
      'Tocca la carta di un giocatore per vedere ogni partita, il perché del voto e il punto esatto del filmato.',
      'Per togliere un resoconto cancellalo dalla cartella Resoconti e anche dai Download: se resta lì, alla prossima apertura torna.'],
  },
];

#!/usr/bin/env bash
# Rimette in forma la chiave pubblica di Google incollata nel workflow "Chiave per Google Play" (il
# file encryption_public_key.pem di Play Console) e controlla che sia davvero una chiave pubblica.
# Il campo di GitHub ha una riga sola: i ritorni a capo spariscono o diventano spazi.
#
# Uso: tools/android/chiave_google.sh google.pem < testo_incollato
#
# Il testo non si stampa mai, nemmeno negli errori: i log sono pubblici e per sbaglio potrebbe
# essere una chiave privata.
set -euo pipefail

file=${1:?"Uso: tools/android/chiave_google.sh google.pem < testo_incollato"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

errore() {
  echo "::error::$1 Apri encryption_public_key.pem, il file scaricato da Play Console, con Blocco note o TextEdit, copia tutto e incollalo nel campo."
  exit 1
}

# Restano solo i segni del base64: via a capo, spazi, trattini e quello che può aggiungere un copia
# e incolla. Le intestazioni, se ci sono, diventano BEGINPUBLICKEY ed ENDPUBLICKEY.
testo=$(LC_ALL=C tr -cd 'A-Za-z0-9+/=')
case "$testo" in
  "") errore "Il campo è vuoto." ;;
  *PRIVATEKEY*) errore "Questa è una chiave privata: non va incollata qui né data a nessuno." ;;
  *BEGINCERTIFICATE*) errore "Questo è un certificato, non la chiave pubblica di Google." ;;
esac
testo=${testo#*BEGINPUBLICKEY}
testo=${testo%%ENDPUBLICKEY*}

non_valida="Questa non è la chiave pubblica di Google, o ne manca un pezzo."
printf '%s' "$testo" | base64 --decode > "$tmp/chiave.der" 2>/dev/null || errore "$non_valida"
# Una chiave privata incollata senza intestazioni.
if openssl pkey -inform DER -in "$tmp/chiave.der" -passin pass: -noout 2>/dev/null; then
  errore "Questa è una chiave privata: non va incollata qui né data a nessuno."
fi
openssl rsa -pubin -inform DER -in "$tmp/chiave.der" -out "$tmp/chiave.pem" 2>/dev/null \
  || errore "$non_valida"
# -pubcheck di solito si accorge anche di una lettera cambiata per sbaglio.
bit=$(openssl pkey -pubin -pubcheck -noout -text -in "$tmp/chiave.pem" 2>/dev/null \
  | sed -n 's/.*Public-Key: (\([0-9]*\) bit.*/\1/p') || errore "$non_valida"
# Il file cifrato è pubblico: una chiave più corta di 2048 bit non lo proteggerebbe.
[ "$bit" -ge 2048 ] || errore "$non_valida"

mv "$tmp/chiave.pem" "$file"
echo "Chiave pubblica riconosciuta: RSA a $bit bit."

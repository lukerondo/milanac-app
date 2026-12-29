#!/usr/bin/env bash
# I permessi dell'app per iPhone ("Continua con Apple", notifiche) stanno nella firma. Il workflow
# compila l'archivio senza firma e Xcode, quando lo esporta, copia i permessi da quella che trova:
# senza niente da copiare restano fuori, e il pulsante di Apple dà errore.
#
#   permessi.sh archivio APP    dà all'app dell'archivio una firma provvisoria, senza certificato,
#                               con i permessi di Runner.entitlements. Quella vera la mette poi
#                               xcodebuild -exportArchive.
#   permessi.sh controlla IPA   si ferma se nell'app esportata ne manca uno, nella firma o nel profilo.
set -euo pipefail
PERMESSI="$(cd "$(dirname "$0")/../.." && pwd)/ios/Runner/Runner.entitlements"

nomi() { python3 -c 'import plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read())
print("\n".join(sorted(d.get("Entitlements", d))))'; }

case "${1:-}" in
  archivio)
    # Prima i pezzi dentro, poi l'app: codesign non firma chi contiene codice senza firma.
    find "$2/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0 \
      | xargs -0 -n 1 codesign --force --sign - --timestamp=none
    codesign --force --sign - --timestamp=none --entitlements "$PERMESSI" "$2"
    ;;
  controlla)
    CARTELLA=$(mktemp -d)
    unzip -q "$2" -d "$CARTELLA"
    APP=$(ls -d "$CARTELLA"/Payload/*.app)
    codesign -d --entitlements - --xml "$APP" 2>/dev/null | nomi > "$CARTELLA/firma"
    security cms -D -i "$APP/embedded.mobileprovision" | nomi > "$CARTELLA/profilo"
    nomi < "$PERMESSI" > "$CARTELLA/voluti"
    echo "Permessi nella firma: $(tr '\n' ' ' < "$CARTELLA/firma")"
    for dove in firma profilo; do
      MANCANTI=$(comm -23 "$CARTELLA/voluti" "$CARTELLA/$dove" | tr '\n' ' ')
      if [ -n "$MANCANTI" ]; then
        echo "::error::Nell'app esportata mancano questi permessi ($dove): $MANCANTI"
        exit 1
      fi
    done
    ;;
  *) echo "Uso: permessi.sh archivio APP | controlla IPA" >&2; exit 2 ;;
esac

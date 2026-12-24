#!/usr/bin/env bash
# Corregge l'SDK di Flutter prima di compilare o provare l'app.
#
# Fino alla 3.50 Flutter, con un lettore di schermo acceso, può fermarsi con "Null check
# operator used on a null value" quando si apre una pagina sopra una lista a metà: da lì in
# poi TalkBack e VoiceOver leggono la pagina vecchia. La correzione è già nel ramo di sviluppo
# di Flutter ma in nessuna versione pubblicata: lettore_schermo.patch la porta qui.
# Con una versione che la contiene già, non fa niente.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sdk=${FLUTTER_ROOT:-$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")}
file=$sdk/packages/flutter/lib/src/rendering/object.dart
if grep -q 'may be left over from an earlier flush, so compute it first' "$file"; then
  echo "Flutter: correzione già presente."
  exit 0
fi
if command -v patch >/dev/null 2>&1; then
  patch -p1 -d "$sdk" < "$here/lettore_schermo.patch"
else
  git -C "$sdk" apply "$here/lettore_schermo.patch"
fi
# Mai compilare senza accorgersi che la correzione manca.
grep -q 'may be left over from an earlier flush, so compute it first' "$file"
echo "Flutter: correzione applicata."

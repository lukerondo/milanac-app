#!/usr/bin/env python3
"""TestFlight con la chiave API di App Store Connect (la stessa del workflow iPhone).

Tre comandi, chiamati dal workflow TestFlight:

  testflight.py prepara      trova l'app su App Store Connect (bundle com.milanacproclub.milanac,
                             va creata una volta a mano dal sito), accende sull'identificativo le
                             funzioni che l'app chiede (apple_api.py) e sceglie il numero della
                             build: data e ora, come gli APK. Scrive app e build in $GITHUB_OUTPUT.
  testflight.py distribuisci aspetta che Apple finisca di elaborare la build caricata, la mette
                             nel gruppo di tester esterni "Club" (lo crea se manca, con il link
                             pubblico attivo), scrive il "Cosa testare" della build (NOVITA, o un
                             testo standard dove manca) e le informazioni pubbliche rimaste vuote
                             (descrizione, email del club, indirizzo della privacy), poi la manda
                             alla revisione beta di Apple. Se manca l'account di prova, se nella
                             build manca il permesso di "Continua con Apple", o se Apple rifiuta,
                             dice che cosa manca e si ferma senza errore: la build è comunque
                             pronta per i tester interni.
  testflight.py stato        legge soltanto: a che punto sono le ultime build, i gruppi di tester
                             (quanti hanno installato quale build) e le informazioni sul test.

Stampa solo nomi di campi, numeri e stati: i log di GitHub Actions sono pubblici. Il link pubblico
di TestFlight non si stampa (chi lo trova potrebbe iscriversi): si copia da App Store Connect.

Variabili d'ambiente: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8; per "distribuisci", facoltative,
BUILD_NUMBER (senza, l'ultima build caricata) e NOVITA.
"""
from __future__ import annotations

import collections
import datetime
import json
import os
import re
import sys
import time
import urllib.parse
from pathlib import Path
from typing import Callable

BUNDLE_ID = "com.milanacproclub.milanac"
GROUP = "Club"

# Le informazioni sul test che sono già pubbliche: si scrivono solo dove il campo è vuoto.
# L'email è quella del club (env/prod.json, la stessa dell'app e del sito).
PRIVACY_URL = "https://milanacproclub.vercel.app/privacy"
DESCRIPTION = ("L'app del club MILANAC Pro Club: chi c'è stasera, partite e risultati, formazioni, "
               "carte dei giocatori e chat. Dopo l'iscrizione un membro del Direttivo accetta la "
               "richiesta, poi si vede tutto il resto.")
PUBLIC_LABELS = {"description": "descrizione dell'app beta", "feedbackEmail": "email per i commenti",
                 "privacyPolicyUrl": "URL dell'informativa sulla privacy"}
WHATS_NEW = ("Nuova versione dell'app MILANAC: provala e segnala problemi o idee con "
             "il pulsante Feedback di TestFlight.")

# Lo stato di una build per i tester esterni (externalBuildState), detto in chiaro.
EXTERNAL_STATES = {
    "PROCESSING": "Apple la sta ancora elaborando",
    "PROCESSING_EXCEPTION": "Apple non è riuscita a elaborarla",
    "MISSING_EXPORT_COMPLIANCE": "manca la conformità all'esportazione",
    "IN_EXPORT_COMPLIANCE_REVIEW": "Apple controlla la conformità all'esportazione",
    "READY_FOR_BETA_SUBMISSION": "mai mandata alla revisione beta",
    "WAITING_FOR_BETA_REVIEW": "in coda per la revisione beta",
    "IN_BETA_REVIEW": "in revisione beta",
    "BETA_REJECTED": "rifiutata dalla revisione beta (il motivo è su App Store Connect)",
    "BETA_APPROVED": "approvata, non ancora aperta ai tester",
    "READY_FOR_BETA_TESTING": "approvata, pronta per i tester",
    "IN_BETA_TESTING": "aperta: i tester esterni la installano",
    "EXPIRED": "scaduta",
}
# Da questi stati in poi una seconda richiesta di revisione non serve.
ALREADY_SENT = {"WAITING_FOR_BETA_REVIEW", "IN_BETA_REVIEW", "BETA_APPROVED",
                "READY_FOR_BETA_TESTING", "IN_BETA_TESTING"}

# Il permesso di "Continua con Apple" nella firma: senza, il pulsante compare e dà errore.
APPLE_SIGN_IN = "com.apple.developer.applesignin"

Call = Callable[..., dict]
Pages = Callable[[str], list]


def find_app(pages: Pages) -> dict:
    q = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID, "limit": 200})
    for app in pages(f"/apps?{q}"):
        if app["attributes"].get("bundleId") == BUNDLE_ID:
            return app
    raise SystemExit(
        f"::error::Su App Store Connect non c'è un'app con il bundle {BUNDLE_ID}: creala da "
        "appstoreconnect.apple.com → App → + → Nuova app (vedi docs/PUBBLICAZIONE.md, TestFlight).")


def next_build_number(pages: Pages, app_id: str, now: datetime.datetime | None = None) -> int:
    """La data e l'ora, come tools/numero_build.sh per tutte le altre versioni. Se è già stato
    usato, uno più della build più alta caricata (Apple rifiuta un numero già visto)."""
    q = urllib.parse.urlencode({"filter[app]": app_id, "sort": "-uploadedDate", "limit": 200,
                                "fields[builds]": "version"})
    highest = 0
    for b in pages(f"/builds?{q}"):
        version = str(b["attributes"].get("version") or "")
        if version.isdigit():
            highest = max(highest, int(version))
    today = int((now or datetime.datetime.now(datetime.timezone.utc)).strftime("%y%j%H%M"))
    return max(highest + 1, today)


def wait_for_build(pages: Pages, app_id: str, number: str, *, timeout: float = 45 * 60,
                   pause: float = 30, sleep: Callable[[float], None] = time.sleep) -> dict:
    """La build caricata, quando Apple ha finito di elaborarla (stato VALID)."""
    q = urllib.parse.urlencode({"filter[app]": app_id, "filter[version]": number, "limit": 10})
    waited = 0.0
    while True:
        builds = pages(f"/builds?{q}")
        if builds:
            state = builds[0]["attributes"].get("processingState")
            if state == "VALID":
                return builds[0]
            if state in ("FAILED", "INVALID"):
                raise SystemExit(f"::error::Apple ha scartato la build {number} ({state}): "
                                 "guarda l'email di App Store Connect per il motivo.")
            print(f"Build {number}: {state}.")
        else:
            print(f"Build {number}: non ancora visibile su App Store Connect.")
        if waited >= timeout:
            raise SystemExit(f"::error::La build {number} non è pronta dopo {int(timeout / 60)} "
                             "minuti: rilancia solo la distribuzione più tardi.")
        sleep(pause)
        waited += pause


def external_group(call: Call, pages: Pages, app_id: str) -> dict:
    q = urllib.parse.urlencode({"filter[app]": app_id, "limit": 200})
    for g in pages(f"/betaGroups?{q}"):
        if g["attributes"].get("name") == GROUP and not g["attributes"].get("isInternalGroup"):
            return g
    print(f"Gruppo di tester \"{GROUP}\" assente: lo creo, con il link pubblico.")
    return call("POST", "/betaGroups", {"data": {
        "type": "betaGroups",
        "attributes": {"name": GROUP, "publicLinkEnabled": True, "publicLinkLimitEnabled": False,
                       "feedbackEnabled": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
    }})["data"]


def _write(call: Call, method: str, path: str, data: dict, what: str) -> bool:
    """Scrive su App Store Connect. Se Apple rifiuta lo dice e si va avanti: la build è già
    caricata, e quello che manca si compila a mano."""
    try:
        call(method, path, {"data": data}, quiet=True)
    except ApiError as e:
        print(f"::warning::{what}: Apple non l'ha accettato ({e.code}). {e.detail[:200]}")
        return False
    print(f"{what}: scritto.")
    return True


def _get(call: Call, path: str) -> dict:
    """Gli attributi di una risorsa singola ({} se Apple non la dà)."""
    try:
        return (call("GET", path, quiet=True).get("data") or {}).get("attributes") or {}
    except ApiError:
        return {}


def _empty(value) -> bool:
    return not (value or "").strip()


def what_to_test(call: Call, pages: Pages, build_id: str, locale: str, text: str,
                 overwrite: bool = False) -> None:
    """Il testo "Cosa testare" della build: lo leggono i tester e chi fa la revisione beta.
    Apple non dice se è obbligatorio: si scrive sempre dove manca (o ovunque, con [overwrite])."""
    locs = pages(f"/builds/{build_id}/betaBuildLocalizations?limit=50")
    if not locs:
        _write(call, "POST", "/betaBuildLocalizations", {
            "type": "betaBuildLocalizations",
            "attributes": {"locale": locale, "whatsNew": text},
            "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
        }, f"\"Cosa testare\" ({locale})")
    for loc in locs:
        if overwrite or _empty(loc["attributes"].get("whatsNew")):
            _write(call, "PATCH", f"/betaBuildLocalizations/{loc['id']}", {
                "type": "betaBuildLocalizations", "id": loc["id"], "attributes": {"whatsNew": text},
            }, f"\"Cosa testare\" ({loc['attributes'].get('locale')})")


def public_info() -> dict[str, str]:
    prod = Path(__file__).resolve().parents[2] / "env" / "prod.json"
    email = json.loads(prod.read_text(encoding="utf-8")).get("CONTACT_EMAIL", "").strip()
    info = {"description": DESCRIPTION, "feedbackEmail": email, "privacyPolicyUrl": PRIVACY_URL}
    return {k: v for k, v in info.items() if v}


def fill_public_info(call: Call, pages: Pages, app_id: str, locale: str) -> None:
    """Descrizione, email del club e privacy nelle "Informazioni sul test", solo dove il campo è
    vuoto: quello che ha scritto una persona non si tocca. Contatto e account di prova sono dati
    personali e restano da compilare a mano."""
    info = public_info()
    locs = pages(f"/apps/{app_id}/betaAppLocalizations?limit=50")
    if not locs:
        _write(call, "POST", "/betaAppLocalizations", {
            "type": "betaAppLocalizations", "attributes": {"locale": locale, **info},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
        }, f"Informazioni sul test ({locale})")
    for loc in locs:
        empty = {k: v for k, v in info.items() if _empty(loc["attributes"].get(k))}
        if empty:
            _write(call, "PATCH", f"/betaAppLocalizations/{loc['id']}", {
                "type": "betaAppLocalizations", "id": loc["id"], "attributes": empty,
            }, f"Informazioni sul test ({loc['attributes'].get('locale')}), "
               + ", ".join(PUBLIC_LABELS[k] for k in empty))


def missing_test_info(call: Call, pages: Pages, app_id: str, build: dict) -> list[str]:
    """Le voci di App Store Connect che la revisione beta chiede e che sono vuote: solo i nomi
    dei campi, mai i valori (i log sono pubblici)."""
    missing = []
    info = "TestFlight → Informazioni sul test"
    locs = pages(f"/apps/{app_id}/betaAppLocalizations?limit=50")
    if not locs:
        missing.append(f"{info}: descrizione dell'app beta ed email per i commenti")
    for loc in locs:
        for key, label in PUBLIC_LABELS.items():
            if _empty(loc["attributes"].get(key)):
                missing.append(f"{info} ({loc['attributes'].get('locale', '?')}): {label}")
    a = _get(call, f"/apps/{app_id}/betaAppReviewDetail")
    review = f"{info} → Informazioni per la revisione beta"
    for key, label in (("contactFirstName", "nome del contatto"),
                       ("contactLastName", "cognome del contatto"),
                       ("contactPhone", "telefono del contatto"),
                       ("contactEmail", "email del contatto")):
        if _empty(a.get(key)):
            missing.append(f"{review}: {label}")
    # L'app chiede l'accesso: senza un account Apple vede solo la schermata di ingresso.
    for key, label in (("demoAccountName", "nome utente dell'account di prova"),
                       ("demoAccountPassword", "password dell'account di prova")):
        if _empty(a.get(key)):
            missing.append(f"{review}: {label}")
    if build["attributes"].get("usesNonExemptEncryption") is None:
        missing.append("Build: conformità all'esportazione (uso della crittografia) non indicata")
    return missing


def reviewer_locked_out(call: Call, app_id: str) -> bool:
    """Apple accetta la richiesta anche senza account di prova, ma poi chi controlla vede solo la
    schermata di accesso e rifiuta: si perde un giorno. Se i dati non si leggono si va avanti."""
    a = _get(call, f"/apps/{app_id}/betaAppReviewDetail")
    return bool(a) and _empty(a.get("demoAccountName"))


def without_apple_sign_in(call: Call, build_id: str) -> bool:
    """La build caricata non ha il permesso di "Continua con Apple", come lo ha letto Apple dalla
    firma (tools/ios/permessi.sh). Se Apple non dice i permessi si va avanti."""
    try:
        bundles = call("GET", f"/builds/{build_id}?include=buildBundles", quiet=True).get("included") or []
    except ApiError:
        return False
    signed = [json.dumps(e) for b in bundles if (e := b["attributes"].get("entitlements"))]
    return bool(signed) and not any(APPLE_SIGN_IN in e for e in signed)


def latest_builds(pages: Pages, app_id: str) -> list[dict]:
    q = urllib.parse.urlencode({"filter[app]": app_id, "sort": "-uploadedDate", "limit": 200})
    return pages(f"/builds?{q}")


def distribute(call: Call, pages: Pages, app_id: str, number: str, *, whats_new: str = "",
               **wait) -> str:
    """Build nel gruppo esterno e alla revisione beta. Restituisce com'è andata, in breve."""
    build = wait_for_build(pages, app_id, number, **wait)
    group = external_group(call, pages, app_id)
    call("POST", f"/betaGroups/{group['id']}/relationships/builds",
         {"data": [{"type": "builds", "id": build["id"]}]})
    print(f"Build {number} nel gruppo \"{GROUP}\".")
    locale = _get(call, f"/apps/{app_id}").get("primaryLocale") or "it"
    what_to_test(call, pages, build["id"], locale, whats_new.strip() or WHATS_NEW,
                 overwrite=bool(whats_new.strip()))
    fill_public_info(call, pages, app_id, locale)
    state = _get(call, f"/builds/{build['id']}/buildBetaDetail").get("externalBuildState")
    if state in ALREADY_SENT:
        print(f"Build {number}: {EXTERNAL_STATES[state]}. Non serve chiedere di nuovo.")
        return EXTERNAL_STATES[state]
    if without_apple_sign_in(call, build["id"]):
        print(f"::warning::Build {number} non mandata alla revisione beta: nella firma manca il "
              "permesso di \"Continua con Apple\" e il pulsante darebbe errore anche a chi controlla. "
              "Scegline una più recente o fanne una nuova.")
        return "nel gruppo, manca il permesso di Apple"
    missing = missing_test_info(call, pages, app_id, build)
    if reviewer_locked_out(call, app_id):
        print("::warning::Build non mandata alla revisione beta: Apple deve poter entrare nell'app "
              "e manca l'account di prova. Su App Store Connect mancano: " + "; ".join(missing)
              + ". Compilali e rilancia il workflow con \"solo revisione\": non serve ricompilare. "
              "I tester interni la vedono già.")
        return "nel gruppo, manca l'account di prova per Apple"
    try:
        call("POST", "/betaAppReviewSubmissions", {"data": {
            "type": "betaAppReviewSubmissions",
            "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}},
        }}, quiet=True)
    except ApiError as e:
        if missing:
            print(f"::warning::Revisione beta non richiesta (Apple ha risposto {e.code}). Su App "
                  "Store Connect mancano: " + "; ".join(missing) + ". Compilali e rilancia il "
                  "workflow con \"solo revisione\": non serve ricompilare. I tester interni la "
                  "vedono già.")
        else:
            print(f"::warning::Revisione beta non richiesta (Apple ha risposto {e.code}): le "
                  "informazioni sul test risultano compilate, guarda il dettaglio qui sotto. "
                  "I tester interni la vedono già.")
        print(e.detail[:500])
        return "nel gruppo, revisione non richiesta"
    if missing:
        print("::warning::Mandata lo stesso, ma su App Store Connect mancano: "
              + "; ".join(missing) + ".")
    print(f"Build {number} mandata alla revisione beta di Apple.")
    return "in revisione"


# Lo stato di un tester che l'app non ce l'ha ancora (BetaTesterState), detto in chiaro.
TESTER_STATES = {
    "NOT_INVITED": "mai invitati",
    "INVITED": "invito da accettare",
    "ACCEPTED": "invito accettato, app da installare",
    "INSTALLED": "installata, versione non detta da Apple",
    "REVOKED": "tolti",
}


def _build_number(version: str) -> int:
    """Il numero della build da "1.2.0 (263631149)", come lo scrive Apple, o da "263631149"."""
    numbers = re.findall(r"\d+", version)
    return int(numbers[-1]) if numbers else 0


def installed(testers: list[dict], total: int) -> str:
    """Quale build hanno i tester sull'iPhone: solo quanti, mai chi. Di chi ha più dispositivi
    conta il più aggiornato. Di alcuni dei [total] tester del gruppo Apple non dice niente."""
    builds, others = collections.Counter(), collections.Counter()
    for t in testers:
        a = t.get("attributes") or {}
        found = [str(d["appBuildVersion"]) for d in a.get("appDevices") or []
                 if d.get("appBuildVersion")]
        if found:
            builds[max(found, key=_build_number)] += 1
        else:
            others[TESTER_STATES.get(a.get("state"), "stato sconosciuto")] += 1
    if total > len(testers):
        others["senza dettagli da Apple"] += total - len(testers)
    return "; ".join([f"{v}: {builds[v]}" for v in sorted(builds, key=_build_number, reverse=True)]
                     + [f"{k}: {n}" for k, n in others.most_common()])


def report(call: Call, pages: Pages, app_id: str, how_many: int = 6) -> list[str]:
    """A che punto è TestFlight, una riga per cosa. Niente nomi, indirizzi o link: del gruppo si
    dice solo se il link pubblico è acceso e quanti tester ci sono."""
    lines = []
    builds = latest_builds(pages, app_id)
    numbers = {b["id"]: str(b["attributes"].get("version")) for b in builds}
    for b in builds[:how_many]:
        version = _get(call, f"/builds/{b['id']}/preReleaseVersion").get("version", "?")
        state = _get(call, f"/builds/{b['id']}/buildBetaDetail").get("externalBuildState", "?")
        if b["attributes"].get("expired"):
            state = "EXPIRED"
        apple = ", senza il permesso di Apple" if without_apple_sign_in(call, b["id"]) else ""
        lines.append(f"Versione {version}, build {numbers[b['id']]}: "
                     f"{EXTERNAL_STATES.get(state, state)}{apple}.")
    if not builds:
        lines.append("Nessuna build caricata.")
    q = urllib.parse.urlencode({"filter[app]": app_id, "limit": 200})
    for g in pages(f"/betaGroups?{q}"):
        a = g["attributes"]
        kind = "interno" if a.get("isInternalGroup") else "esterno"
        name = f"\"{GROUP}\"" if a.get("name") == GROUP else "con un altro nome"
        # Nomi ed email non si chiedono nemmeno. I dispositivi ci sono solo in questo elenco, non
        # in quello del gruppo.
        fields = urllib.parse.urlencode({"fields[betaTesters]": "state,appDevices", "limit": 200})
        testers = pages(f"/betaTesters?{fields}&filter%5BbetaGroups%5D={g['id']}")
        inside = [numbers.get(b["id"], "?")
                  for b in pages(f"/betaGroups/{g['id']}/relationships/builds?limit=200")]
        link = "" if a.get("isInternalGroup") else (
            ", link pubblico acceso" if a.get("publicLinkEnabled") else ", link pubblico spento")
        total = len(pages(f"/betaGroups/{g['id']}/relationships/betaTesters?limit=200"))
        lines.append(f"Gruppo {kind} {name}: {total} tester{link}, build "
                     f"{', '.join(inside) or 'nessuna'}.")
        if total:
            lines.append(f"  Sugli iPhone di questo gruppo: {installed(testers, total)}.")
    if builds:
        missing = missing_test_info(call, pages, app_id, builds[0])
        lines.append("Da compilare su App Store Connect: " + "; ".join(missing) + "."
                     if missing else "Informazioni sul test: ci sono tutte.")
    return lines


class ApiError(Exception):
    def __init__(self, code: int, detail: str):
        super().__init__(f"{code}")
        self.code, self.detail = code, detail


def _api() -> tuple[Call, Pages, object]:
    """Le chiamate vere, con la firma della chiave API (apple_api.py)."""
    import urllib.error
    import urllib.request

    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import apple_api

    def call(method: str, path: str, body: dict | None = None, quiet: bool = False) -> dict:
        if not quiet:
            return apple_api.call(method, path, body)
        req = urllib.request.Request(
            path if path.startswith("http") else apple_api.API + path,
            data=None if body is None else json.dumps(body).encode(), method=method,
            headers={"Authorization": f"Bearer {apple_api.token()}",
                     "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return json.loads(r.read() or b"{}")
        except urllib.error.HTTPError as e:
            raise ApiError(e.code, e.read().decode(errors="replace")) from None

    return call, apple_api.all_pages, apple_api


def _summary(lines: list[str]) -> None:
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a", encoding="utf-8") as f:
            f.write("".join(f"- {line}\n" for line in lines))


def main(argv: list[str]) -> int:
    if len(argv) != 2 or argv[1] not in ("prepara", "distribuisci", "stato"):
        raise SystemExit("Uso: testflight.py prepara|distribuisci|stato")
    for v in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8"):
        if not os.environ.get(v, "").strip():
            raise SystemExit(f"::error::Manca il secret {v}")
    number = os.environ.get("BUILD_NUMBER", "").strip()
    if number and not number.isdigit():
        raise SystemExit("::error::Il numero della build è fatto di sole cifre.")
    call, pages, apple_api = _api()
    app = find_app(pages)
    if argv[1] == "prepara":
        number = next_build_number(pages, app["id"])
        bundle = apple_api.bundle_id()
        apple_api.enable_capabilities(bundle)
        team = bundle["attributes"].get("seedId", "")
        print(f"App \"{app['attributes'].get('name')}\" trovata (team {team}): la nuova build "
              f"sarà la {number}.")
        out = os.environ.get("GITHUB_OUTPUT")
        if out:
            with open(out, "a") as f:
                f.write(f"build={number}\nteam={team}\n")
        return 0
    if argv[1] == "stato":
        lines = report(call, pages, app["id"])
        print("\n".join(lines))
        _summary(lines)
        return 0
    if not number:
        builds = latest_builds(pages, app["id"])
        if not builds:
            raise SystemExit("::error::Nessuna build caricata: rilancia con \"nuova build\".")
        number = str(builds[0]["attributes"]["version"])
        print(f"L'ultima build caricata è la {number}.")
    esito = distribute(call, pages, app["id"], number, whats_new=os.environ.get("NOVITA", ""))
    _summary([f"TestFlight, build {number}: {esito}"])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

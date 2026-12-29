"""Prove di testflight.py con un App Store Connect finto (nessuna chiamata vera)."""
from __future__ import annotations

import contextlib
import datetime
import io
import sys
import types
import unittest
from unittest import mock
from pathlib import Path
from urllib.parse import parse_qs, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.modules.setdefault("jwt", types.ModuleType("jwt"))  # serve solo a firmare le chiamate vere
import apple_api  # noqa: E402
import testflight as tf  # noqa: E402

VUOTE = {"locale": "it", "description": "", "feedbackEmail": None, "privacyPolicyUrl": None}


class FakeAsc:
    def __init__(self):
        self.apps = [{"id": "A1", "attributes": {"bundleId": tf.BUNDLE_ID, "name": "MILANAC"}}]
        self.builds = [{"id": "B5", "attributes": {"version": "5", "usesNonExemptEncryption": False}}]
        self.groups = [{"id": "G1", "attributes": {"name": "Club", "isInternalGroup": False,
                                                   "publicLinkEnabled": True,
                                                   "publicLink": "https://testflight.example/join/x"}}]
        self.testers = {"G1": 3}
        self.tester_attributes, self.testers_without_details = {}, 0
        self.calls, self.bodies = [], []
        self.review_error = None
        self.write_errors = {}
        # Stati che la build attraversa, uno per ogni lettura.
        self.states = ["PROCESSING", "VALID"]
        self.external = "READY_FOR_BETA_SUBMISSION"
        # Informazioni sul test compilate su App Store Connect.
        self.app_localizations = [{"id": "L1", "attributes": {
            "locale": "it", "description": "App del club", "feedbackEmail": "club@example.org",
            "privacyPolicyUrl": "https://example.org/privacy"}}]
        self.review_detail = {"contactFirstName": "Mario", "contactLastName": "Rossi",
                              "contactPhone": "+39 333 0000000", "contactEmail": "m@example.org",
                              "demoAccountRequired": True, "demoAccountName": "prova@example.org",
                              "demoAccountPassword": "segreta"}
        self.build_localizations = []
        # I permessi letti da Apple nella firma della build (None: non li dice).
        self.entitlements = {"MILANAC.app/Runner": {tf.APPLE_SIGN_IN: "Default"}}

    def pages(self, path):
        url = urlparse(path)
        q = {k: v[0] for k, v in parse_qs(url.query).items()}
        if url.path == "/apps":
            return [a for a in self.apps if a["attributes"]["bundleId"] == q["filter[bundleId]"]]
        if url.path == "/builds":
            if "filter[version]" in q:
                found = [b for b in self.builds if b["attributes"]["version"] == q["filter[version]"]]
                if found and self.states:
                    found[0]["attributes"]["processingState"] = self.states.pop(0)
                return found
            return self.builds
        if url.path == "/betaGroups":
            return self.groups
        if url.path == "/apps/A1/betaAppLocalizations":
            return self.app_localizations
        if url.path.startswith("/builds/") and url.path.endswith("/betaBuildLocalizations"):
            return self.build_localizations
        if url.path.endswith("/relationships/betaTesters"):
            return [{"id": f"T{n}"} for n in range(self.testers[url.path.split("/")[2]])]
        if url.path == "/betaTesters":
            assert q["fields[betaTesters]"] == "state,appDevices", "nomi ed email non servono"
            return [{"id": f"T{n}", "attributes": self.tester_attributes.get(n, {"state": "INVITED"})}
                    for n in range(self.testers[q["filter[betaGroups]"]] - self.testers_without_details)]
        if url.path.endswith("/relationships/builds"):
            return [{"id": b["id"]} for b in self.builds]
        raise AssertionError(path)

    def call(self, method, path, body=None, quiet=False):
        if path == "/builds/B5?include=buildBundles":
            return {"data": {}, "included": [{"attributes": {"entitlements": self.entitlements}}]}
        if method == "GET":
            found = {
                "/apps/A1": {"primaryLocale": "it"},
                "/apps/A1/betaAppReviewDetail": self.review_detail,
                "/builds/B5/buildBetaDetail": {"externalBuildState": self.external},
                "/builds/B5/preReleaseVersion": {"version": "1.2.0"},
            }.get(path)
            if found is None:
                raise tf.ApiError(404, "not found")
            return {"data": {"attributes": found}}
        self.calls.append((method, path))
        self.bodies.append(body)
        if path in self.write_errors:
            raise tf.ApiError(*self.write_errors[path])
        if path == "/betaGroups":
            g = {"id": "G9", "attributes": body["data"]["attributes"]}
            self.groups.append(g)
            return {"data": g}
        if path == "/betaAppReviewSubmissions" and self.review_error:
            raise tf.ApiError(*self.review_error)
        # Le informazioni scritte si rileggono, come da Apple.
        if path == "/betaAppLocalizations":
            self.app_localizations.append({"id": "L9", "attributes": body["data"]["attributes"]})
        if path.startswith("/betaAppLocalizations/"):
            for loc in self.app_localizations:
                if path.endswith(loc["id"]):
                    loc["attributes"].update(body["data"]["attributes"])
        return {}

    def body(self, method, path):
        return self.bodies[self.calls.index((method, path))]["data"]


def quiet(fn, *a, **k):
    with contextlib.redirect_stdout(io.StringIO()) as out:
        return fn(*a, **k), out.getvalue()


def distribute(asc, **k):
    return quiet(tf.distribute, asc.call, asc.pages, "A1", "5", pause=0, sleep=lambda _: None, **k)


class TestFlight(unittest.TestCase):
    def test_app_e_numero_della_build(self):
        asc = FakeAsc()
        asc.builds = []
        self.assertEqual(tf.find_app(asc.pages)["id"], "A1")
        # Data e ora UTC, come gli APK.
        now = datetime.datetime(2026, 12, 24, 14, 5, tzinfo=datetime.timezone.utc)
        self.assertEqual(tf.next_build_number(asc.pages, "A1", now), 263581405)
        asc.builds = [{"id": "b", "attributes": {"version": v}} for v in ("3", "12", "7", "x")]
        self.assertEqual(tf.next_build_number(asc.pages, "A1", now), 263581405)
        # Due build nello stesso minuto: Apple rifiuta un numero già usato.
        asc.builds.append({"id": "b", "attributes": {"version": "263581405"}})
        self.assertEqual(tf.next_build_number(asc.pages, "A1", now), 263581406)

    def test_app_mancante_spiega_cosa_fare(self):
        asc = FakeAsc()
        asc.apps = []
        with self.assertRaises(SystemExit) as e:
            tf.find_app(asc.pages)
        self.assertIn("Nuova app", str(e.exception))

    def test_distribuzione_crea_il_gruppo_e_chiede_la_revisione(self):
        asc = FakeAsc()
        asc.groups = []
        esito, out = distribute(asc)
        self.assertEqual(esito, "in revisione")
        self.assertEqual(asc.calls, [
            ("POST", "/betaGroups"),
            ("POST", "/betaGroups/G9/relationships/builds"),
            ("POST", "/betaBuildLocalizations"),
            ("POST", "/betaAppReviewSubmissions"),
        ])
        self.assertTrue(asc.groups[0]["attributes"]["publicLinkEnabled"])
        # Il "Cosa testare" che Apple chiede per i tester esterni, nella lingua dell'app.
        whats_new = asc.body("POST", "/betaBuildLocalizations")
        self.assertEqual(whats_new["attributes"], {"locale": "it", "whatsNew": tf.WHATS_NEW})
        self.assertEqual(whats_new["relationships"]["build"]["data"]["id"], "B5")
        self.assertIn("PROCESSING", out)
        self.assertNotIn("http", out)
        self.assertNotIn("mancano", out)

    def test_scrive_solo_le_informazioni_pubbliche_vuote(self):
        asc = FakeAsc()
        asc.app_localizations = [{"id": "L1", "attributes": {**VUOTE, "description": "La mia"}}]
        esito, out = distribute(asc)
        self.assertEqual(esito, "in revisione")
        scritto = asc.body("PATCH", "/betaAppLocalizations/L1")["attributes"]
        # La descrizione scritta a mano resta; email e privacy sono quelle pubbliche del club.
        self.assertEqual(scritto, {"feedbackEmail": tf.public_info()["feedbackEmail"],
                                   "privacyPolicyUrl": tf.PRIVACY_URL})
        self.assertIn("@", scritto["feedbackEmail"])
        self.assertIn("email per i commenti", out)
        self.assertNotIn(scritto["feedbackEmail"], out)

    def test_senza_nessuna_lingua_la_crea(self):
        asc = FakeAsc()
        asc.app_localizations = []
        esito, _ = distribute(asc)
        self.assertEqual(esito, "in revisione")
        creata = asc.body("POST", "/betaAppLocalizations")
        self.assertEqual(creata["attributes"], {"locale": "it", **tf.public_info()})
        self.assertEqual(creata["relationships"]["app"]["data"]["id"], "A1")

    def test_dice_quali_campi_mancano_senza_mostrarne_i_valori(self):
        asc = FakeAsc()
        asc.builds[0]["attributes"]["usesNonExemptEncryption"] = None
        asc.review_detail.update(contactPhone="", demoAccountPassword=None)
        asc.review_error = (422, '{"errors":[{"code":"ENTITY_UNPROCESSABLE.MISSING_REQUIRED_DATA"}]}')
        esito, out = distribute(asc)
        self.assertEqual(esito, "nel gruppo, revisione non richiesta")
        self.assertEqual(asc.calls[0], ("POST", "/betaGroups/G1/relationships/builds"))
        for campo in ("telefono del contatto", "password dell'account di prova",
                      "conformità all'esportazione", "solo revisione"):
            self.assertIn(campo, out)
        self.assertNotIn("email per i commenti", out)
        for valore in ("club@example.org", "Mario", "prova@example.org", "m@example.org"):
            self.assertNotIn(valore, out)

    def test_senza_account_di_prova_non_si_manda(self):
        asc = FakeAsc()
        asc.review_detail.update(demoAccountName=None, demoAccountPassword=None,
                                 demoAccountRequired=False)
        esito, out = distribute(asc)
        self.assertEqual(esito, "nel gruppo, manca l'account di prova per Apple")
        self.assertNotIn(("POST", "/betaAppReviewSubmissions"), asc.calls)
        # Il resto è fatto: quando c'è l'account basta "solo revisione".
        self.assertIn(("POST", "/betaBuildLocalizations"), asc.calls)
        self.assertIn("nome utente dell'account di prova", out)
        self.assertIn("solo revisione", out)
        # Dati non letti: decide Apple.
        asc = FakeAsc()
        asc.review_detail = None
        self.assertEqual(distribute(asc)[0], "in revisione")

    def test_senza_il_permesso_di_apple_non_si_manda(self):
        asc = FakeAsc()
        asc.entitlements = {"MILANAC.app/Runner": {"get-task-allow": "false"}}
        esito, out = distribute(asc)
        self.assertEqual(esito, "nel gruppo, manca il permesso di Apple")
        self.assertNotIn(("POST", "/betaAppReviewSubmissions"), asc.calls)
        self.assertIn("Continua con Apple", out)
        lines, _ = quiet(tf.report, asc.call, asc.pages, "A1")
        self.assertIn("senza il permesso di Apple", lines[0])
        # Apple non dice i permessi: si va avanti.
        asc.entitlements = None
        self.assertEqual(distribute(asc)[0], "in revisione")

    def test_tutto_compilato_ma_apple_rifiuta_lo_stesso(self):
        asc = FakeAsc()
        asc.review_error = (422, '{"errors":[{"title":"Missing required information"}]}')
        esito, out = distribute(asc)
        self.assertEqual(esito, "nel gruppo, revisione non richiesta")
        self.assertIn("risultano compilate", out)
        self.assertIn("Missing required information", out)

    def test_un_campo_rifiutato_non_ferma_la_revisione(self):
        asc = FakeAsc()
        asc.app_localizations = [{"id": "L1", "attributes": dict(VUOTE)}]
        asc.write_errors = {"/betaAppLocalizations/L1": (409, "no"), "/betaBuildLocalizations": (409, "no")}
        esito, out = distribute(asc)
        self.assertEqual(esito, "in revisione")
        self.assertIn("non l'ha accettato (409)", out)
        self.assertIn("mancano: ", out)

    def test_gia_mandata_non_si_chiede_di_nuovo(self):
        for stato in ("WAITING_FOR_BETA_REVIEW", "IN_BETA_TESTING"):
            asc = FakeAsc()
            asc.external = stato
            esito, out = distribute(asc)
            self.assertEqual(esito, tf.EXTERNAL_STATES[stato])
            self.assertNotIn(("POST", "/betaAppReviewSubmissions"), asc.calls)
            self.assertIn("Non serve chiedere di nuovo", out)

    def test_cosa_testare_esistente_resta_o_si_sostituisce_con_le_novita(self):
        asc = FakeAsc()
        asc.build_localizations = [{"id": "W1", "attributes": {"locale": "it",
                                                               "whatsNew": "Già scritto"}}]
        distribute(asc)
        self.assertNotIn(("PATCH", "/betaBuildLocalizations/W1"), asc.calls)

        asc.states = ["VALID"]
        distribute(asc, whats_new="Colonna sonora")
        self.assertEqual(asc.body("PATCH", "/betaBuildLocalizations/W1")["attributes"],
                         {"whatsNew": "Colonna sonora"})

    def test_stato_legge_soltanto_e_non_mostra_dati(self):
        asc = FakeAsc()
        asc.groups.append({"id": "G2", "attributes": {"name": "Amici di Mario", "isInternalGroup": False,
                                                      "publicLinkEnabled": False}})
        asc.groups.append({"id": "G3", "attributes": {"name": "Interni", "isInternalGroup": True}})
        asc.testers = {"G1": 3, "G2": 1, "G3": 2}
        asc.review_detail["demoAccountName"] = None
        righe, _ = quiet(tf.report, asc.call, asc.pages, "A1")
        testo = "\n".join(righe)
        self.assertEqual(asc.calls, [])
        self.assertIn("Versione 1.2.0, build 5: mai mandata alla revisione beta.", righe)
        self.assertIn('Gruppo esterno "Club": 3 tester, link pubblico acceso, build 5.', righe)
        self.assertIn("Gruppo esterno con un altro nome: 1 tester, link pubblico spento, build 5.", righe)
        self.assertIn("Gruppo interno con un altro nome: 2 tester, build 5.", righe)
        self.assertIn("nome utente dell'account di prova", testo)
        for privato in ("Mario", "http", "@", "segreta"):
            self.assertNotIn(privato, testo)

    def test_stato_dice_quante_installazioni_per_build(self):
        asc = FakeAsc()
        asc.testers, asc.testers_without_details = {"G1": 9}, 2
        asc.tester_attributes = {
            0: {"state": "INSTALLED", "appDevices": [{"model": "iPhone17,1", "appBuildVersion": "1.2.0 (263631149)"}]},
            # Due dispositivi: conta il più aggiornato, confrontando i numeri e non le lettere.
            1: {"state": "INSTALLED", "appDevices": [{"appBuildVersion": "1.0.0 (5)"},
                                                     {"appBuildVersion": "1.2.0 (263631149)"}]},
            2: {"state": "INSTALLED", "appDevices": [{"appBuildVersion": "1.0.0 (5)"}]},
            3: {"state": "ACCEPTED", "appDevices": []},
            4: {"state": "INSTALLED", "appDevices": None},
            5: {"state": "NOVITA_DI_APPLE"},
        }
        righe, _ = quiet(tf.report, asc.call, asc.pages, "A1")
        self.assertIn('Gruppo esterno "Club": 9 tester, link pubblico acceso, build 5.', righe)
        self.assertIn("  Sugli iPhone di questo gruppo: 1.2.0 (263631149): 2; 1.0.0 (5): 1; "
                      "senza dettagli da Apple: 2; invito accettato, app da installare: 1; "
                      "installata, versione non detta da Apple: 1; stato sconosciuto: 1; "
                      "invito da accettare: 1.", righe)
        self.assertNotIn("iPhone17", "\n".join(righe))
        asc.testers, asc.testers_without_details = {"G1": 0}, 0
        righe, _ = quiet(tf.report, asc.call, asc.pages, "A1")
        self.assertNotIn("Sugli iPhone", "\n".join(righe))

    def test_stato_senza_build_e_con_uno_stato_nuovo_di_apple(self):
        asc = FakeAsc()
        asc.external = "STATO_NUOVO"
        self.assertIn("Versione 1.2.0, build 5: STATO_NUOVO.", tf.report(asc.call, asc.pages, "A1"))
        asc.builds[0]["attributes"]["expired"] = True
        self.assertIn("Versione 1.2.0, build 5: scaduta.", tf.report(asc.call, asc.pages, "A1"))
        asc.builds = []
        self.assertIn("Nessuna build caricata.", tf.report(asc.call, asc.pages, "A1"))

    def test_build_scartata_o_mai_pronta(self):
        asc = FakeAsc()
        asc.states = ["INVALID"]
        with self.assertRaises(SystemExit) as e:
            quiet(tf.wait_for_build, asc.pages, "A1", "5", pause=0, sleep=lambda _: None)
        self.assertIn("scartato", str(e.exception))
        asc.builds = []
        with self.assertRaises(SystemExit) as e:
            quiet(tf.wait_for_build, asc.pages, "A1", "5", timeout=60, pause=30,
                  sleep=lambda _: None)
        self.assertIn("non è pronta", str(e.exception))


class Funzioni(unittest.TestCase):
    def test_accende_solo_quelle_che_mancano(self):
        fatte = []

        def call(method, path, body=None):
            if method == "GET":
                return {"data": [{"attributes": {"capabilityType": "PUSH_NOTIFICATIONS"}}]}
            fatte.append((path, body["data"]))
            return {}

        with mock.patch.object(apple_api, "call", call):
            nuove, _ = quiet(apple_api.enable_capabilities, {"id": "ID1"})
        self.assertEqual(nuove, ["APPLE_ID_AUTH"])
        (path, data), = fatte
        self.assertEqual(path, "/bundleIdCapabilities")
        self.assertEqual(data["attributes"]["settings"][0]["options"], [{"key": "PRIMARY_APP_CONSENT"}])
        self.assertEqual(data["relationships"]["bundleId"]["data"]["id"], "ID1")


if __name__ == "__main__":
    unittest.main()

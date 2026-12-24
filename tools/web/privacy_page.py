#!/usr/bin/env python3
"""Pagina pubblica dell'informativa privacy dell'app, per gli store (Google Play e App Store
chiedono un indirizzo web): https://milanacproclub.vercel.app/privacy

Il testo è lo stesso dell'app (assets/legal/privacy.md), con l'email del club al posto di
{{EMAIL}}. Uso:
  python3 tools/web/privacy_page.py          # riscrive sito/privacy.html
  python3 tools/web/privacy_page.py --check  # errore se sito/privacy.html non è aggiornata (CI)
"""
import html
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets" / "legal" / "privacy.md"
TARGET = ROOT / "sito" / "privacy.html"


def contact_email() -> str:
    email = json.loads((ROOT / "env" / "prod.json").read_text(encoding="utf-8")).get("CONTACT_EMAIL", "")
    if not email.strip():
        sys.exit("env/prod.json: CONTACT_EMAIL vuoto, la pagina privacy non ha un contatto.")
    return email.strip()


def body_html(markdown: str, email: str) -> str:
    """Il poco Markdown dell'informativa: titoli (#, ##), elenchi (- ) e paragrafi."""
    out, items = [], []

    def close_list():
        if items:
            out.append("<ul>\n" + "\n".join(f"  <li>{i}</li>" for i in items) + "\n</ul>")
            items.clear()

    mail = f'<a href="mailto:{html.escape(email)}">{html.escape(email)}</a>'
    for raw in markdown.splitlines():
        line = html.escape(raw.strip(), quote=False).replace("{{EMAIL}}", mail)
        if not line:
            close_list()
        elif line.startswith("## "):
            close_list()
            out.append(f"<h2>{line[3:]}</h2>")
        elif line.startswith("# "):
            close_list()
            out.append(f"<h1>{line[2:]}</h1>")
        elif line.startswith("- "):
            items.append(line[2:])
        else:
            close_list()
            out.append(f"<p>{line}</p>")
    close_list()
    return "\n".join(out)


def page() -> str:
    body = body_html(SOURCE.read_text(encoding="utf-8"), contact_email())
    return f"""<!doctype html>
<!-- Generata da tools/web/privacy_page.py da assets/legal/privacy.md: non modificarla a mano. -->
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Informativa sulla privacy · App MILANAC Pro Club</title>
<meta name="robots" content="noindex">
<link rel="icon" href="img/stemma.png">
<style>
  :root {{ color-scheme: dark; }}
  body {{ margin: 0; background: #0b0b0c; color: #e9e6df; font: 17px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }}
  main {{ max-width: 760px; margin: 0 auto; padding: 32px 20px 64px; }}
  header {{ display: flex; align-items: center; gap: 14px; margin-bottom: 8px; }}
  header img {{ width: 56px; height: 56px; }}
  header a {{ color: #d6b354; text-decoration: none; font-weight: 600; letter-spacing: .08em; text-transform: uppercase; }}
  h1 {{ color: #d6b354; font-size: 30px; line-height: 1.2; margin: 24px 0 4px; }}
  h2 {{ color: #d6b354; font-size: 20px; margin: 32px 0 8px; }}
  a {{ color: #d6b354; }}
  ul {{ padding-left: 22px; }}
  li {{ margin: 6px 0; }}
</style>
</head>
<body>
<main>
<header><img src="img/stemma.png" alt="" width="56" height="56"><a href="/">MILANAC Pro Club</a></header>
{body}
</main>
</body>
</html>
"""


def main() -> None:
    text = page()
    if "--check" in sys.argv:
        if not TARGET.exists() or TARGET.read_text(encoding="utf-8") != text:
            sys.exit("sito/privacy.html non è aggiornata: lancia python3 tools/web/privacy_page.py")
        print("sito/privacy.html aggiornata")
        return
    TARGET.write_text(text, encoding="utf-8")
    print(f"Scritta {TARGET.relative_to(ROOT)}")


if __name__ == "__main__":
    main()

#!/usr/bin/env bash
# Rigenera assets/scene/ (lo stadio di notte e le tessere del Club) da
# tools/scene/genera.js. Servono Node con Playwright (Chromium) e Python con Pillow.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
node "$root/tools/scene/genera.js" "$tmp"
python3 - "$tmp" "$root/assets/scene" <<'PY'
import sys
from pathlib import Path
from PIL import Image

src, out = Path(sys.argv[1]), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
total = 0
for png in sorted(src.glob("*.png")):
    image = Image.open(png).convert("RGB")
    if png.stem != "stadio":
        image = image.resize((598, 437), Image.LANCZOS)
    target = out / f"{png.stem}.webp"
    image.save(target, "WEBP", quality=72 if png.stem == "stadio" else 78, method=6)
    total += target.stat().st_size
    print(f"{target.name}: {image.size[0]}x{image.size[1]}, {target.stat().st_size // 1024} KB")
print(f"Totale: {total // 1024} KB")
PY

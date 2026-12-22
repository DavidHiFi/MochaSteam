"""Fail if the Steam theme paints its own hover on the Windows title-bar dots.

Those dots are the real window buttons. A circle or ring drawn on them is the
mistake. Windows draws the hover once the dots count as the real buttons.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent
BAD = re.compile(
    r"title-area-icon[^{]*::(?:before|after)\s*\{[^}]*border-radius\s*:\s*(?:50%|999)",
    re.I | re.S,
)


def main() -> int:
    hits = []
    for path in ROOT.rglob("*.css"):
        text = path.read_text(encoding="utf-8", errors="replace")
        if BAD.search(text):
            hits.append(str(path))
    if hits:
        print("Steam title dots must not get a painted hover:")
        print("\n".join(hits))
        return 1
    print("ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())

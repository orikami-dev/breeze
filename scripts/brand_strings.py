#!/usr/bin/env python3
"""Ondéa: shows the app's name instead of "Musify" (or "Ongaku", its name up
to 1.3) in the app's texts.

Rewrites the translation files (lib/localization/app_*.arb) in place, line by
line so upstream formatting is kept. The name is read from lib/ongaku/brand.dart
(`appName`). The translate / translateDescription texts keep "Musify": they
point at Musify's translation project on Crowdin. Musify's local sync texts
("other Musify devices") are rewritten too: the devices run this app.
Run after every upstream merge (sync_upstream.sh does it); verify.sh checks it.

Usage: scripts/brand_strings.py [--check]
"""
import pathlib
import re
import sys

KEEP = {"translate", "translateDescription"}
OLD_NAMES = ("Musify", "Ongaku")
LINE = re.compile(r'^(\s*"([^"@]+)"\s*:\s*")(.*)$')

brand = pathlib.Path("lib/ongaku/brand.dart").read_text(encoding="utf-8")
NAME = re.search(r"const appName = '([^']+)';", brand).group(1)

# Turkish suffixes follow the last vowel of the name and whether it ends in a
# vowel ("Ongaku'ın" becomes "Ondéa'nın").
TR_SUFFIX = {
    "ın": "nın", "in": "nın", "un": "nın", "ün": "nın",
    "ı": "yı", "i": "yı", "u": "yı", "ü": "yı",
    "a": "ya", "e": "ya",
    "da": "da", "de": "da", "dan": "dan", "den": "dan",
}


def rebrand(text, lang):
    for old in OLD_NAMES:
        if lang == "tr":
            text = re.sub(
                old + r"'(\w+)",
                lambda m: f"{NAME}'{TR_SUFFIX.get(m.group(1), m.group(1))}",
                text,
            )
        if lang == "hu" and NAME.endswith("a"):  # a final -a lengthens: "Ondéát"
            text = re.sub(old + r"-t\b", NAME[:-1] + "át", text)
        text = text.replace(old, NAME)
    if lang == "fr":  # French elision before a vowel
        text = re.sub(r"\b(qu|d|l)e " + NAME, r"\1'" + NAME, text)
    if lang == "hu" and NAME[0] in "AEIOUÁÉÍÓÖŐÚÜŰ":  # "az" before a vowel
        text = re.sub(r"\b([Aa]) " + NAME[:-1], r"\1z " + NAME[:-1], text)
    return text


changed = []
for arb in sorted(pathlib.Path("lib/localization").glob("app_*.arb")):
    lang = arb.stem[len("app_"):]
    lines = arb.read_text(encoding="utf-8").split("\n")
    out = []
    for line in lines:
        m = LINE.match(line)
        if m and m.group(2) not in KEEP and any(o in m.group(3) for o in OLD_NAMES):
            line = m.group(1) + rebrand(m.group(3), lang)
        out.append(line)
    if out != lines:
        changed.append(str(arb))
        if "--check" not in sys.argv:
            arb.write_text("\n".join(out), encoding="utf-8")

if "--check" in sys.argv and changed:
    print(f"Texts still say {' or '.join(OLD_NAMES)}, run scripts/brand_strings.py:", *changed)
    sys.exit(1)
print(f"{len(changed)} file(s) {'to fix' if '--check' in sys.argv else 'updated'}")

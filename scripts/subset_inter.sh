#!/usr/bin/env bash
# Breeze 3.1 (léger): the bundled Inter is ONE variable font (weights 400 to
# 800 on its `wght` axis) instead of five static files: -667 KB of files,
# about -344 KB once compressed. Flutter picks the weight of each text on
# the axis (FontWeight); test/breeze_inter_weights_test.dart compares the
# five weights with the static files of 3.0.
#
# Trimmed to the scripts the app shows (Latin with Vietnamese, Greek,
# Cyrillic, punctuation, currency, arrows and common symbols); other
# scripts (Hebrew, Hindi, Tamil, CJK...) already come from Android's own
# fonts (♪ ♫ and U+20C0, new in Inter 4.1, are left out: same glyphs as
# 3.0). Keeps kerning, marks, ligatures (`calt`), fractions and `tnum`
# (tabular figures, used by the timers); drops the stylistic sets, the
# hinting and the glyph names. The optical size axis is fixed at 14 (the
# text cut, as the static « Inter » files).
#
# Needs fonttools (pip install fonttools). Start from Inter's release file
# InterVariable.ttf (https://github.com/rsms/inter, v4.1, SIL OFL 1.1):
#   scripts/subset_inter.sh path/to/InterVariable.ttf assets/fonts/inter/Inter-Variable.ttf
set -euo pipefail
src="$1"
out="$2"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fonttools varLib.instancer "$src" opsz=14 wght=400:800 -o "$tmp/inter.ttf"
pyftsubset "$tmp/inter.ttf" \
  --unicodes='U+0000-036F,U+0370-03FF,U+0400-052F,U+1E00-1EFF,U+2000-206F,U+20A0-20BF,U+2100-218F,U+2190-21FF,U+2200-22FF,U+2300-23FF,U+25A0-25FF,U+2600-2669,U+266C-27BF,U+FB00-FB06,U+FEFF,U+FFFD' \
  --layout-features=calt,ccmp,dnom,frac,kern,locl,mark,mkmk,numr,tnum \
  --no-hinting --no-glyph-names --notdef-outline \
  --name-IDs='*' --name-legacy --name-languages='*' \
  --output-file="$out"

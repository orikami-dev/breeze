#!/usr/bin/env bash
# Breeze 3.0 (léger): trims the bundled Inter fonts to the scripts the app
# shows (Latin with Vietnamese, Greek, Cyrillic, punctuation, currency,
# arrows and common symbols); other scripts (Hebrew, Hindi, Tamil, CJK...)
# already come from Android's own fonts. Drops Inter's private-use and
# polytonic Greek glyphs, the optional stylistic sets and the glyph names;
# keeps kerning, ligatures, `tnum` (tabular figures, used by the timers),
# `case` and `zero`. About -60 KB per weight in the APK.
#
# Needs fonttools (pip install fonttools). Start from Inter's release files
# (https://github.com/rsms/inter, SIL OFL 1.1), not from already trimmed ones:
#   scripts/subset_inter.sh path/to/Inter-Regular.ttf assets/fonts/inter/Inter-400.ttf
set -euo pipefail
src="$1"
out="$2"
pyftsubset "$src" \
  --unicodes='U+0000-036F,U+0370-03FF,U+0400-052F,U+1E00-1EFF,U+2000-206F,U+20A0-20CF,U+2100-218F,U+2190-21FF,U+2200-22FF,U+2300-23FF,U+25A0-25FF,U+2600-27BF,U+FB00-FB06,U+FEFF,U+FFFD' \
  --layout-features+=tnum,case,zero \
  --no-glyph-names --notdef-outline \
  --name-IDs='*' --name-legacy --name-languages='*' \
  --output-file="$out"

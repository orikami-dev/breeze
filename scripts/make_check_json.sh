#!/usr/bin/env bash
# Breeze: writes the in-app updater's check.json for a release.
#
#   scripts/make_check_json.sh <Breeze.apk> <version> <docs/releases/<version>.md> [out]
#
# sha256 and size come from the APK; the notes are the bullet lists under
# « ## Français » and « ## English » of the release notes file; « major » is
# set when its first heading carries ⭐. Writes ./check.json unless [out] is
# given. Publish it on the `update` branch (see ONGAKU.md, « Publication »).
set -euo pipefail

if [ $# -lt 3 ]; then
  echo "usage: $0 <apk> <version> <notes.md> [out]" >&2
  exit 2
fi
apk=$1
version=$2
notes=$3
out=${4:-check.json}

[ -f "$apk" ] || { echo "no APK: $apk" >&2; exit 1; }
[ -f "$notes" ] || { echo "no notes: $notes" >&2; exit 1; }
[[ "$version" =~ ^[0-9]{1,6}(\.[0-9]{1,6}){0,3}$ ]] || {
  echo "version must be dotted numbers: $version" >&2
  exit 1
}

sha=$(sha256sum "$apk" | cut -d' ' -f1)
size=$(stat -c %s "$apk")

python3 -I - "$version" "$sha" "$size" "$notes" "$out" <<'PY'
import datetime, json, re, sys

version, sha, size, notes_path, out = sys.argv[1:]
text = open(notes_path, encoding="utf-8").read()

sections = {"fr": ("français", "francais"), "en": ("english",)}
notes, current = {}, None
bullet = re.compile(r"^\s*[-*+]\s+(.*)$")


def clean(line):
    line = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", line)
    line = re.sub(r"(\*\*|__|\*|`|~~)", "", line)
    return re.sub(r"\s+", " ", line).strip()[:220]


for line in text.splitlines():
    heading = re.match(r"^\s*#{1,3}\s+(.*)$", line)
    if heading:
        title = heading.group(1).strip().lower()
        current = next(
            (k for k, names in sections.items() if title.startswith(names)), None
        )
        continue
    m = bullet.match(line)
    if current and m and clean(m.group(1)):
        notes.setdefault(current, []).append(clean(m.group(1)))

first = next((l for l in text.splitlines() if l.startswith("#")), "")
data = {
    "version": version,
    "url": f"https://github.com/orikami-dev/breeze/releases/download/v{version}/Breeze.apk",
    "sha256": sha,
    "size": int(size),
    "date": datetime.date.today().isoformat(),
    "major": "⭐" in first,
    "notes": {k: v[:16] for k, v in notes.items()},
    "announcementurl": None,
}
with open(out, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
    f.write("\n")
print(f"{out}: Breeze {version}, {int(size) / 1e6:.1f} MB, "
      + ", ".join(f"{len(v)} {k} notes" for k, v in notes.items()))
PY

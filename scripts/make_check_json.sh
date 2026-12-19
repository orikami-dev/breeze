#!/usr/bin/env bash
# Breeze: writes the in-app updater's check.json for a release.
#
#   scripts/make_check_json.sh <Breeze.apk> <version> <docs/releases/<version>.md> [out] [Breeze-armeabi-v7a.apk]
#
# sha256 and size come from the APK; the notes are the bullet lists under
# « ## Français » and « ## English » of the release notes file; « major » is
# set when its first heading carries ⭐. Writes ./check.json unless [out] is
# given. Publish it on the `update` branch (see ONGAKU.md, « Publication »).
#
# Breeze 3.1, two APKs. <Breeze.apk> is the arm64 one: `url`, `sha256` and
# `size` are ALWAYS its own, because every version up to 3.0.3 is arm64 only
# and reads those three fields. With the 32-bit APK as the fifth argument the
# file also gets `apks`, one entry per ABI (link, sha256, size), which 3.1
# and later read (lib/ongaku/maj/update_check.dart). Without it the file is
# what it was before 3.1, byte for byte. Each APK must hold native code for
# its own ABI only (swapped arguments are refused).
set -euo pipefail

if [ $# -lt 3 ]; then
  echo "usage: $0 <Breeze.apk> <version> <notes.md> [out] [Breeze-armeabi-v7a.apk]" >&2
  exit 2
fi
apk=$1
version=$2
notes=$3
out=${4:-check.json}
apk32=${5:-}

[ -f "$apk" ] || { echo "no APK: $apk" >&2; exit 1; }
[ -f "$notes" ] || { echo "no notes: $notes" >&2; exit 1; }
[ -z "$apk32" ] || [ -f "$apk32" ] || { echo "no APK: $apk32" >&2; exit 1; }
[[ "$version" =~ ^[0-9]{1,6}(\.[0-9]{1,6}){0,3}$ ]] || {
  echo "version must be dotted numbers: $version" >&2
  exit 1
}

# The ABIs an APK holds native code for (its lib/<abi>/ folders).
abis_of() {
  python3 -I -c '
import sys, zipfile
try:
    names = zipfile.ZipFile(sys.argv[1]).namelist()
except Exception as e:
    sys.exit(f"not an APK: {sys.argv[1]} ({e})")
print(",".join(sorted({n.split("/")[1] for n in names if n.startswith("lib/") and n.count("/") >= 2})))
' "$1"
}
abis=$(abis_of "$apk")
if [ "$abis" != "arm64-v8a" ]; then
  echo "the first APK must be the arm64 one (lib/arm64-v8a only): $apk has '$abis'" >&2
  exit 1
fi
sha32=
size32=
if [ -n "$apk32" ]; then
  abis32=$(abis_of "$apk32")
  if [ "$abis32" != "armeabi-v7a" ]; then
    echo "the fifth argument must be the 32-bit APK (lib/armeabi-v7a only): $apk32 has '$abis32'" >&2
    exit 1
  fi
  sha32=$(sha256sum "$apk32" | cut -d' ' -f1)
  size32=$(stat -c %s "$apk32")
fi

sha=$(sha256sum "$apk" | cut -d' ' -f1)
size=$(stat -c %s "$apk")

python3 -I - "$version" "$sha" "$size" "$notes" "$out" "$sha32" "$size32" <<'PY'
import datetime, json, re, sys

version, sha, size, notes_path, out, sha32, size32 = sys.argv[1:]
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
release = f"https://github.com/orikami-dev/breeze/releases/download/v{version}"
data = {
    "version": version,
    # The arm64 APK, always: what every version up to 3.0.3 reads.
    "url": f"{release}/Breeze.apk",
    "sha256": sha,
    "size": int(size),
}
if sha32:
    # Breeze 3.1 and later: the file of the app's own ABI.
    data["apks"] = {
        "arm64-v8a": {
            "url": f"{release}/Breeze.apk",
            "sha256": sha,
            "size": int(size),
        },
        "armeabi-v7a": {
            "url": f"{release}/Breeze-armeabi-v7a.apk",
            "sha256": sha32,
            "size": int(size32),
        },
    }
data |= {
    "date": datetime.date.today().isoformat(),
    "major": "⭐" in first,
    "notes": {k: v[:16] for k, v in notes.items()},
    "announcementurl": None,
}
with open(out, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
    f.write("\n")
print(f"{out}: Breeze {version}, arm64 {int(size) / 1e6:.1f} MB, "
      + (f"armeabi-v7a {int(size32) / 1e6:.1f} MB, " if sha32 else "")
      + ", ".join(f"{len(v)} {k} notes" for k, v in notes.items()))
PY

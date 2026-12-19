#!/usr/bin/env bash
# Breeze 3.1: what a release must pass before it is published, in one run.
# One line per check (PASS, FAIL or SKIP), exit 1 when anything failed.
#
#   scripts/release_checks.sh <Breeze.apk> [<Breeze-armeabi-v7a.apk>] [options]
#
#   --check <check.json>   also check that file against the APKs
#   --lock <pubspec.lock>  another lock file (default: ./pubspec.lock)
#   --osv-answer <file>    a saved answer of OSV instead of asking it
#   --osv-only             only the dependency advisory check
#
# Checks, per APK (the first must be the arm64 one, the second the 32-bit):
#   size      scripts/apk_size.sh: one ABI, the right one, under its budget
#   signed    apksigner verifies it, and it is not Android's debug key
#             (EXPECT_CERT_SHA256=<hex> also compares the certificate)
#   16 KB     zipalign -c -P 16 4 (Android 15+ devices with 16 KB pages)
#   identity  package id, version name and code equal to pubspec.yaml and
#             lib/ongaku/brand.dart
#   native    no native library names an io/flutter/util class (the R8 rule
#             removed in 3.1, see android/app/proguard-rules.pro)
# Then:
#   check.json  (with --check) version, links, SHA-256 and sizes equal to
#               the APKs, for every ABI
#   advisories  every hosted package of pubspec.lock asked to OSV
#               (https://api.osv.dev/v1/querybatch, ecosystem Pub). Only
#               package names and versions are sent. Without network:
#               « non vérifié (hors ligne) », which is not a failure.
#               OSV_ALLOW="ID1,ID2" accepts advisories on purpose.
#
# Needs python3, and for the APK checks the Android SDK build tools
# (ANDROID_HOME) with Java.
set -uo pipefail

cd "$(dirname "$0")/.."

apks=()
check_json=
lock=pubspec.lock
osv_answer=
osv_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) check_json="${2:-}"; shift 2 ;;
    --lock) lock="${2:-}"; shift 2 ;;
    --osv-answer) osv_answer="${2:-}"; shift 2 ;;
    --osv-only) osv_only=1; shift ;;
    -h|--help) sed -n '2,32p' "$0"; exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) apks+=("$1"); shift ;;
  esac
done
if [ "$osv_only" = 0 ] && { [ ${#apks[@]} -lt 1 ] || [ ${#apks[@]} -gt 2 ]; }; then
  echo "usage: scripts/release_checks.sh <Breeze.apk> [<Breeze-armeabi-v7a.apk>] [--check check.json]" >&2
  exit 2
fi

failed=0
pass() { echo "PASS  $1"; }
skip() { echo "SKIP  $1"; }
fail() { echo "FAIL  $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# What the sources say the release is.
want_version=$(sed -n 's/^version: *\([0-9.]*\)+\([0-9]*\).*/\1/p' pubspec.yaml | head -1)
want_code=$(sed -n 's/^version: *\([0-9.]*\)+\([0-9]*\).*/\2/p' pubspec.yaml | head -1)
brand_version=$(sed -n "s/^const ongakuVersion = '\(.*\)';/\1/p" lib/ongaku/brand.dart | head -1)
brand_code=$(sed -n 's/^const ongakuVersionCode = \([0-9]*\);/\1/p' lib/ongaku/brand.dart | head -1)
want_id=$(sed -n "s/^const androidApplicationId = '\(.*\)';/\1/p" lib/ongaku/brand.dart | head -1)

tool() { # newest build-tools copy of $1, or nothing
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  [ -n "$sdk" ] || return 0
  find "$sdk/build-tools" -maxdepth 2 -name "$1" 2>/dev/null | sort -V | tail -1
}

check_apk() { # path, ABI
  local apk="$1" abi="$2" name
  name="$(basename "$apk") ($abi)"
  if [ ! -f "$apk" ]; then
    fail "$name: no such file"
    return
  fi

  if scripts/apk_size.sh "$apk" "$abi" >"$TMP/size.log" 2>&1; then
    pass "$name size: $(sed -n '1s/.*: //p' "$TMP/size.log")"
  else
    fail "$name size: $(tail -1 "$TMP/size.log")"
  fi

  local apksigner zipalign aapt2
  apksigner="$(tool apksigner)"
  zipalign="$(tool zipalign)"
  aapt2="$(tool aapt2)"

  if [ -z "$apksigner" ]; then
    fail "$name signed: no apksigner (set ANDROID_HOME)"
  elif "$apksigner" verify --print-certs "$apk" >"$TMP/sign.log" 2>&1; then
    local cert subject
    cert=$(sed -n 's/^Signer #1 certificate SHA-256 digest: //p' "$TMP/sign.log" | head -1)
    subject=$(sed -n 's/^Signer #1 certificate DN: //p' "$TMP/sign.log" | head -1)
    if echo "$subject" | grep -q 'CN=Android Debug'; then
      fail "$name signed: with Android's debug key"
    elif [ -n "${EXPECT_CERT_SHA256:-}" ] &&
      [ "$(echo "$EXPECT_CERT_SHA256" | tr 'A-F' 'a-f' | tr -d ':')" != "$cert" ]; then
      fail "$name signed: certificate $cert is not the expected one"
    else
      pass "$name signed: certificate SHA-256 $cert"
    fi
  else
    fail "$name signed: $(grep -v '^WARNING' "$TMP/sign.log" | head -1)"
  fi

  if [ -z "$zipalign" ]; then
    fail "$name 16 KB: no zipalign (set ANDROID_HOME)"
  elif "$zipalign" -c -P 16 4 "$apk" >"$TMP/align.log" 2>&1; then
    pass "$name 16 KB: aligned (zipalign -c -P 16 4)"
  else
    fail "$name 16 KB: $(grep -v 'OK' "$TMP/align.log" | tail -1)"
  fi

  if [ -z "$aapt2" ]; then
    fail "$name identity: no aapt2 (set ANDROID_HOME)"
  elif "$aapt2" dump badging "$apk" >"$TMP/badging.log" 2>"$TMP/badging.err"; then
    local line id code version
    line=$(grep -m1 '^package:' "$TMP/badging.log")
    id=$(echo "$line" | sed -n "s/.* name='\([^']*\)'.*/\1/p")
    code=$(echo "$line" | sed -n "s/.*versionCode='\([^']*\)'.*/\1/p")
    version=$(echo "$line" | sed -n "s/.*versionName='\([^']*\)'.*/\1/p")
    if [ "$id" = "$want_id" ] && [ "$version" = "$want_version" ] && [ "$code" = "$want_code" ]; then
      pass "$name identity: $id $version ($code)"
    else
      fail "$name identity: $id $version ($code), expected $want_id $want_version ($want_code)"
    fi
  else
    fail "$name identity: aapt2 cannot read it ($(head -1 "$TMP/badging.err"))"
  fi

  if python3 -I - "$apk" >"$TMP/native.log" 2>&1 <<'PY'
import sys
import zipfile

found = []
with zipfile.ZipFile(sys.argv[1]) as apk:
    for name in apk.namelist():
        if name.startswith('lib/') and name.endswith('.so'):
            data = apk.read(name)
            if b'io/flutter/util/' in data or b'io.flutter.util.' in data:
                found.append(name)
if found:
    sys.exit('named in ' + ', '.join(found))
PY
  then
    pass "$name native: no library names an io/flutter/util class"
  else
    fail "$name native: io/flutter/util $(tail -1 "$TMP/native.log") (restore the R8 keep rule)"
  fi
}

if [ "$osv_only" = 0 ]; then
  if [ -n "$want_version" ] && [ "$want_version" = "$brand_version" ] && [ "$want_code" = "$brand_code" ]; then
    pass "sources: pubspec.yaml and brand.dart say $want_version ($want_code)"
  else
    fail "sources: pubspec.yaml says $want_version ($want_code), brand.dart $brand_version ($brand_code)"
  fi
  check_apk "${apks[0]}" arm64-v8a
  if [ ${#apks[@]} -eq 2 ]; then
    check_apk "${apks[1]}" armeabi-v7a
  else
    skip "32-bit APK: not given"
  fi

  if [ -z "$check_json" ]; then
    skip "check.json: not given (--check <file>)"
  else
    while IFS= read -r line; do
      case "$line" in
        PASS*) pass "${line#PASS  }" ;;
        *) fail "${line#FAIL  }" ;;
      esac
    done < <(python3 -I - "$check_json" "$want_version" "${apks[0]}" "${apks[1]:-}" 2>&1 <<'PY'
import hashlib
import json
import os
import sys

path, version, arm64, arm32 = sys.argv[1:5]
BASE = 'https://github.com/orikami-dev/breeze/releases/download/'


def facts(apk):
    digest = hashlib.sha256()
    with open(apk, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            digest.update(block)
    return digest.hexdigest(), os.path.getsize(apk)


def report(ok, text):
    print(('PASS  ' if ok else 'FAIL  ') + 'check.json ' + text)


try:
    with open(path, encoding='utf-8') as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError('not an object')
except Exception as e:
    report(False, f'unreadable: {e}')
    sys.exit(0)

report(data.get('version') == version,
       f'version: {data.get("version")!r} (sources: {version})')

# The fields every published version reads (2.3.0 to 3.0.3): always the
# arm64 APK.
sha, size = facts(arm64) if os.path.isfile(arm64) else (None, None)
want_url = f'{BASE}v{version}/Breeze.apk'
old = (data.get('url'), data.get('sha256'), data.get('size'))
report(old == (want_url, sha, size),
       'url, sha256 and size are the arm64 APK\'s (what 2.3.0 to 3.0.3 read)'
       if old == (want_url, sha, size)
       else f'url/sha256/size {old} are not the arm64 APK\'s {(want_url, sha, size)}')
for gone in ('arm64url', 'arm64sha256'):
    if gone in data:
        report(False, f'{gone} must not be written any more (url is the arm64 APK)')

apks = data.get('apks')
expected = {'arm64-v8a': (want_url, sha, size)}
if arm32:
    sha32, size32 = facts(arm32) if os.path.isfile(arm32) else (None, None)
    expected['armeabi-v7a'] = (f'{BASE}v{version}/Breeze-armeabi-v7a.apk', sha32, size32)
if apks is None and not arm32:
    report(True, 'no "apks": one APK, as before 3.1')
elif not isinstance(apks, dict):
    report(False, f'"apks" is missing or not an object, with {len(expected)} APK(s) given')
else:
    for abi, want in expected.items():
        entry = apks.get(abi)
        got = (entry.get('url'), entry.get('sha256'), entry.get('size')) \
            if isinstance(entry, dict) else None
        report(got == want, f'apks[{abi}]' + ('' if got == want else f': {got}, expected {want}'))
    extra = sorted(set(apks) - set(expected))
    if extra:
        report(False, f'apks has {", ".join(extra)} with no APK given')
PY
    )
  fi
fi

# Dependency advisories (OSV).
OSV_URL="${OSV_URL:-https://api.osv.dev/v1/querybatch}"
if [ ! -f "$lock" ]; then
  fail "advisories: no $lock"
else
  python3 -I - queries "$lock" "$TMP/queries.json" "$TMP/packages.txt" <<'PY'
import json
import re
import sys

lock, out, names = sys.argv[2:5]
packages = []
name = source = version = None


def close():
    if name and source == 'hosted' and version:
        packages.append((name, version))


for line in open(lock, encoding='utf-8'):
    m = re.match(r'^  ([A-Za-z0-9_]+):\s*$', line)
    if m:
        close()
        name, source, version = m.group(1), None, None
        continue
    m = re.match(r'^    source: (\S+)', line)
    if m:
        source = m.group(1)
    m = re.match(r'^    version: "?([^"\s]+)"?', line)
    if m:
        version = m.group(1)
    if re.match(r'^\S', line) and not line.startswith('packages:'):
        close()
        name = None
close()
json.dump({'queries': [{'package': {'name': n, 'ecosystem': 'Pub'}, 'version': v}
                       for n, v in packages]}, open(out, 'w'))
open(names, 'w').write(''.join(f'{n} {v}\n' for n, v in packages))
PY
  count=$(wc -l <"$TMP/packages.txt" | tr -d ' ')
  answer="$TMP/answer.json"
  asked=1
  if [ -n "$osv_answer" ]; then
    cp "$osv_answer" "$answer" 2>/dev/null || asked=0
  elif ! curl -sS --fail --max-time 25 -A 'release-checks' \
    -H 'Content-Type: application/json' --data-binary "@$TMP/queries.json" \
    "$OSV_URL" -o "$answer" 2>"$TMP/curl.log"; then
    asked=0
  fi
  if [ "$count" = 0 ]; then
    fail "advisories: no hosted package read from $lock"
  elif [ "$asked" = 0 ]; then
    skip "advisories: non vérifié (hors ligne): $count packages of $lock not asked to OSV"
  else
    python3 -I - "$answer" "$TMP/packages.txt" "${OSV_ALLOW:-}" >"$TMP/osv.log" 2>&1 <<'PY'
import json
import sys

answer, names, allow = sys.argv[1:4]
allowed = {a.strip() for a in allow.split(',') if a.strip()}
packages = [line.split() for line in open(names, encoding='utf-8') if line.strip()]
try:
    results = json.load(open(answer, encoding='utf-8'))['results']
    if not isinstance(results, list) or len(results) != len(packages):
        raise ValueError(f'{len(results) if isinstance(results, list) else "no"} '
                         f'results for {len(packages)} packages')
except Exception as e:
    print(f'unreadable: {e}')
    sys.exit(3)
found = []
accepted = 0
for (name, version), result in zip(packages, results):
    vulns = (result or {}).get('vulns') or []
    ids = sorted({str(v.get('id')) for v in vulns if isinstance(v, dict) and v.get('id')})
    kept = [i for i in ids if i not in allowed]
    accepted += len(ids) - len(kept)
    if kept:
        found.append(f'{name} {version}: {", ".join(kept)}')
if found:
    print('; '.join(found))
    sys.exit(1)
print(f'{len(packages)} packages, none with a known advisory'
      + (f' ({accepted} accepted with OSV_ALLOW)' if accepted else ''))
PY
    case $? in
      0) pass "advisories: $(cat "$TMP/osv.log")" ;;
      3) skip "advisories: non vérifié (réponse illisible: $(tail -1 "$TMP/osv.log"))" ;;
      *) fail "advisories: $(cat "$TMP/osv.log") (https://osv.dev/vulnerability/<id>)" ;;
    esac
  fi
fi

if [ "$failed" = 0 ]; then
  echo "OK: nothing failed"
else
  echo "FAILED: see the FAIL lines above"
fi
exit "$failed"

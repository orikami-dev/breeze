#!/usr/bin/env bash
# Breeze 2.3 (léger): size breakdown of the release APK, and a budget so a
# new version cannot grow silently. Measures an APK already built with
#   flutter build apk --release --flavor github --target-platform android-arm64
#   flutter build apk --release --flavor github --target-platform android-arm
#
#   scripts/apk_size.sh                 # build/app/outputs/flutter-apk/app-github-release.apk
#   scripts/apk_size.sh path/to.apk     # another APK
#   scripts/apk_size.sh path/to.apk armeabi-v7a   # and it must be that ABI's
#   BUDGET_MB=19 scripts/apk_size.sh    # another budget
#
# Breeze 3.1: two APKs, one per ABI (never a universal one). The ABI is read
# from the APK (its lib/<abi>/ folders) and each has its own budget; a second
# argument (arm64-v8a or armeabi-v7a) says which one the file must be.
#
# Fails (exit 1) when the APK is over its budget, ships native libraries for
# more than one ABI or for another than arm64-v8a / armeabi-v7a, or is not
# the ABI asked for. Raise a budget only on purpose, after measuring what the
# new weight buys (see "What keeps Breeze light" in ONGAKU.md).
set -euo pipefail

APK="${1:-build/app/outputs/flutter-apk/app-github-release.apk}"
WANT_ABI="${2:-}"
# arm64: 3.0.3 is 15.67 MB (15 673 290 bytes) + about 1.3 MB of headroom.
BUDGET_ARM64_MB=17.0
# 32-bit ARM: the first build (3.1 work, 2026-12-19) is 15.74 MB (15 742 200
# bytes), 0.19 MB more than the arm64 one built the same day: same budget.
BUDGET_ARM32_MB=17.0

if [[ ! -f "$APK" ]]; then
  echo "No APK at $APK: build it first (see the top of this script)." >&2
  exit 2
fi
case "$WANT_ABI" in
  ""|arm64-v8a|armeabi-v7a) ;;
  *) echo "Unknown ABI '$WANT_ABI' (arm64-v8a or armeabi-v7a)." >&2; exit 2 ;;
esac

python3 -I - "$APK" "$WANT_ABI" "${BUDGET_MB:-}" "$BUDGET_ARM64_MB" "$BUDGET_ARM32_MB" <<'PY'
import os
import sys
import zipfile

apk, want_abi, budget_env = sys.argv[1], sys.argv[2], sys.argv[3]
budgets = {'arm64-v8a': float(sys.argv[4]), 'armeabi-v7a': float(sys.argv[5])}
size = os.path.getsize(apk)
entries = zipfile.ZipFile(apk).infolist()
# The ABIs this APK holds native code for: exactly one is expected.
abis = sorted({e.filename.split('/')[1] for e in entries
               if e.filename.startswith('lib/') and e.filename.endswith('.so')})
abi = abis[0] if len(abis) == 1 else None
budget_mb = float(budget_env) if budget_env else budgets.get(abi, budgets['arm64-v8a'])


def category(name):
    if name.startswith('lib/'):
        return 'native libraries (lib/)'
    if name.startswith('assets/flutter_assets/assets/sounds/'):
        return 'Flutter assets: sounds'
    if name.startswith('assets/flutter_assets/assets/fonts/') or name.endswith(('.ttf', '.otf')):
        return 'Flutter assets: fonts'
    if name.startswith('assets/flutter_assets/assets/'):
        return 'Flutter assets: images and other'
    if name.startswith('assets/'):
        return 'Flutter assets: packages, NOTICES, shaders'
    if name.startswith('res/'):
        return 'Android resources (res/)'
    if name.endswith('.dex'):
        return 'code (classes*.dex)'
    if name == 'resources.arsc':
        return 'resource table (resources.arsc)'
    return 'other (manifest, signature, kotlin)'


cats = {}
for e in entries:
    c = cats.setdefault(category(e.filename), [0, 0, 0])
    c[0] += e.compress_size
    c[1] += e.file_size
    c[2] += 1

mb = 1_000_000
print(f'{apk}: {", ".join(abis) or "no native code"}, '
      f'{size / mb:.2f} MB ({size} bytes), budget {budget_mb:.2f} MB\n')
print(f'{"category":44s} {"in APK":>9s} {"unpacked":>9s} files')
for name, (stored, raw, n) in sorted(cats.items(), key=lambda kv: -kv[1][0]):
    print(f'{name:44s} {stored / mb:8.2f}M {raw / mb:8.2f}M {n:5d}')

print('\nlargest entries (in APK):')
for e in sorted(entries, key=lambda e: -e.compress_size)[:30]:
    how = 'stored' if e.compress_type == zipfile.ZIP_STORED else 'deflated'
    print(f'  {e.compress_size / 1024:8.0f} KB  {how:8s} {e.filename}')

# Installed size: compressed native libraries (useLegacyPackaging = true)
# are extracted on install; stored ones are used from the APK.
libs = [e for e in entries if e.filename.startswith('lib/') and e.filename.endswith('.so')]
extracted = sum(e.file_size for e in libs if e.compress_type != zipfile.ZIP_STORED)
print(f'\non the phone: about {(size + extracted) / mb:.1f} MB '
      f'(APK + {extracted / mb:.1f} MB of extracted native libraries, '
      'before ART\'s compiled code and the app\'s data)')

errors = []
if abi not in budgets:
    errors.append(f'native libraries for {", ".join(abis) or "no ABI"} '
                  '(one ABI per APK: arm64-v8a or armeabi-v7a)')
elif want_abi and abi != want_abi:
    errors.append(f'this is the {abi} APK, not the {want_abi} one')
if size > budget_mb * mb:
    errors.append(f'{size / mb:.2f} MB is over the {budget_mb:.2f} MB budget')
if errors:
    print('\nFAIL: ' + '; '.join(errors))
    sys.exit(1)
print(f'\nOK: {(budget_mb * mb - size) / mb:.2f} MB under budget')
PY

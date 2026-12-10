#!/usr/bin/env bash
# Breeze 2.3 (léger): size breakdown of the release APK, and a budget so a
# new version cannot grow silently. Measures an APK already built with
#   flutter build apk --release --flavor github --target-platform android-arm64
#
#   scripts/apk_size.sh                 # build/app/outputs/flutter-apk/app-github-release.apk
#   scripts/apk_size.sh path/to.apk     # another APK
#   BUDGET_MB=19 scripts/apk_size.sh    # another budget
#
# Fails (exit 1) when the APK is over the budget or ships native libraries
# for another ABI than arm64-v8a. Raise the budget only on purpose, after
# measuring what the new weight buys (see "What keeps Breeze light" in
# ONGAKU.md).
set -euo pipefail

APK="${1:-build/app/outputs/flutter-apk/app-github-release.apk}"
# 2.3: 17.4 MB (17 422 884 bytes) + about 1 MB of headroom.
BUDGET_MB="${BUDGET_MB:-18.5}"

if [[ ! -f "$APK" ]]; then
  echo "No APK at $APK: build it first (see the top of this script)." >&2
  exit 2
fi

python3 -I - "$APK" "$BUDGET_MB" <<'PY'
import os
import sys
import zipfile

apk, budget_mb = sys.argv[1], float(sys.argv[2])
size = os.path.getsize(apk)
entries = zipfile.ZipFile(apk).infolist()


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
print(f'{apk}: {size / mb:.2f} MB ({size} bytes), budget {budget_mb:.2f} MB\n')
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
abis = sorted({e.filename.split('/')[1] for e in libs})
if abis and abis != ['arm64-v8a']:
    errors.append(f'native libraries for {", ".join(abis)} (only arm64-v8a expected)')
if size > budget_mb * mb:
    errors.append(f'{size / mb:.2f} MB is over the {budget_mb:.2f} MB budget')
if errors:
    print('\nFAIL: ' + '; '.join(errors))
    sys.exit(1)
print(f'\nOK: {(budget_mb * mb - size) / mb:.2f} MB under budget')
PY

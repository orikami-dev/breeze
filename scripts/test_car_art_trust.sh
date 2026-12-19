#!/usr/bin/env bash
# Breeze 3.0.3: tests of who the artwork provider serves (CarArtTrust.kt:
# a trusted name is not enough) on a plain JVM. Breeze 3.1: and of the
# small covers of the car's lists (CarArtSize.kt).
#
#   scripts/test_car_art_trust.sh
#
# The plugin (packages/ongaku_android) has no JUnit setup, and none is
# fetched: this compiles CarArtTrust.kt (no android.* import) and
# CarArtTrustTest.kt (a main with checks) with the Kotlin compiler Gradle
# already downloaded for the app build, then runs them. Needs one Android
# build to have run on this machine (the compiler is in ~/.gradle).
set -euo pipefail

cd "$(dirname "$0")/.."
SRC=packages/ongaku_android/android/src
CACHE="${GRADLE_USER_HOME:-$HOME/.gradle}/caches/modules-2/files-2.1"

jar() { # group, file pattern: the newest match
  find "$CACHE/$1" -name "$2" ! -name '*-sources.jar' 2>/dev/null | sort -V | tail -1
}

COMPILER="$(jar org.jetbrains.kotlin/kotlin-compiler-embeddable 'kotlin-compiler-embeddable-*.jar')"
if [[ -z "$COMPILER" ]]; then
  echo "No Kotlin compiler in $CACHE: build the app once (flutter build apk)." >&2
  exit 2
fi
VERSION="$(basename "$COMPILER" .jar)"
VERSION="${VERSION#kotlin-compiler-embeddable-}"
STDLIB="$(jar org.jetbrains.kotlin/kotlin-stdlib "kotlin-stdlib-$VERSION.jar")"
CLASSPATH="$COMPILER:$STDLIB"
for dep in \
  "org.jetbrains.kotlin/kotlin-script-runtime kotlin-script-runtime-$VERSION.jar" \
  "org.jetbrains.kotlin/kotlin-daemon-embeddable kotlin-daemon-embeddable-$VERSION.jar" \
  "org.jetbrains.kotlin/kotlin-reflect kotlin-reflect-*.jar" \
  "org.jetbrains.kotlinx kotlinx-coroutines-core-jvm-*.jar" \
  "org.jetbrains annotations-*.jar"; do
  # shellcheck disable=SC2086
  found="$(jar $dep)"
  [[ -n "$found" ]] && CLASSPATH="$CLASSPATH:$found"
done

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

java -cp "$CLASSPATH" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
  -no-stdlib -no-reflect -cp "$STDLIB" -d "$OUT" \
  "$SRC/main/kotlin/dev/orikami/breeze/platform/CarArtTrust.kt" \
  "$SRC/main/kotlin/dev/orikami/breeze/platform/CarArtSize.kt" \
  "$SRC/test/kotlin/dev/orikami/breeze/platform/CarArtTrustTest.kt" \
  "$SRC/test/kotlin/dev/orikami/breeze/platform/CarArtSizeTest.kt" \
  2> >(grep -v '^Picked up ' >&2)

java -cp "$OUT:$STDLIB" dev.orikami.breeze.platform.CarArtTrustTestKt \
  2> >(grep -v '^Picked up ' >&2)

#!/usr/bin/env bash
# Checks a release APK before it is published (Trello #18):
#   - signed, and not with the Android debug key;
#   - versionCode / versionName match what CI asked for.
#
# Usage: tool/ci/verify_release_apk.sh <apk> <versionCode> <versionName>
set -euo pipefail

apk="$1"
expected_code="$2"
expected_name="$3"

sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -z "$sdk" ]; then
  echo "::error::ANDROID_HOME nenustatytas, negaliu rasti build-tools"
  exit 1
fi
build_tools="$(ls -d "$sdk"/build-tools/* | sort -V | tail -n 1)"

echo "APK: $apk"
echo "build-tools: $build_tools"

certs="$("$build_tools/apksigner" verify --print-certs "$apk")"
echo "$certs"
if echo "$certs" | grep -q "CN=Android Debug"; then
  echo "::error title=APK pasirašytas debug raktu::Release APK turi būti pasirašytas keystore iš GitHub secrets, kitaip įdiegtos versijos nebus galima atnaujinti."
  exit 1
fi

badging="$("$build_tools/aapt2" dump badging "$apk" | head -n 1)"
echo "$badging"
actual_code="$(echo "$badging" | sed -nE "s/.*versionCode='([^']*)'.*/\1/p")"
actual_name="$(echo "$badging" | sed -nE "s/.*versionName='([^']*)'.*/\1/p")"

if [ "$actual_code" != "$expected_code" ] || [ "$actual_name" != "$expected_name" ]; then
  echo "::error title=Neteisinga versija::Tikėtasi $expected_name ($expected_code), APK turi $actual_name ($actual_code)"
  exit 1
fi

echo "OK: $actual_name ($actual_code), pasirašyta release raktu"

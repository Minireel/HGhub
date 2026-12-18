#!/usr/bin/env bash
# Signed non-debug Android NSH preview. Never consumes a Tauri key or ID.
set -euo pipefail
umask 077
here="$(cd -- "$(dirname -- "$0")" && pwd)"
cd "$here"
sdk="$(realpath -- "${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Set ANDROID_HOME to SDK with APIs/build-tools 35}}")"
export ANDROID_HOME="$sdk" ANDROID_SDK_ROOT="$sdk"
: "${HG_NSH_ANDROID_AAR:?Set path to production NSH v0.10.0 nsh.aar}"
: "${HG_NSH_JNI_DIR:?Build Android HPP libraries through native/build-libs.sh}"
export HG_NSH_ANDROID_AAR="$(realpath -- "$HG_NSH_ANDROID_AAR")" HG_NSH_JNI_DIR="$(realpath -- "$HG_NSH_JNI_DIR")"
: "${HG_ANDROID_RELEASE_KEY:?Private persistent app signing keystore required}"
: "${HG_ANDROID_RELEASE_PASSWORD_FILE:?Private password file required}"
alias="${HG_ANDROID_RELEASE_ALIAS:-hghub-nsh-preview}"
if [[ "$#" -lt 1 ]]; then echo "Usage: $0 output-dir [arm64-v8a armeabi-v7a x86_64]"; exit 2; fi
out="$(realpath -m -- "$1")"; shift
if [[ "$#" -eq 0 ]]; then set -- arm64-v8a armeabi-v7a x86_64; fi
[[ ! -e "$out" ]] || { echo 'Choose a fresh output path'; exit 2; }
abiflag="$(IFS=,;echo "$*")"
temp="$(mktemp -d)"
trap 'rm -rf -- "$temp"' EXIT
export HG_ANDROID_ASSETS="$temp/assets"
python3 -B build-ui.py "$HG_ANDROID_ASSETS/nsh"
gradle -Dorg.gradle.internal.instrumentation.agent=false --no-daemon --console=plain \
  -PhgAbis="$abiflag" :app:assembleRelease
mkdir -m700 "$out"
for abi in universal "$@"; do
  case "$abi" in universal|arm64-v8a|armeabi-v7a|x86_64) ;; *) exit 2;; esac
  apk="app/build/outputs/apk/release/app-$abi-release-unsigned.apk"
  test -s "$apk"
  aligned="$temp/aligned-$abi.apk"
  signed="$out/HGhub-NSH-Android-0.1.3-Preview-$abi.apk"
  "$sdk/build-tools/35.0.0/zipalign" -P 16 -f 4 "$apk" "$aligned"
  "$sdk/build-tools/35.0.0/apksigner" sign --ks "$HG_ANDROID_RELEASE_KEY" \
    --ks-key-alias "$alias" --ks-pass "file:$HG_ANDROID_RELEASE_PASSWORD_FILE" \
    --out "$signed" "$aligned"
  "$sdk/build-tools/35.0.0/apksigner" verify --verbose --print-certs "$signed"
  "$sdk/build-tools/35.0.0/zipalign" -c -P 16 4 "$signed"
  python3 -B verify-apk.py "$signed" "$abi" "$sdk/build-tools/35.0.0/aapt2" "$abiflag"
done

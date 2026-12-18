#!/usr/bin/env bash
# Build only the isolated preview JNI library; leave Tauri package outputs untouched.
set -euo pipefail
here="$(cd -- "$(dirname -- "$0")" && pwd)"
root="$(cd -- "$here/.." && pwd)"
ndk="${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to official Android NDK r28c}"
out="${HG_NSH_JNI_DIR:-$root/.build/jniLibs}"
host="${HG_NSH_NDK_HOST:-linux-x86_64}"
toolchain="$ndk/toolchains/llvm/prebuilt/$host"
if [ "$#" -eq 0 ]; then set -- arm64-v8a armeabi-v7a x86_64; fi
mkdir -p "$out"

for abi in "$@"; do
    case "$abi" in
        arm64-v8a) target=aarch64-linux-android; clang=aarch64-linux-android ;;
        armeabi-v7a) target=armv7-linux-androideabi; clang=armv7a-linux-androideabi ;;
        x86_64) target=x86_64-linux-android; clang=x86_64-linux-android ;;
        *) echo "Unsupported Android ABI: $abi" >&2; exit 2 ;;
    esac
    lower="${target//-/_}"
    upper="$(printf '%s' "$lower" | tr '[:lower:]' '[:upper:]')"
    export "CARGO_TARGET_${upper}_LINKER=$toolchain/bin/${clang}26-clang"
    export "CC_${lower}=$toolchain/bin/${clang}26-clang"
    export "AR_${lower}=$toolchain/bin/llvm-ar"
    export "BINDGEN_EXTRA_CLANG_ARGS_${lower}=--sysroot=$toolchain/sysroot -D__ANDROID_API__=26"
    export LIBCLANG_PATH="$toolchain/lib"
    export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$root/.build/target}"
    cargo build --locked --release --manifest-path "$here/Cargo.toml" --target "$target"
    mkdir -p "$out/$abi"
    install -m755 "$CARGO_TARGET_DIR/$target/release/libhghub_nsh_android.so" "$out/$abi/libhghub_nsh_android.so"
done

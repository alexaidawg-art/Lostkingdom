#!/usr/bin/env bash
set -euo pipefail
mode="${1:-linux}"
work="${2:-${PWD}/native/.work}"
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$work" "$root/addons/kingdom_llama" "$root/models"
work="$(cd "$work" && pwd)"
if [[ ! -d "$work/godot-cpp/.git" ]]; then
  git clone --depth 1 --branch godot-4.4.1-stable https://github.com/godotengine/godot-cpp.git "$work/godot-cpp"
fi
if [[ ! -d "$work/llama.cpp/.git" ]]; then
  git clone --depth 1 --branch b5672 https://github.com/ggml-org/llama.cpp.git "$work/llama.cpp"
fi
args=()
case "$mode" in
  linux)
    suffix=linux.x86_64
    ;;
  android)
    suffix=android.arm64
    ndk="${ANDROID_NDK_HOME:-$(find "${ANDROID_HOME:?}/ndk" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)}"
    test -f "$ndk/build/cmake/android.toolchain.cmake"
    args+=("-DCMAKE_TOOLCHAIN_FILE=$ndk/build/cmake/android.toolchain.cmake" "-DANDROID_ABI=arm64-v8a" "-DANDROID_PLATFORM=android-24" "-DANDROID_STL=c++_static" "-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON" "-DGGML_CPU_ARM_ARCH=armv8-a")
    ;;
  *) echo "Usage: bash native/build.sh linux|android [workdir]" >&2; exit 2;;
esac
cmake -S "$root/native" -B "$work/build-$mode" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  "-DGODOT_CPP_DIR=$work/godot-cpp" "-DLLAMA_DIR=$work/llama.cpp" "${args[@]}"
cmake --build "$work/build-$mode" --target kingdom_llama --parallel "${BUILD_JOBS:-4}"
cp "$work/build-$mode/libkingdom_llama.so" "$root/addons/kingdom_llama/libkingdom_llama.$suffix.so"
cp "$root/native/kingdom_llama.gdextension.in" "$root/addons/kingdom_llama/kingdom_llama.gdextension"
cp "$work/llama.cpp/LICENSE" "$root/models/llama.cpp-license.txt"
cp "$work/godot-cpp/LICENSE.md" "$root/models/godot-cpp-license.txt"
model="$root/models/SmolLM2-135M-Instruct-Q4_K_M.gguf"
hash=2e8040ceae7815abe0dcb3540b9995eaa1fa0d2ca9e797d0a635ae4433c68c2d
if [[ ! -f "$model" ]]; then
  curl -fL --retry 3 'https://huggingface.co/bartowski/SmolLM2-135M-Instruct-GGUF/resolve/c6f2d396a5faa22c9722908d47e8da81a5d8cebc/SmolLM2-135M-Instruct-Q4_K_M.gguf' -o "$model.tmp"
  echo "$hash  $model.tmp" | sha256sum -c -
  mv "$model.tmp" "$model"
fi
echo "$hash  $model" | sha256sum -c -

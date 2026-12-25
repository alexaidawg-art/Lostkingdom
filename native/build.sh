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
nm=nm
case "$mode" in
  linux)
    suffix=linux.x86_64
    ;;
  android)
    suffix=android.arm64
    ndk="${ANDROID_NDK_HOME:-$(find "${ANDROID_HOME:?}/ndk" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)}"
    test -f "$ndk/build/cmake/android.toolchain.cmake"
    args+=("-DCMAKE_TOOLCHAIN_FILE=$ndk/build/cmake/android.toolchain.cmake" "-DANDROID_ABI=arm64-v8a" "-DANDROID_PLATFORM=android-24" "-DANDROID_STL=c++_static" "-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON" "-DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod")
    # Phones without the dot-product instructions are detected at run time and keep the embedded model.
    nm="$(find "$ndk/toolchains/llvm/prebuilt" -name llvm-nm | head -n 1)"
    ;;
  *) echo "Usage: bash native/build.sh linux|android [workdir]" >&2; exit 2;;
esac
cmake -S "$root/native" -B "$work/build-$mode" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  "-DGODOT_CPP_DIR=$work/godot-cpp" "-DLLAMA_DIR=$work/llama.cpp" "${args[@]}"
cmake --build "$work/build-$mode" --target kingdom_llama --parallel "${BUILD_JOBS:-4}"
# Fail if the portable kernels were linked instead of the optimized ones.
address() { "$nm" -D "$work/build-$mode/libkingdom_llama.so" | awk -v name="$1" '$3==name {print $1}'; }
for kernel in ggml_vec_dot_q4_K_q8_K ggml_vec_dot_q6_K_q8_K; do
  fast="$(address "$kernel")"
  slow="$(address "${kernel}_generic")"
  if [[ -z "$fast" || "$fast" == "$slow" ]]; then
    echo "Optimized $kernel is not linked" >&2
    exit 1
  fi
done
echo "Optimized CPU kernels linked ($mode)."
cp "$work/build-$mode/libkingdom_llama.so" "$root/addons/kingdom_llama/libkingdom_llama.$suffix.so"
cp "$root/native/kingdom_llama.gdextension.in" "$root/addons/kingdom_llama/kingdom_llama.gdextension"
cp "$work/llama.cpp/LICENSE" "$root/models/llama.cpp-license.txt"
cp "$work/godot-cpp/LICENSE.md" "$root/models/godot-cpp-license.txt"
model="$root/models/Qwen_Qwen3-0.6B-Q4_K_M.gguf"
hash=9acfc1e001311f34b4252001b626f2e466d592a42065f66571bff3790d4e1b14
if [[ ! -f "$model" ]]; then
  curl -fL --retry 3 'https://huggingface.co/bartowski/Qwen_Qwen3-0.6B-GGUF/resolve/7bcae0bc7b0606f1e948f8cdb31b98a2c10635db/Qwen_Qwen3-0.6B-Q4_K_M.gguf' -o "$model.tmp"
  echo "$hash  $model.tmp" | sha256sum -c -
  mv "$model.tmp" "$model"
fi
echo "$hash  $model" | sha256sum -c -

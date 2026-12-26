# On-device LLM edition (v0.4)

The ARM64 Android **LLM edition** builds a native Godot GDExtension linked to llama.cpp, and bundles the pinned 484 MB Qwen3-0.6B Q4_K_M GGUF. It requires no external model server, API key, or internet access after installation.

- All 18 villagers share **one** model and context; personal names, roles, reserves, food, money, recent memories, location and the traveler message are provided per request. Context resets between requests.
- Model extraction and generation run on a single worker thread. The checked model is extracted to app-private storage so llama.cpp can memory-map it. Allow at least 1 GB of free storage beyond the APK; actual RAM use and speed depend on the phone.
- On a normal gameplay interval (~18 seconds), a round-robin NPC is offered an LLM turn. Ask a villager a question to request a reply when the worker is idle. In v0.3, the scheduler prioritizes nearby heard speech and player questions; questions become local world bubbles. The simulation runs its faster neural model between native turns, and while any inference is pending. World time pauses while a menu is open.
- Grammar-constrained output is a legal action and a short English line. Proposed actions expire, and are validated again by the simulation on its regular decision turn; the LLM cannot mint food, create items, bypass danger, or eliminate metabolic constraints. The grammar requires a single short sentence of at most twelve words; the fixed example has been removed. The Qwen3 chat template explicitly supplies an empty thinking block, so reasoning tokens are not generated. Exact question echoes are rejected and use the normal dialogue fallback. Answers may still be inaccurate or repetitive.
- **GGUF: NATIVE** means enabled but not loaded yet, **THINKING** means busy, **READY** means a native response completed, and **OFF** uses the built-in neural network. The first request takes longer because it unpacks and checks the model. **RETRYING** means the last reply failed: background requests pause for 5 seconds, doubling up to 5 minutes, while your own questions still go through. Only an unusable runtime or model file switches GGUF off until manually re-enabled.
- This experimental debug package uses a separate Android app ID so it can coexist with v0.2 and v0.3 and preserve their saves. Saves are separate.

## Build and test

From the project directory on a Linux x86-64 machine with CMake, Ninja, Git, curl, a C++ compiler and optionally an Android NDK:

```sh
bash native/build.sh linux
# Android arm64: configure ANDROID_HOME or ANDROID_NDK_HOME first.
bash native/build.sh android
godot --headless --editor --path . --import --quit
godot --headless --path . --script tests/native_llm.gd
```

The GitHub Actions workflow builds both libraries, downloads and SHA-256 checks the pinned model, executes real GGUF inference for distinct NPCs on Linux, and verifies the signed Android APK contains the model and the ARM64 native library. The Linux test is not a handset performance test. Hardware compatibility and responsiveness require testing on the target Android phone.

Weights and compiled runtime files are **generated build artifacts**, not checked in as large Git blobs. Model: [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B); [GGUF Q4_K_M](https://huggingface.co/bartowski/Qwen_Qwen3-0.6B-GGUF), revision 7bcae0bc7b0606f1e948f8cdb31b98a2c10635db. The native code pins llama.cpp b5672 and godot-cpp godot-4.4.1-stable. Licenses and notices are packaged with the model.

## Source-only alternative

Without the generated native runtime or model the project still runs using its tiny neural model. You can opt in to the original same-device loopback llama-server on port 8080 (run a compatible server yourself). The HTTP protocol is tested against a mock server; it is not required for the LLM APK. Loopback does not connect to an external cloud service.

## Upgrade benchmark

One Qwen3 model and one 768-token context are shared, with a 512-token prompt cap and 112-token generation cap. The context is cleared per request; no per-NPC KV cache is retained. The simulation continues while the worker runs. The Qwen debug APK has a new app ID and separate save; v0.3 remains a lightweight comparison build. SmolLM2-360M is a candidate for a future separate low-memory profile, not bundled here. Phone performance, semantic accuracy, battery, and peak memory are not established by desktop CI.

## Speed and dialogue checks (v0.4.1)

- **Optimized kernels:** v0.4.0 and earlier statically linked ggml's portable CPU kernels by accident, because they are weak symbols that a static link keeps in preference to the optimized ones. Reading the prompt took most of a 33-37 second reply. `native/CMakeLists.txt` now links all of ggml-cpu, and `native/build.sh` fails if the portable kernels are selected again.
- **Android processors:** the ARM build uses dot-product instructions (`armv8.2-a+dotprod`, most phones since about 2018). The library checks for them before loading the model; an older phone keeps the embedded model instead of crashing.
- **Prompt reuse:** the unchanged system instructions stay in the KV cache between requests, and only the rest is read again.
- **Choosing words:** the grammar checks the 256 most likely tokens first, and the whole vocabulary only if none is legal.
- **Timings:** the journal shows the last reply's total, reading and writing time. Use these for phone measurements.
- **Dialogue test:** `tests/dialogue_eval.gd` asks the real model 20 questions covering identity, needs, memory, attribution, unknown facts, impossible actions and prompt injection. Its relevance score is a keyword check for comparing versions, not proof of understanding.

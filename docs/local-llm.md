# Optional local model (Android or desktop)

By default the in-game tiny neural model works entirely offline. It is trained on original synthetic NPC states and short text, not a general-purpose LLM. For richer language and decisions, the game optionally supports a GGUF model that you run yourself on **the same device**.

1. Choose a small instruction-tuned GGUF model compatible with llama.cpp, preferably a quantized model suitable for your available memory. The model's license governs its use and redistribution; weights are not included in the repository.
2. Install a trusted Termux release (Android) or build llama.cpp on desktop. Follow the upstream [Android guide](https://github.com/ggml-org/llama.cpp/blob/master/docs/android.md) and [server guide](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md).
3. Example build on Termux (verify current dependencies in the upstream guide):

```sh
pkg install git cmake clang make libandroid-spawn
git clone https://github.com/ggml-org/llama.cpp
cd llama.cpp
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release -t llama-server -j2
```

4. With your downloaded model stored in Termux, start the server bound to loopback:

```sh
./build/bin/llama-server -m /path/to/your-model.gguf -c 1024 --host 127.0.0.1 --port 8080 -t 2
```

5. Leave the server running and return to Lost Kingdom. In the journal or an NPC's conversation, tap **GGUF: OFF** to opt in.
6. Ask a villager a question. Approximately every 18 seconds the game also offers one resident a decision turn using the same endpoint. Responses must be a JSON action and a short line.

All requests stay on 127.0.0.1. No API key or internet service is used by the game. The server may need storage access to the model and adequate memory; Android may suspend Termux in the background. Start with a small context and monitor speed/temperature. The server interface is implemented and its parser and live loopback HTTP transport are automated-tested against a fake response server; live GGUF inference and Android interoperability are not yet verified. If a request fails, the game disables GGUF and continues with the embedded model.

The eventual native integration target is a Godot Android plugin linked to llama.cpp in-process; this milestone avoids claiming that the separate server is bundled.

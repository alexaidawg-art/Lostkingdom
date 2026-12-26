# Lost Kingdom

> These NPCs in this game are built different. They seem to have a mind of their own. — Alex

An original Android-first top-down RPG and autonomous-village experiment, built with Godot 4 and GDScript.

![World map](docs/world-map.svg)

## Play the prototype

**Godot:** open `project.godot` and press Run (F6/F5 from the editor; use F5 to run the project). The project has no required external libraries or model downloads.

**Android:** open [Actions](https://github.com/alexaidawg-art/Lostkingdom/actions), select a successful **Test and build Android** run, download `LostKingdom-Qwen3-Android-debug`, extract the ZIP, and install the APK on an ARM64 Android phone. The artifact is a debug build, not a Play Store release. The native edition has a separate debug app ID and save from v0.1; real handset compatibility still needs verification. A project ZIP is importable in the Godot Android editor without the APK.

| Action | Desktop | Phone |
|---|---|---|
| Move | WASD / arrows; hold Shift to sprint | Drag the on-screen joystick |
| Sword | Space | Attack |
| Interact / inspect | E | Talk (near a person, market or castle gate) |
| Speak to whoever can hear | T | Speak; pick Whisper, Talk or Shout, then Say |
| Heal | R | Heal (draught; inn costs 3 gold if out of draughts) |
| World map | M | Map |
| World journal | J | Journal |
| Save | F5 | Save (also autosaves every 30 seconds) |

**Quest:** recover three Crown Shards in Wraithwood, Hollowstone Ruins and Gravefen. This removes Lord Veyr's protection at Blackspire. Defeat him, then keep exploring and witnessing the villagers' lives.

At a village's central well, open the market to buy rations or healing draughts. To aid a hungry resident, speak with them and select **Give ration**. A fallen NPC stays dead in the save. The previous save is kept as a backup, and a save that cannot be read is set aside rather than overwritten.

## The living world

- Six villages with 18 named residents, two castles, three relic sites, roaming monsters, and a day/night clock with visible dusk and night.
- Each resident has independent food, metabolic energy, vitality, fatigue, money, goods, a destination, social preference, travel preference, relationship scores and twenty recent memories.
- Food is consumed, purchased from finite market inventories at scarcity-driven prices, or produced through a chain of farmers (wheat), wanderers (flour) and bakers (bread). Periodic crop blights and spoilage create local food shortages; desperate residents may seek stocked neighboring villages. Long travel and work burn more energy than rest. Zero energy damages vitality; zero vitality causes persistent death. These are fictional game mechanics.
- A staggered scheduler advances one resident's cognition every 0.65 game seconds. World time pauses when a menu is open or the application is not running.
- An original tiny **11,548-parameter quantized autoregressive neural language model** chooses among seven bounded actions and generates short state-conditioned sentences. It does not understand arbitrary conversation. The weights are bundled in `models/village_mind.json`, and inference is entirely inside GDScript.
- **Native GGUF LLM edition:** one shared Qwen3-0.6B Q4_K_M model with llama.cpp, enabled by default when packaged. Each villager supplies their own state and memories, and a worker thread generates a constrained action and short conversational response. Native model turns are staggered; the tiny GDScript model remains available for all other decisions. The simulation authoritatively validates action proposals and consumes them on normal turns. Source-only builds can optionally use a same-device loopback server. See [local model setup](docs/local-llm.md).

## v0.3 communication experiment

Speech is a physical world event. Players and villagers use the same 2/6/12-tile whisper/talk/shout ranges (one tile is 24 world units). Walls and trees attenuate sound. Bubbles display for three gameplay seconds, at most twelve words; only living villagers in earshot at emission receive a memory. NPCs can respond to or relay local speech, with cooldowns and bounded chain depth. The LLM sees its own role/needs, nearby people, actual heard words and attributed memories, not global dialogue. Player utterances take priority at the next available inference slot. Existing v1 save schema is supported; active bubbles and hearing inboxes are ephemeral.

The v0.3 debug APK uses a separate package ID to coexist with the v0.2 debug app without deleting either save. It is not an in-place upgrade. See [living-world roadmap](docs/living-world-roadmap.md).

## v0.4 model experiment

Qwen3 runs locally with a pinned 484 MB GGUF, non-thinking template, one shared bounded context and grammar-constrained actions. The separate v0.4 package can coexist with v0.3 for comparison. No second model is loaded; the embedded tiny model handles fallback and other NPC turns. Model latency, RAM use and semantic quality require handset benchmarking.

## Validation

```sh
godot --headless --editor --path . --import --quit
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . --script tests/smoke.gd -- --test
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . --script tests/regression.gd -- --test
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . --script tests/longrun.gd -- --test --seed=1
```

`regression.gd` covers navigation, legitimate starvation, LLM failure recovery and damaged saves. `longrun.gd` simulates 30 days at 60 steps per second; villagers may die, but not with food in reach or while stuck.

Tests cover the model, constrained action proposals, NPC metabolic death and aid, multi-day simulation, menus, combat quest progression, and save restoration. See [benchmark and design notes](docs/benchmark.md).

To reproduce model training (Python with NumPy installed):

```sh
OPENBLAS_NUM_THREADS=1 python tools/train_model.py
```

## First milestone limitations

This is a playable, headless-tested prototype rather than a finished commercial game. The artwork is original procedural 2D illustration, and the quest loop is single-player. Buildings are exterior-only. There is no automatic world simulation when the game is closed, no multiplayer, voice, or direct agent control yet. Graphics and touch ergonomics need an actual device run; Android CI is intended to produce a test APK.

# Milestone 0.1 — living world test

## Model
- Original synthetic data: 3,200 training contexts, 400 held-out contexts.
- A conditional two-token autoregressive neural MLP, tanh activation, 48 hidden units and int8-quantized matrix weights.
- 11,548 learned parameters, approximately 17 KB JSON artifact.
- Held-out action-label accuracy of 100% after int8 quantization; next-token held-out accuracy approximately 93.9% before quantization. These are synthetic in-distribution checks, **not** measures of human-like intelligence or general conversation.
- Action choices always pass game-side eligibility checks. NPC agency is bounded by seven supported actions; the model cannot execute code or invent inventory.

## First local headless run
Godot 4.8 stable, Linux build environment. 55 assertions passed, zero failed, plus a live mock-server HTTP protocol test.
A 2,000-tick simulation represented about 4 in-game days and produced 1,965 decisions. All 18 villagers survived this ordinary scenario, including a localized crop blight; separate tests deliberately depleted energy and verified irreversible starvation death and aid. Mean embedded action inference was approximately 0.31 ms on the build machine; actual Android performance not measured. Wall time around 715 ms for the accelerated simulation.

## Follow-up benchmarks
Measure frame time, memory, inference latency, food distribution and deaths in controlled scenarios: plentiful food, failing harvest, interrupted travel, and severe market depletion. The actual loopback connection was tested against an original mock HTTP server; test GGUF inference with a representative mobile model next. Test sight, pathfinding, social memory, visitor interactions and physical devices separately.

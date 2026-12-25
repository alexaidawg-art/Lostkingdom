# Lost Kingdom — living-world roadmap

The design goal is an original open-world social RPG where the player is a participant, not the center of the simulation. This blueprint is a staged roadmap, not a claim that all systems are implemented.

## v0.3A: Local communication (this PR)
- A shared speech-event bus, 2/6/12 tile ranges, wall and tree attenuation, three-game-second bubbles, and a twelve-word budget.
- Only actual listeners receive attributed memories; no remote delivery. NPC relays and model replies are local, with bounded conversation depth, cooldown and expiring inboxes.
- Player speaks through exactly the same bus. Player questions are prioritized after any active request, not executed concurrently. Critical needs may suppress a response.
- Every player question gets an answer or a stated reason: replies ignore the chatter cooldown, up to four questions queue, and a stock reply covers model failures.
- Stock small talk is heard but not remembered. When memory is full, routine events are forgotten first and gifts from the player last.
- Twenty recent memories survive saves. Raw generated replies are not fed back as the speaker's own memories. Inference prompt includes personality derived from existing preferences, needs, location, nearby people and the heard words; it no longer includes a fixed sample answer.
- LLM continues to propose allowed simulation actions. The simulation validates them, and one normal decision consumes one proposal. Source-only mode uses deterministic fallback speech.
- Follow-up: verified fact/rumor provenance and uncertainty, richer long-term memory, relationship-specific responses, persistent history, gestures and event types, social choice/ignoring/lying, complete NPC-to-NPC dialogue queues. No fabricated global facts. Player dialogue may still be generic; the real model must be evaluated on device.

## v0.3B: Relationships and embodied survival
- Durable relationship dimensions (trust, affection, fear, hostility), debts/favors and salient life events.
- Needs override preferences: health, food, water, rest, stamina, pain, mood, fear; injury, recovery and death.
- Transfer actual inventory between people; gifts, stash, theft, equipped items and keepsakes. Protect conservation.
- Relationships affect food aid, prices and social goals; meaningful trade-offs and persistent consequences.
- Distinguish intentional starvation or real scarcity from unreachable navigation.

## v0.4: Economy and inhabitants
- Finite production chains and owner-operated stalls; wheat/bread/tool loops, real prices, supply and demand; spoilage.
- Jobs, schedules and freely chosen goals. Guard, baker, farmer, trader and wanderer as roles, not invulnerable scripts.
- Threats, bandits and monsters use the same needs, inventory, conversation, perception and bounded actions.
- Investigations and guards; combat, surrender, flight, negotiation and remembered consequences.
- Corpse persistence, looting and burial. Improve terrain rendering and phone performance before expanding populations.

## v0.5+: Generations, social world and sandbox
- Family, friendships, courtship and marriages among adults, births, aging, individually named children, growth, skills and inheritance.
- Food and housing constrain population; jobs and goals can pass to successors. Observe intergenerational consequences.
- Emergent tasks built from overheard problems and world-state events.
- Player participates in the same needs, speech, trade and action/event systems; multiple livelihoods, civic roles and world continuation after player death.
- No automatic background simulation while app is closed until explicitly designed and tested.

## Acceptance gates
Every stage should include unit and scenario regressions, 30-day multi-seed world simulations, actual model inference checks, Android packaging, device performance tests, and a save migration/recovery test. Use shared local model weights, never allow a generated statement to directly mint resources or mutate authoritative state. Keep main stable and review each stage before merging.

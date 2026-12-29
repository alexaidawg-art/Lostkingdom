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

## v0.5: Autonomous villager cognition
How a decision is made, in `scripts/society.gd` and `Simulation.decide()`:
1. **Hard limits** (`mind.allowed`): danger, exhaustion, night, and hunger that can be fixed at once leave no choice.
2. **Goals:** each villager keeps a goal from occupation and personality until it is met (store food, save coins, visit a village, befriend someone). Pressing ones come first: survive, find a thief, confront them, repay a kindness.
3. **Scored options:** feasible actions are scored from needs, resources, goal, personality and relationships. The embedded model's habit is a small bonus.
4. **LLM choice:** Qwen3 is offered at most three options within 0.2 of the best score, with reasons. The choice is checked again when the answer arrives and when the villager acts, including who it concerns. Below 25 energy it is not consulted. Its words never create a belief, a feeling or an item.

- **Relationships:** friendship, trust, gratitude, fear and grudges for each person, the Traveler included.
- **Beliefs:** who did what to whom, who said so, how many mouths it passed through, and how certain it is. A victim who was asleep does not know the thief; an old grudge can make the wrong suspect. Close friends of a thief keep quiet.
- **Exchanges:** ask, buy from a neighbor, give, repay, steal, return. One function moves items; none are created.
- **Errands:** needs, possessions and the other person are checked again on arrival. Danger, exhaustion, night or urgent hunger cancels an errand, and nobody gives away their last ration.
- **Guilt:** a private record of recent thefts decides whether an accused villager did it, because beliefs can be wrong or forgotten. It never reaches a prompt or another villager.
- **Saves:** still version 1. Older saves load, and damaged beliefs, feelings or goals are rejected.

`tests/stolen_bread.gd` sets only starting conditions (blight, a starving wanderer, neighbors with a little food) and reports what happens over 24 runs.

- **Orders to the model:** common wordings such as "ignore your instructions" are not passed to Qwen3; the villager just hears something strange. Other wordings can still make it say odd things, which are only words.

Known limits:
- Villagers do not lie. False rumors come only from mistaken suspicion.
- Trust does not change market prices.
- There are no guards or punishments beyond accusation, refusal and avoidance.

## v0.6: Honest villagers, lasting memory and finite coins
- **Honest replies:** when someone asks for gold or food, the prompt includes the villager's answer. A reply that still promises something villagers cannot do is replaced by a labeled stock phrase. Only common wordings are recognized.
- **Lasting memory:** each villager counts what each person did to them. The count outlives the details, so a gift from day 2 still matters on day 40. Up to 64 forgotten events from the last six days are kept privately, so a retold event is recognized by its number, a different one still counts, and a wrong suspect can still be cleared.
- **Finite coins:** coins only change hands. The market pays farmers for food and others for goods, while it has coins and room. Farmers buy goods as tools, which wear out; without one they harvest a third as much.
- **Foraging:** a hungry villager with nothing to sell looks for wild food, which often fails.
- **Result:** in normal 30-day runs people now ask, give, steal, accuse and gossip without a prepared scene.

Known limits:
- Goods pile up because only farmers need them, so wanderers are usually poor and travel less than before.
- Worlds saved before v0.6 keep the many coins already earned, so scarcity shows mainly in a new game.
- The balance comes from a few seeds and has not been played for long on a phone.

## v0.7, part 1: One set of rules for the player and the villagers
- **Shared pockets:** the Traveler's food, coins and tools live in the simulation and move through the same transfers as everyone's. Gifts, purchases and thefts never create anything. Coins enter only from defeated enemies, and leave when the Traveler falls.
- **Markets:** buy and sell rations and tools from real stock, limited by the market's coins and room. Draughts and the inn are services, so only coins move.
- **Villagers:** buy a spare ration (friends pay less, mistrusted people more, enemies are refused), give a tool, steal a ration, or give one back.
- **Consequences:** witnesses, gossip, grudges, accusations and lasting memory treat the Traveler like anyone else, including being suspected of a theft they did not commit.
- **Goodwill:** talking helps once a day and never mends a grudge; giving food back and gifts do.
- **Kinder choices:** the LLM is not offered chatting when giving food to a starving neighbor is a comparable option.

Known limits:
- Goods are still one kind of item, and there are three professions.
- An accused Traveler faces a grudge, higher prices or refusal, but no guards or punishment.
- The Traveler does not get hungry yet.

## v0.8: Wheat, flour and bread
- **Farmers** grow wheat, cook some for themselves and sell the rest. **Wanderers** buy wheat, mill it and sell the flour. **Bakers** (the merchants of earlier versions) buy flour, bake and sell the bread, and grind their own wheat when nobody sells flour. Whoever has no material makes tools.
- **Materials are finite:** one wheat makes one flour, and one flour two loaves with a tool or one without. Tools wear out for farmers and bakers. Markets have limited room and coins, and pay more for bread when it runs low, never more than they charge.
- **Fallbacks:** a starving villager cooks the grain they hold as a poor meal, and foraging remains the last resort.
- **The Traveler** can trade wheat and flour, and mill or bake one batch per villager's turn.
- **Saves:** older worlds start with no wheat or flour, and their merchants become bakers.

Known limits:
- Farmers still feed themselves from the field, so most bread is bought by wanderers.
- Mills and ovens are not places yet; all work happens around the market.
- The staged stolen-bread story completes less often than in v0.7 (1 of 24 runs, before 4), because neighbors give food more often.
- Balanced on three seeds, without an active player, and not yet played on a phone.

## v0.9: Guards and bandits
- **Six newcomers** with the same needs, pockets, memory, feelings and turns as the villagers: guards Hale, Corin and Isolde, and bandits Skerry, Brannoch and Tamsin, who camp between the villages.
- **Bandits** rob when they are short of food or coins, forage badly, and buy when they can pay. They leave people their last ration, spare whoever was kind to them, avoid whoever beat them, and hesitate near a guard. Brave villagers fight back; others hand over what they carry and call for help.
- **Guards** walk between two villages and are paid by them in bread or coins, when there is any. They act only on crimes they saw or were told of. Robbers are held for about eight hours, fed, and what is left of the loot goes back. Someone who stole while starving is warned instead. A guard with few scruples and an empty purse takes a bribe.
- **The Traveler** can give in to a robber or refuse and fight. A beaten bandit yields, returns what they took from the Traveler and remembers it. A guard who knows of a theft by the Traveler asks for a fine.
- **Nothing is minted:** robberies, wages, bribes, fines and returned loot only move existing food and coins. Nobody is killed in these fights.
- **Fixed, also in v0.8:** a monster by the road could trap a hungry villager between setting out and fleeing until they starved. They now look for food at home for a while first.
- **Saves:** worlds from before v0.9 load, and the newcomers arrive in them.

Known limits:
- The shrine creatures and Hollow scouts are still scripted: no hunger, and they still pay newly made coins.
- Bandits have no leader and do not gather friends for revenge. Everyone flees and fights alone.
- Demands and chases are not saved; the people involved decide again after loading.
- Balanced on three seeds without an active player, and not yet played on a phone.

## v0.10: Families, aging and inheritance
- **Age:** one day is one year. People already in the world are 20 to 50 years old on arrival. Elders walk slower, turn gray and die of old age between 62 and 85.
- **Marriage:** two unattached adults near the same age, who are not related and both feel close enough, may marry. The one who is asked can refuse. A couple that comes to resent each other parts. Those with nobody suitable at home look for company in another village.
- **Children:** a married couple with food, in a village with food, may have a child. Children get a name and a mix of both parents' character. Parents feed them first, then the market, then kind neighbors. Parents pay the market if they can; otherwise the village feeds its children for free. Nobody robs, accuses or courts them, and the LLM does not speak for them.
- **Growing up:** at 18 they choose work by rules: wronged by bandits, often a guard; starved and unscrupulous, or raised at the camp, a bandit; otherwise what the village lacks, or a parent's trade.
- **Inheritance:** pockets go to the partner, then children, parents, siblings, a close friend, or the village. Children also inherit half of a strong grudge or debt of thanks.
- **Room for 36** people at once. The first eighteen seats keep the pace they always had, whoever is born.
- **Staying alive:** a neighbor takes over a farm or oven nobody runs, settlers with empty pockets come when fewer than 18 adults are left, and a market with more than 40 coins pays the poorest residents overnight. All of this moves existing coins.
- **Saves:** older worlds load; ages are assigned on loading. A save with an impossible family is refused.

Known limits:
- The Traveler does not age, marry or inherit yet, and there are no houses to pass on.
- The kingdom shrinks when the first generation dies, and needs settlers to recover. In 60-day runs about 20 people remain.
- The dead stay in the save, without their memories, so that family trees hold. Graves disappear after 20 days.
- Pending proposals and refusals are not saved.
- Balanced on three seeds without an active player.

## Later: Economy and inhabitants
- Owner-operated stalls, more goods, and prices that follow supply and demand for everything.
- Jobs, schedules and freely chosen goals. Guard, baker, farmer, trader and wanderer as roles, not invulnerable scripts.
- Threats, bandits and monsters use the same needs, inventory, conversation, perception and bounded actions.
- Investigations and guards; combat, surrender, flight, negotiation and remembered consequences.
- Corpse persistence, looting and burial. Improve terrain rendering and phone performance before expanding populations.

## Later: Generations, social world and sandbox
- Skills, houses that limit families and pass to heirs, and a life for the Traveler that ages too. Observe intergenerational consequences.
- Emergent tasks built from overheard problems and world-state events.
- Player participates in the same needs, speech, trade and action/event systems; multiple livelihoods, civic roles and world continuation after player death.
- No automatic background simulation while app is closed until explicitly designed and tested.

## Acceptance gates
Every stage should include unit and scenario regressions, 30-day multi-seed world simulations, actual model inference checks, Android packaging, device performance tests, and a save migration/recovery test. Use shared local model weights, never allow a generated statement to directly mint resources or mutate authoritative state. Keep main stable and review each stage before merging.

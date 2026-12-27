extends SceneTree
## Goals, relationships, sourced memories, exchanges and saves.
const Simulation=preload("res://scripts/simulation.gd")
const Society=preload("res://scripts/society.gd")
const LocalLLM=preload("res://scripts/local_llm.gd")
const Terrain=preload("res://scripts/terrain.gd")
var passed:=0
var failed:=0
var terrain

func _initialize() -> void:
	call_deferred("run")

func check(value: bool,description: String) -> void:
	if value:
		passed+=1
		print("PASS: ",description)
	else:
		failed+=1
		push_error("FAIL: "+description)

# Noon in Briarwick. Elara (0) and Bram (1) stand near Tobyn (2); everyone is fed and rested.
func village():
	var sim=Simulation.new()
	sim.speech_terrain=terrain
	sim.hour=12.0
	for id in 3:
		var n: Dictionary=sim.npcs[id]
		n.pos=Vector2(450,600)+Vector2(id*25,0)
		n.target=n.pos
		n.fatigue=0.0
		n.reserve=90.0
		n.action="work"
	return sim

func starve(n: Dictionary) -> void:
	n.food=0
	n.gold=0
	n.goods=0
	n.reserve=8.0
	n.hunger=0.92

func offer(sim,id: int,verb: String) -> Dictionary:
	for option in sim.society.candidates(sim.npcs[id]):
		if option.verb==verb: return option
	return {}

func run() -> void:
	terrain=Terrain.new()
	root.add_child(terrain)
	await process_frame
	goals()
	exchanges()
	theft()
	rumors()
	kindness()
	choices()
	saves()
	stock_lines()
	errands()
	late_answers()
	guilt()
	lasting()
	forgotten()
	resting()
	sightlines()
	economy()
	traveler()
	chain()
	print("RESULT: ",passed," passed / ",failed," failed")
	terrain.queue_free()
	await process_frame
	quit(0 if failed==0 else 1)

func goals() -> void:
	var sim=village()
	var elara: Dictionary=sim.npcs[0]
	var goal: Dictionary=sim.society.current_goal(elara)
	check(goal.kind=="store" and sim.society.current_goal(sim.npcs[1]).kind=="befriend" and sim.society.current_goal(sim.npcs[2]).kind=="explore","goals follow occupation and personality")
	sim.turn+=50
	check(sim.society.current_goal(elara)==goal and elara.goal==goal,"a goal persists between decisions")
	elara.food=0
	elara.reserve=30.0
	check(sim.society.current_goal(elara).kind=="survive" and elara.goal==goal,"hunger comes first without forgetting the goal")
	elara.reserve=90.0
	elara.food=8
	check(sim.society.current_goal(elara).kind!="store" and elara.memory[0].begins_with("Reached a goal"),"a goal that is met is remembered and replaced")

	sim=village()
	var bram: Dictionary=sim.npcs[1]
	check(sim.society.inner_state(bram,"Can you lend me gold?").goal=="" and sim.society.inner_state(bram,"What do you want?").goal!="" and sim.society.inner_state(bram).goal!="","long-term goals come up in conversation only when asked about")
	starve(bram)
	check(sim.society.inner_state(bram,"Can you lend me gold?").goal!="","pressing needs always come up")

func exchanges() -> void:
	var sim=village()
	var elara: Dictionary=sim.npcs[0]
	var tobyn: Dictionary=sim.npcs[2]
	starve(tobyn)
	sim.markets[0].food=0
	elara.food=5
	var food: int=sim.total("food")
	tobyn.gold=3
	var gold: int=sim.total("gold")
	sim.society.act(tobyn,"ask",elara)
	check(tobyn.food==1 and tobyn.gold==0 and elara.food==4 and elara.gold==8 and sim.total("gold")==gold,"asking a neighbor buys food for coins when there are coins")
	tobyn.food=0
	elara.food=5
	elara.bonds.clear()
	food=sim.total("food")
	gold=sim.total("gold")
	sim.society.act(tobyn,"ask",elara)
	check(tobyn.food==0 and elara.food==5 and tobyn.facts[0].kind=="refusal" and Society.feel(tobyn,0,"grudge")>0,"a stranger can be refused, and resents it")
	check(sim.society.refused_today(tobyn,0) and offer(sim,2,"ask").get("who",-9)!=0,"nobody asks the same person again that day")
	elara.relations["2"]=10
	tobyn.facts.clear()
	sim.society.act(tobyn,"ask",elara)
	check(tobyn.food==1 and elara.food==4 and Society.feel(tobyn,0,"gratitude")>=5,"a friend is given food, and is grateful")
	check(sim.total("food")==food and sim.total("gold")==gold,"exchanges conserve food and coins")
	check(not Society.transfer(tobyn,elara,"food",2) and not Society.transfer(tobyn,elara,"food",0) and tobyn.food==1,"nobody can give what they do not have")
	tobyn.alive=false
	check(not Society.transfer(elara,tobyn,"food",1),"the dead cannot trade")

func theft() -> void:
	var sim=village()
	var elara: Dictionary=sim.npcs[0]
	var bram: Dictionary=sim.npcs[1]
	var tobyn: Dictionary=sim.npcs[2]
	check(offer(sim,2,"steal").is_empty(),"a comfortable villager never considers theft")
	starve(tobyn)
	sim.markets[0].food=0
	check(not offer(sim,2,"steal").is_empty(),"a starving, penniless villager does")
	var food: int=sim.total("food")
	# Elara sleeps; Bram is awake and watching.
	elara.action="rest"
	sim.society.act(tobyn,"steal",elara)
	check(tobyn.food==1 and elara.food==1 and sim.total("food")==food,"stolen food moves from one pocket to another")
	check(elara.facts[0].actor==Society.UNKNOWN and bram.facts[0].actor==2,"a sleeping victim knows only that food is missing; the witness knows who")
	check(sim.npcs[3].facts.is_empty() and sim.npcs[17].facts.is_empty(),"nobody elsewhere knows")
	check(not "Tobyn" in sim.journal[0],"the journal does not name an unseen thief")
	elara.action="work"
	check(sim.society.current_goal(elara).kind=="find_thief","the victim wants to know who did it")
	sim.apply(bram,"socialize")
	check(elara.facts[0].actor==2 and elara.facts[0].source==1 and elara.facts[0].hops==1,"the witness tells the victim, who remembers who said so")
	check(sim.society.current_goal(elara).kind=="confront" and Society.feel(elara,2,"grudge")>=5,"the victim now holds a grudge and wants to confront the thief")
	check("Bram told you" in sim.society.inner_state(elara).facts[0],"the prompt names the source")
	tobyn.food=3
	sim.society.act(elara,"confront",tobyn)
	check(elara.food==2 and tobyn.food==2 and sim.total("food")==food+2,"a thief with food to spare gives it back")
	check(sim.society.current_goal(elara).kind!="confront" and Society.feel(elara,2,"grudge")<5,"a settled matter is not pursued again")
	# Wrong suspicion.
	sim=village()
	Society.adjust(sim.npcs[0],1,"grudge",6)
	starve(sim.npcs[2])
	for id in [0,1]: sim.npcs[id].action="rest"
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	check(sim.npcs[0].facts[0].actor==1 and sim.npcs[0].facts[0].certainty<0.5 and sim.society.current_goal(sim.npcs[0]).kind!="confront","an old grudge makes the wrong suspect, without proof enough to accuse")

func rumors() -> void:
	var sim=village()
	var fact:={"deed":1,"kind":"theft","actor":2,"victim":3,"source":0,"hops":0,"certainty":1.0,"day":1,"told":[],"settled":false}
	sim.deeds=1
	sim.society.learn(sim.npcs[0],fact.duplicate(true))
	Society.adjust(sim.npcs[1],0,"trust",-10)
	sim.society.tell(sim.npcs[0],{"listeners":[1,2,4]},sim.npcs[0].facts[0])
	check(is_equal_approx(sim.npcs[4].facts[0].certainty,0.8) and is_equal_approx(sim.npcs[1].facts[0].certainty,0.4),"rumors weaken with each telling, and more from someone mistrusted")
	check(sim.npcs[2].facts.is_empty(),"hearing yourself accused does not make you believe it")
	check(not sim.society.learn(sim.npcs[4],sim.npcs[1].facts[0].duplicate(true)),"a weaker account does not replace a stronger one")
	var trust: float=Society.feel(sim.npcs[4],2,"trust")
	sim.society.learn(sim.npcs[4],fact.duplicate(true))
	check(sim.npcs[4].facts.size()==1 and Society.feel(sim.npcs[4],2,"trust")<trust and Society.feel(sim.npcs[4],2,"trust")>=-4.01,"a better account replaces the old one without counting twice")
	sim.npcs[1].relations["2"]=20
	sim.npcs[1].facts.clear()
	sim.npcs[1].bonds.clear()
	sim.society.learn(sim.npcs[1],fact.duplicate(true))
	sim.npcs[0].facts[0].told=[]
	check(sim.society.gossip(sim.npcs[1]).is_empty() and not sim.society.gossip(sim.npcs[0]).is_empty(),"a close friend covers for the thief; others talk")
	for i in 40:
		sim.deeds+=1
		var other: Dictionary=fact.duplicate(true)
		other.deed=sim.deeds
		other.kind="refusal"
		sim.society.learn(sim.npcs[0],other)
	check(sim.npcs[0].facts.size()==Society.MAX_FACTS and not Society.belief(sim.npcs[0],1).is_empty(),"important memories outlast trivial ones")

func kindness() -> void:
	var sim=village()
	var tobyn: Dictionary=sim.npcs[2]
	tobyn.food=0
	sim.donate(tobyn)
	check(Society.feel(tobyn,Society.TRAVELER,"gratitude")>=5 and Society.feel(sim.npcs[0],Society.TRAVELER,"trust")>0,"the Traveler's gift earns gratitude, and trust from those who saw it")
	# Tobyn carries the story to Moonford.
	for n in [tobyn,sim.npcs[3]]:
		n.pos=Vector2(1050,1110)+Vector2(int(n.id)*10,0)
		n.village=1
		n.action="work"
	check(Society.feel(sim.npcs[3],Society.TRAVELER,"trust")==0,"another village has not heard yet")
	sim.apply(tobyn,"socialize")
	check(Society.feel(sim.npcs[3],Society.TRAVELER,"trust")>0 and "Tobyn told you" in sim.society.inner_state(sim.npcs[3]).facts[0],"news of kindness reaches another village by word of mouth")
	sim=village()
	starve(sim.npcs[2])
	sim.npcs[0].food=6
	sim.npcs[0].relations["2"]=10
	sim.society.act(sim.npcs[2],"ask",sim.npcs[0])
	starve(sim.npcs[0])
	var debtor: Dictionary=sim.npcs[2]
	debtor.reserve=90.0
	debtor.hunger=0.1
	debtor.food=3
	var option:=offer(sim,2,"give")
	check(sim.society.current_goal(debtor).kind=="repay" and option.who==0 and sim.society.candidates(debtor)[0].verb=="give","a debt of kindness is repaid when the tables turn")
	sim.society.act(debtor,"give",sim.npcs[0])
	check(sim.npcs[0].food==1 and sim.society.current_goal(debtor).kind!="repay" and sim.society.current_goal(sim.npcs[0]).kind!="repay","repaying a debt settles it instead of starting another")

func choices() -> void:
	var sim=village()
	var tobyn: Dictionary=sim.npcs[2]
	starve(tobyn)
	sim.markets[0].food=0
	var offered: Dictionary=sim.society.shortlist(tobyn)
	check(offered.size()==1 and not offered.has("socialize"),"a starving villager is offered only survival (%s)" % ", ".join(offered.keys()))
	var bad: Array=[]
	for reserve in [30.0,44.0,60.0,95.0]:
		for food in [0,2,9]:
			for id in 3:
				var n: Dictionary=sim.npcs[id]
				n.reserve=reserve
				n.hunger=1.0-reserve/100.0
				n.food=food
				var list: Dictionary=sim.society.shortlist(n)
				if list.is_empty() or list.size()>3 or (food==0 and reserve<45 and list.has("socialize")): bad.append([id,reserve,food,list])
				for verb in list:
					if not sim.propose_llm(id,verb): bad.append([verb,"not accepted"])
	check(bad.is_empty(),"the LLM is offered one to three feasible options, never small talk over hunger "+str(bad))
	check(not sim.propose_llm(1,"steal") and not sim.propose_llm(1,"fly"),"infeasible proposals are refused")
	var prompt: String=LocalLLM.build_native_prompt(LocalLLM.situation_for(tobyn,"Briarwick","Hello",sim.society.inner_state(tobyn),offered.keys()))
	check("You hope to %s, but" % sim.society.goal_text(tobyn,sim.society.current_goal(tobyn)) in prompt and prompt.length()<2600,"the prompt states the goal and stays short (%d characters)" % prompt.length())

# Every action has a stock line, with the village mind loaded or not.
func stock_lines() -> void:
	var sim=village()
	var silent: Array=[]
	for ready in [true,false]:
		sim.mind.ready=ready and sim.mind.ready
		for verb in Society.VERBS+["work","deceased"]:
			if sim.mind.speak(sim.context(sim.npcs[0]),verb).length()<8: silent.append([verb,ready])
	check(sim.mind.vocab.size()>0 and silent.is_empty(),"every action has a stock line "+str(silent))

# Runs villager `id`'s real turn.
func take_turn(sim,id: int,enemies: Array=[]) -> void:
	sim.cursor=sim.seats.find(id)
	sim.clock=Simulation.TURN/2
	sim.advance(0.0,enemies,terrain)

# Elara (0) has arrived to give food to starving Tobyn (2).
func errand_scene():
	var sim=village()
	starve(sim.npcs[2])
	sim.npcs[2].pos=sim.npcs[0].pos+Vector2(20,0)
	sim.npcs[2].target=sim.npcs[2].pos
	sim.npcs[0].food=4
	sim.intents[0]={"verb":"give","who":2,"tries":0}
	return sim

func walking_scene(verb: String):
	var sim=errand_scene()
	var elara: Dictionary=sim.npcs[0]
	sim.npcs[2].pos=elara.pos+Vector2(200,0)
	sim.npcs[2].target=sim.npcs[2].pos
	elara.target=sim.npcs[2].pos
	elara.timer=260.0
	elara.action=verb
	sim.intents[0].verb=verb
	if verb=="confront":
		sim.deeds=1
		sim.society.learn(elara,{"deed":1,"kind":"theft","actor":2,"victim":0,"source":0,"hops":0,"certainty":1.0,"day":1,"told":[],"settled":false})
	return sim

func errands() -> void:
	var sim=errand_scene()
	take_turn(sim,0)
	check(sim.npcs[0].food==3 and sim.npcs[2].food==1,"an errand that still makes sense is finished")
	var wrong: Array=[]
	var cases:={
		"hungry, with one ration":func(s): s.npcs[0].merge({"food":1,"reserve":38.0},true),
		"down to the last ration":func(s): s.npcs[0].food=1,
		"exhausted":func(s): s.npcs[0].fatigue=0.9,
		"night":func(s): s.hour=23.0,
		"recipient fed":func(s): s.npcs[2].merge({"food":3,"reserve":90.0},true),
		"recipient dead":func(s): s.npcs[2].alive=false,
		"recipient left":func(s): s.npcs[2].merge({"pos":Vector2(1050,1110),"village":1},true),
	}
	for label in cases:
		sim=errand_scene()
		cases[label].call(sim)
		var theirs: int=sim.npcs[2].food
		take_turn(sim,0)
		if sim.npcs[2].food!=theirs or sim.intents.has(0) or sim.npcs[0].action=="give": wrong.append(label)
	check(wrong.is_empty(),"an errand is dropped when circumstances change "+str(wrong))
	sim=errand_scene()
	take_turn(sim,0,[{"hp":10,"pos":sim.npcs[0].pos}])
	check(sim.npcs[0].action=="shelter" and not sim.intents.has(0) and sim.npcs[2].food==0,"danger cancels an errand for good")
	sim=errand_scene()
	sim.npcs[2].pos+=Vector2(60,0)
	take_turn(sim,0)
	check(sim.npcs[2].food==0 and sim.intents.has(0) and sim.npcs[0].target.distance_to(sim.npcs[2].pos)<20,"a recipient who moved nearby is followed")
	# Still on the way, 200 steps from the target and making progress.
	wrong=[]
	cases={
		"exhausted":func(s): s.npcs[0].fatigue=0.95,
		"night":func(s): s.hour=23.0,
		"hungry, last ration":func(s): s.npcs[0].merge({"food":1,"reserve":38.0},true),
		"hungry, no ration":func(s): s.npcs[0].merge({"food":0,"reserve":20.0},true),
		"recipient fed":func(s): s.npcs[2].merge({"food":3,"reserve":90.0},true),
	}
	for verb in ["give","confront"]:
		for label in cases:
			sim=walking_scene(verb)
			cases[label].call(sim)
			take_turn(sim,0)
			if verb=="confront" and label=="recipient fed":
				if not sim.intents.has(0): wrong.append("confrontation dropped for no reason")
			elif sim.intents.has(0) or sim.npcs[0].action==verb: wrong.append([verb,label,sim.npcs[0].action])
			if label in ["exhausted","night"] and sim.npcs[0].action!="rest": wrong.append([label,"did not rest"])
	check(wrong.is_empty(),"an errand is dropped on the way when circumstances change "+str(wrong))
	sim=walking_scene("give")
	take_turn(sim,0)
	check(sim.intents.has(0) and sim.npcs[0].target.distance_to(sim.npcs[0].pos)>150,"and otherwise continues")
	sim=walking_scene("give")
	sim.intents.clear()
	sim.npcs[0].merge({"action":"travel","fatigue":0.95,"reserve":40.0,"food":2},true)
	take_turn(sim,0)
	check(sim.npcs[0].action=="travel" and sim.npcs[0].food==1 and sim.npcs[0].target.distance_to(sim.npcs[0].pos)>150,"ordinary travel goes on, with a meal on the road")
	sim=errand_scene()
	sim.npcs[0].food=1
	sim.society.act(sim.npcs[0],"give",sim.npcs[2])
	check(sim.npcs[0].food==1,"nobody gives away their last ration")

func late_answers() -> void:
	var sim=village()
	var kind: Dictionary=sim.npcs[1]
	kind.food=4
	check(sim.society.shortlist(kind).has("socialize"),"a sociable villager may chat")
	starve(sim.npcs[2])
	kind.relations["2"]=8
	check(sim.society.shortlist(kind).has("give") and not sim.society.shortlist(kind).has("socialize") and not sim.propose_llm(1,"socialize"),"but not instead of helping a starving friend")
	sim=village()
	var elara: Dictionary=sim.npcs[0]
	elara.reserve=85.0
	check(not sim.society.shortlist(elara).has("travel") and not offer(sim,0,"travel").is_empty() and not sim.propose_llm(0,"travel"),"a possible but much worse option is refused")
	# Bram may chat when asked, but becomes hungry before his turn comes.
	var bram: Dictionary=sim.npcs[1]
	check(sim.propose_llm(1,"socialize"),"a comparable option is accepted")
	bram.food=0
	bram.reserve=35.0
	bram.hunger=0.65
	bram.gold=0
	bram.goods=0
	sim.decide(bram,false)
	check(bram.action!="socialize" and sim.llm_actions==0,"it is dropped if it stops being comparable before the villager's turn (%s)" % bram.action)
	# Asked about helping Tobyn; by the time the answer arrives, Elara is the one in need.
	sim=village()
	bram=sim.npcs[1]
	bram.food=9
	bram.relations={"0":10,"2":10}
	starve(sim.npcs[2])
	check(sim.society.inner_state(bram).targets.get("give",-9)==2 and sim.propose_llm(1,"give",2),"an answer about a person keeps that person")
	sim.npcs[2].food=2
	starve(sim.npcs[0])
	check(offer(sim,1,"give").who==0 and not sim.propose_llm(1,"give",2),"a late answer about someone else is refused")
	sim.decide(bram,false)
	check(sim.llm_actions==0,"and so is one already waiting")

func guilt() -> void:
	var sim=village()
	var elara: Dictionary=sim.npcs[0]
	var bram: Dictionary=sim.npcs[1]
	var tobyn: Dictionary=sim.npcs[2]
	sim.society.act(bram,"steal",elara)
	var deed: int=sim.deeds
	elara.pos+=Vector2(900,0)
	tobyn.food=20
	for i in 16: sim.society.act(bram,"steal",tobyn)
	elara.pos-=Vector2(900,0)
	check(Society.belief(bram,deed).is_empty() and Society.belief(elara,deed).certainty==1.0,"a busy thief can forget one theft while the victim remembers")
	var text:=JSON.stringify(sim.serialize())
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(text)) and copy.thefts==sim.thefts,"what really happened survives a save")
	for world in [sim,copy]:
		world.speech_terrain=terrain
		world.society.act(world.npcs[0],"confront",world.npcs[1])
	check(not sim.chronicle.any(func(line): return line.contains("innocent")) and elara.food==2 and copy.npcs[0].food==2,"forgetting does not make a thief innocent, before or after loading")
	# Told again after forgetting it was settled.
	var food: int=elara.food
	Society.belief(elara,deed).settled=false
	sim.society.act(elara,"confront",bram)
	check(elara.food==food,"a theft is repaid only once")
	check(not str(sim.society.inner_state(sim.npcs[3])).contains("Bram") and sim.npcs[3].facts.is_empty(),"the record does not tell anyone who did it")
	# A mistaken accusation is still a mistake.
	sim=village()
	starve(sim.npcs[2])
	sim.npcs[0].action="rest"
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	sim.npcs[0].facts[0].actor=1
	sim.society.act(sim.npcs[0],"confront",sim.npcs[1])
	check(sim.chronicle.any(func(line): return line=="D1 12:00 Bram was innocent") and Society.feel(sim.npcs[1],0,"grudge")>0,"a wrong accusation still finds an innocent villager")
	for i in 3:
		sim.day+=3
		sim.npcs[0].food=5
		sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	check(sim.thefts.size()==3,"old thefts leave the record")
	var accepted: Array=[]
	for bad in [7,{"x":{}},{"1":4},{"999":{"thief":1,"victim":0,"day":1,"returned":false}},{"1":{"thief":99,"victim":0,"day":1,"returned":false}},{"1":{"thief":1,"victim":0,"day":1,"returned":"no"}}]:
		var data: Dictionary=JSON.parse_string(text)
		data.thefts=bad
		if Simulation.new().restore(data): accepted.append(bad)
	check(accepted.is_empty(),"a damaged record is rejected "+str(accepted))
	var earlier: Dictionary=JSON.parse_string(text)
	earlier.erase("thefts")
	copy=Simulation.new()
	check(copy.restore(earlier) and copy.thefts.size()>0,"a save from before the record loads")
	# One theft paid back, one accused without repayment, one never raised.
	sim=village()
	sim.npcs[2].food=2
	sim.npcs[0].food=6
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	sim.society.act(sim.npcs[0],"confront",sim.npcs[2])
	sim.npcs[2].food=0
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	sim.society.act(sim.npcs[0],"confront",sim.npcs[2])
	sim.society.act(sim.npcs[2],"steal",sim.npcs[1])
	earlier=JSON.parse_string(JSON.stringify(sim.serialize()))
	var truth: Dictionary=sim.thefts
	earlier.erase("thefts")
	copy=Simulation.new()
	check(copy.restore(earlier) and truth.size()==3 and copy.thefts.size()==2 and copy.thefts.has("1") and copy.thefts["1"].returned and copy.thefts.has("4") and not copy.thefts["4"].returned,"it keeps known repayments and leaves unclear cases out "+str(copy.thefts))

func lasting() -> void:
	var sim=village()
	var tobyn: Dictionary=sim.npcs[2]
	for i in 3: sim.donate(tobyn)
	var known: Array=sim.society.inner_state(tobyn).facts
	check(known.count("The Traveler has given you food 3 times.")==1 and not known.has("The Traveler gave food to you."),"repeated gifts are one memory with a count "+str(known))
	# Forty days of trouble push every gift out of recent memory.
	starve(sim.npcs[1])
	sim.day+=40
	for i in 20:
		tobyn.food=5
		sim.society.act(sim.npcs[1],"steal",tobyn)
	check(not tobyn.facts.any(func(fact): return fact.actor==Society.TRAVELER) and "The Traveler has given you food 3 times." in sim.society.inner_state(tobyn).facts,"old kindness is remembered after the details fade")
	check(sim.society.inner_state(tobyn,"Do you remember the Traveler?").facts[0].begins_with("The Traveler has given"),"and comes first when they are mentioned")
	check(tobyn.facts.size()<=Society.MAX_FACTS and Society.tie(tobyn,1,"theft")==20,"memory stays small")
	# Old news about oneself, heard again, does not count twice.
	var before: float=Society.feel(tobyn,Society.TRAVELER,"gratitude")
	check(not sim.society.learn(tobyn,{"deed":1,"kind":"gift","actor":Society.TRAVELER,"victim":2,"source":0,"hops":1,"certainty":0.8,"day":1,"told":[],"settled":false}) and Society.feel(tobyn,Society.TRAVELER,"gratitude")==before,"being reminded of a gift does not count it twice")
	# A better account moves the blame from one person to another.
	sim=village()
	var fact:={"deed":1,"kind":"theft","actor":1,"victim":0,"source":4,"hops":1,"certainty":0.6,"day":1,"told":[],"settled":false}
	sim.deeds=1
	sim.society.learn(sim.npcs[0],fact.duplicate(true))
	fact.actor=2
	fact.certainty=0.9
	sim.society.learn(sim.npcs[0],fact.duplicate(true))
	check(Society.tie(sim.npcs[0],1,"theft")==0 and Society.tie(sim.npcs[0],2,"theft")==1,"a corrected account clears the wrong suspect")
	var text:=JSON.stringify(sim.serialize())
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(text)) and copy.npcs[0].ties==sim.npcs[0].ties,"lasting memory survives a save")
	var older: Dictionary=JSON.parse_string(text)
	for n in older.npcs: n.erase("ties")
	copy=Simulation.new()
	check(copy.restore(older) and Society.tie(copy.npcs[0],2,"theft")==1,"a v0.5 save starts from the beliefs it has")
	var accepted: Array=[]
	for bad in [[],{"99":{"gift":1}},{"1":3},{"1":{"envy":1}},{"1":{"gift":"many"}},{"1":{"gift":-2}}]:
		var data: Dictionary=JSON.parse_string(text)
		data.npcs[0].ties=bad
		if Simulation.new().restore(data): accepted.append(bad)
	check(accepted.is_empty(),"damaged lasting memory is rejected "+str(accepted))

# Details pushed out of recent memory. An event is recognized by its number, never by who did what.
func forgotten() -> void:
	var sim=village()
	var elara: Dictionary=sim.npcs[0]
	var bram: Dictionary=sim.npcs[1]
	var tobyn: Dictionary=sim.npcs[2]
	Society.adjust(elara,1,"trust",-8)
	sim.society.act(bram,"steal",elara)
	elara.action="rest"
	sim.society.act(bram,"steal",elara)
	elara.action="work"
	check(Society.tie(elara,1,"theft")==1 and Society.belief(elara,2).certainty<0.5 and Society.belief(tobyn,2).certainty==1.0,"two thefts: one seen, one only suspected")
	for n in [bram,tobyn]: n.pos=Vector2(2800,1800)
	var other: Dictionary=sim.npcs[3]
	other.pos=elara.pos+Vector2(10,0)
	for i in 16:
		elara.food=3
		sim.society.act(other,"steal",elara)
	check(Society.belief(elara,2).is_empty(),"the suspicion has left recent memory")
	var text:=JSON.stringify(sim.serialize())
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(text)),"forgotten details survive a save")
	for world in [sim,copy]:
		var victim: Dictionary=world.npcs[0]
		var witness: Dictionary=world.npcs[2]
		var seen: Dictionary=Society.belief(witness,2)
		var suspected: float=Society.feel(victim,1,"grudge")
		world.society.tell(witness,{"listeners":[0]},seen)
		check(Society.belief(victim,2).get("certainty",0.0)>0.5 and Society.tie(victim,1,"theft")==2,"a first reliable account of a different theft is news")
		check(Society.feel(victim,1,"grudge")>=suspected,"and adds to the grudge")
		# Push it out again, then hear the same account once more.
		for i in 16:
			victim.food=3
			world.society.act(world.npcs[3],"steal",victim)
		var before: Array=[Society.tie(victim,1,"theft"),Society.feel(victim,1,"trust"),victim.facts.size()]
		world.society.tell(witness,{"listeners":[0]},seen)
		check(Society.belief(victim,2).is_empty() and before==[Society.tie(victim,1,"theft"),Society.feel(victim,1,"trust"),victim.facts.size()],"hearing about the same theft again is not")
	# A forgotten wrong suspect can still be cleared.
	sim=village()
	elara=sim.npcs[0]
	sim.deeds=1
	var fact:={"deed":1,"kind":"theft","actor":1,"victim":0,"source":4,"hops":1,"certainty":0.6,"day":1,"told":[],"settled":false}
	sim.society.learn(elara,fact.duplicate(true))
	for i in 16:
		elara.food=3
		sim.society.act(sim.npcs[2],"steal",elara)
	fact.actor=4
	fact.certainty=0.9
	check(Society.belief(elara,1).is_empty() and sim.society.learn(elara,fact.duplicate(true)) and Society.tie(elara,1,"theft")==0 and Society.tie(elara,4,"theft")==1,"a better account clears a wrong suspect even after the details fade")
	# Months of trouble stay small and saveable.
	for i in 300:
		if i%20==0: sim.day+=1
		elara.food=3
		sim.society.act(sim.npcs[2],"steal",elara)
	copy=Simulation.new()
	check(elara.past.size()<=Society.MAX_PAST and copy.restore(JSON.parse_string(JSON.stringify(sim.serialize()))) and copy.npcs[0].past==elara.past,"forgotten details stay bounded")
	fact={"deed":3,"kind":"theft","actor":2,"victim":0,"source":4,"hops":1,"certainty":0.8,"day":1,"told":[],"settled":false}
	check(not sim.society.learn(elara,fact),"very old news from a known thief is not counted twice")
	# Saves from before details were kept.
	var older: Dictionary=JSON.parse_string(text)
	for n in older.npcs:
		n.erase("past")
		n.erase("past_deed")
	copy=Simulation.new()
	check(copy.restore(older) and copy.npcs[0].past.is_empty() and copy.npcs[0].past_deed==copy.deeds,"an earlier v0.6 save loads")
	check(not copy.society.learn(copy.npcs[0],{"deed":1,"kind":"theft","actor":3,"victim":0,"source":4,"hops":1,"certainty":0.8,"day":1,"told":[],"settled":false}),"and does not count what it may have forgotten twice")
	var accepted: Array=[]
	for bad in [{},[3],[{"deed":1}]]:
		var data: Dictionary=JSON.parse_string(text)
		data.npcs[0].past=bad
		if Simulation.new().restore(data): accepted.append(bad)
	check(accepted.is_empty(),"damaged details are rejected "+str(accepted))

# Being handed something is noticed, even while resting. Being robbed is not.
func resting() -> void:
	var sim=village()
	for id in 3: sim.npcs[id].action="rest"
	var elara: Dictionary=sim.npcs[0]
	sim.donate(elara)
	check(elara.facts[0].actor==Society.TRAVELER and Society.tie(elara,Society.TRAVELER,"gift")==1 and Society.feel(elara,Society.TRAVELER,"gratitude")>=5.0,"a resting villager knows who gave them food")
	check(sim.npcs[1].facts.is_empty(),"resting neighbors do not notice")
	sim.society.witness("return",1,0)
	check(elara.facts[0].kind=="return" and elara.facts[0].actor==1,"nor is a returned ration a mystery")
	sim.npcs[1].food=0
	sim.society.act(sim.npcs[1],"steal",elara)
	check(elara.facts[0].kind=="theft" and elara.facts[0].actor==Society.UNKNOWN,"but a theft in their sleep still is")

func sightlines() -> void:
	# A wall between the witness and the theft.
	var sim=village()
	starve(sim.npcs[2])
	var wall: Rect2=terrain.obstacles[0]
	sim.npcs[0].pos=wall.get_center()-Vector2(wall.size.x/2+12,0)
	sim.npcs[2].pos=sim.npcs[0].pos-Vector2(10,0)
	sim.npcs[1].pos=wall.get_center()+Vector2(wall.size.x/2+12,0)
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	check(sim.npcs[1].facts.is_empty() and not sim.npcs[0].facts.is_empty(),"nobody witnesses a theft through a wall")
	# One theft in Briarwick, carried from village to village by whoever walks there.
	sim=village()
	starve(sim.npcs[2])
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	var chain: Array=[1,4,7,10]
	for i in 3:
		var teller: Dictionary=sim.npcs[chain[i]]
		var listener: Dictionary=sim.npcs[chain[i+1]]
		teller.pos=listener.pos+Vector2(20,0)
		teller.village=listener.village
		sim.society.tell(teller,{"listeners":[int(listener.id)]},Society.belief(teller,sim.deeds))
	var heard: Array=chain.map(func(id): return Society.belief(sim.npcs[id],sim.deeds))
	check(heard.map(func(fact): return fact.hops)==[0,1,2,3] and heard[3].certainty<heard[2].certainty and heard[3].source==7 and is_equal_approx(heard[3].certainty,0.512),"a rumor crosses three villages, weaker each time, naming its last teller")
	check(sim.npcs.filter(func(n): return not Society.belief(n,sim.deeds).is_empty()).size()==6,"and only those who saw or heard it know")

func economy() -> void:
	var sim=village()
	var elara: Dictionary=sim.npcs[0]
	var bram: Dictionary=sim.npcs[1]
	var coins: int=sim.total("gold")
	sim.markets[0].wheat=0
	elara.goods=1
	elara.food=12
	var before: int=elara.gold
	sim.apply(elara,"work")
	check(sim.markets[0].wheat==3 and elara.gold==before+3 and sim.total("gold")==coins,"the market pays a farmer for the harvest with its own coins")
	sim.markets[0].gold=0
	sim.apply(elara,"work")
	check(sim.markets[0].wheat==3 and elara.food==12,"a market without coins buys nothing")
	elara.goods=0
	sim.markets[0].gold=30
	sim.apply(elara,"work")
	check(sim.markets[0].wheat==4,"a farmer without a tool harvests little")
	coins=sim.total("gold")
	var stock: int=sim.markets[0].goods
	sim.apply(elara,"trade")
	check(elara.goods==1 and sim.markets[0].goods==stock-1 and sim.total("gold")==coins,"and can buy one that a neighbor made")
	bram.goods=0
	before=bram.gold
	sim.apply(bram,"work")
	check(bram.goods==1 and bram.gold==before,"other work makes goods, not coins")
	sim.markets[0].goods=sim.WANTED.goods
	check(not sim.can_sell(bram),"a market with enough goods buys no more")
	bram.merge({"food":0,"gold":0,"goods":0,"reserve":30.0,"hunger":0.7},true)
	var found:=0
	for i in 100:
		bram.food=0
		sim.apply(bram,"work")
		found+=bram.food
	check(found>20 and found<60 and sim.ledger.food_made>=found,"the hungry and jobless can forage, with mixed luck (%d of 100)" % found)
	sim=village()
	sim.society.current_goal(sim.npcs[0])
	sim.npcs[0].goal.day=1
	sim.day=9
	check(sim.society.current_goal(sim.npcs[0]).day==9,"a goal out of reach is given up in time")
	# A neighbor who keeps walking is still caught up with.
	sim=errand_scene()
	sim.npcs[2].pos=sim.npcs[0].pos+Vector2(100,0)
	sim.npcs[0].target=sim.npcs[0].pos
	sim.pursue(sim.npcs[0])
	check(sim.npcs[0].target.distance_to(sim.npcs[2].pos)<20,"someone on an errand follows a neighbor who walks off")

# The player lives by the villagers' rules.
func traveler() -> void:
	var sim=village()
	var elara: Dictionary=sim.npcs[0]
	var bram: Dictionary=sim.npcs[1]
	sim.place_traveler(elara.pos+Vector2(-20,0))
	var food: int=sim.total("food")
	var gold: int=sim.total("gold")
	sim.donate(elara)
	check(elara.food==3 and sim.traveler.food==3 and sim.total("food")==food and sim.total("gold")==gold,"a gift comes out of the Traveler's own pocket")
	sim.traveler.food=0
	food=sim.total("food")
	check(not sim.donate(elara),"and an empty pocket gives nothing")
	check(sim.society.traveler_buys(elara) and elara.food==2 and sim.traveler.food==1 and sim.total("food")==food and sim.total("gold")==gold and Society.tie(elara,Society.TRAVELER,"trade")==1,"buying from a villager moves real food and coins, and is remembered")
	check(not sim.society.traveler_buys(elara) and elara.food==2,"villagers keep two rations for themselves")
	var usual: int=sim.society.price_for_traveler(bram)
	Society.adjust(bram,Society.TRAVELER,"trust",-5-Society.feel(bram,Society.TRAVELER,"trust"))
	check(sim.society.price_for_traveler(bram)==usual+1,"someone who mistrusts you charges more")
	Society.adjust(bram,Society.TRAVELER,"grudge",6)
	bram.food=9
	check(not sim.society.sells_to_traveler(bram),"and someone you wronged will not deal with you")
	sim.markets[0].merge({"food":10,"goods":5,"gold":20},true)
	sim.traveler.gold=10
	food=sim.total("food")
	gold=sim.total("gold")
	var goods: int=sim.total("goods")
	var results: Array=[]
	for kind in ["buy food","buy tool","sell food","sell tool","sell tool"]: results.append(sim.market_deal(kind))
	check(results==[true,true,true,true,false] and sim.total("food")==food and sim.total("gold")==gold and sim.total("goods")==goods,"market deals conserve food, tools and coins")
	sim.traveler.gold=0
	check(not sim.market_deal("buy food") and not sim.market_deal("draught"),"nothing is free")
	sim.traveler.goods=1
	sim.society.traveler_gives_tool(elara)
	check(elara.goods==1 and Society.feel(elara,Society.TRAVELER,"gratitude")>=4,"a gift of a tool is put to use, and earns gratitude")
	check(Society.tie(elara,Society.TRAVELER,"tool")==1,"and is counted for good")
	var fresh=village()
	fresh.traveler.goods=1
	fresh.society.traveler_gives_tool(fresh.npcs[1])
	fresh.npcs[1].memory.clear()
	check("The Traveler has given you a tool." in fresh.society.inner_state(fresh.npcs[1]).facts,"and recalled when nothing else matters more")

	# Theft in the open.
	sim=village()
	elara=sim.npcs[0]
	bram=sim.npcs[1]
	sim.place_traveler(elara.pos+Vector2(-20,0))
	sim.traveler.food=0
	check(sim.society.traveler_steals(elara) and sim.traveler.food==1 and elara.food==1,"the Traveler can steal")
	check(elara.facts[0].actor==Society.TRAVELER and bram.facts[0].actor==Society.TRAVELER and not "traveler" in sim.journal[0].to_lower(),"the victim and a witness know; the journal does not say")
	check(sim.society.current_goal(elara).kind=="confront" and offer(sim,0,"confront").who==Society.TRAVELER,"the victim wants to confront the Traveler")
	sim.approach(elara,"confront",Society.TRAVELER)
	check(sim.accuser==0 and sim.society.current_goal(elara).kind!="confront" and Society.feel(elara,Society.TRAVELER,"grudge")>=5,"and does, keeping the grudge")
	var grudge: float=Society.feel(elara,Society.TRAVELER,"grudge")
	check(sim.society.owed_by_traveler(elara).size()==1 and sim.society.traveler_returns(elara) and elara.food==2 and Society.feel(elara,Society.TRAVELER,"grudge")<grudge and not sim.society.traveler_returns(elara),"giving it back eases the grudge, once")
	for n in [bram,sim.npcs[3]]:
		n.pos=Vector2(1050,1110)+Vector2(int(n.id)*10,0)
		n.village=1
		n.action="work"
	sim.apply(bram,"socialize")
	check(sim.npcs[3].facts.any(func(fact): return fact.actor==Society.TRAVELER and fact.hops==1),"word of it reaches another village")
	# Making peace takes more than words.
	sim=village()
	elara=sim.npcs[0]
	elara.food=10
	sim.traveler.food=1
	sim.place_traveler(elara.pos+Vector2(-20,0))
	sim.society.traveler_steals(elara)
	var low: float=sim.society.opinion(elara,Society.TRAVELER)
	for i in 40:
		sim.player_visit(elara)
		sim.day+=1
	check(sim.society.opinion(elara,Society.TRAVELER)==low and not sim.society.sells_to_traveler(elara),"visiting again and again does not mend a grudge")
	elara.action="rest"
	check(sim.society.traveler_returns(elara) and Society.feel(elara,Society.TRAVELER,"grudge")<=2.0 and Society.tie(elara,Society.TRAVELER,"return")==1 and sim.society.sells_to_traveler(elara),"giving it back does, even while they rest")
	var bond: int=elara.affinity
	for i in 5: sim.player_visit(elara)
	check(elara.affinity==bond+1,"talking earns goodwill once a day")
	sim.day+=1
	sim.player_visit(elara)
	check(elara.affinity==bond+2,"and again the next day")
	# Theft in the dark.
	sim=village()
	for id in 3: sim.npcs[id].action="rest"
	sim.place_traveler(sim.npcs[0].pos)
	sim.society.traveler_steals(sim.npcs[0])
	check(sim.npcs[0].facts[0].actor==Society.UNKNOWN and sim.npcs[1].facts.is_empty(),"a sleeping village does not know who took the food")
	# Wrongly suspected.
	sim=village()
	starve(sim.npcs[2])
	sim.place_traveler(sim.npcs[0].pos+Vector2(-20,0))
	Society.adjust(sim.npcs[0],Society.TRAVELER,"trust",-8)
	sim.npcs[0].action="rest"
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	check(sim.npcs[0].facts[0].actor==Society.TRAVELER and sim.npcs[0].facts[0].certainty<0.5,"a mistrusted Traveler can be suspected of someone else's theft")
	# Following a Traveler who walks away, and giving up when they leave.
	sim=village()
	elara=sim.npcs[0]
	sim.place_traveler(elara.pos+Vector2(-20,0))
	sim.society.traveler_steals(elara)
	sim.place_traveler(elara.pos+Vector2(120,0))
	sim.approach(elara,"confront",Society.TRAVELER)
	sim.pursue(elara)
	check(sim.intents[0].who==Society.TRAVELER and elara.target.distance_to(sim.traveler.pos)<20,"an accuser follows the Traveler")
	sim.place_traveler(Vector2(2800,1800))
	take_turn(sim,0)
	check(not sim.intents.has(0),"but not to another village")
	var text:=JSON.stringify(sim.serialize())
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(text)) and copy.society.owed_by_traveler(copy.npcs[0]).size()==1 and copy.society.current_goal(copy.npcs[0]).who==Society.TRAVELER,"the Traveler's thefts survive a save")
	for i in 200: copy.advance(0.65,[],terrain)
	check(copy.turn>sim.turn+100,"and the world carries on")

# Wheat, flour, bread: every step uses up the one before.
func chain() -> void:
	var sim=village()
	var bram: Dictionary=sim.npcs[1]
	var tobyn: Dictionary=sim.npcs[2]
	var market: Dictionary=sim.markets[0]
	market.merge({"food":0,"wheat":3,"flour":0,"goods":2,"gold":20},true)
	tobyn.merge({"food":4,"gold":5,"goods":0},true)
	bram.merge({"food":3,"gold":6,"goods":0},true)
	var coins: int=sim.total("gold")
	check(sim.supply(tobyn)=="wheat" and sim.apply(tobyn,"trade") and tobyn.wheat==3 and market.wheat==0 and tobyn.gold==2,"a wanderer buys wheat to mill")
	for i in 3: sim.apply(tobyn,"work")
	check(tobyn.wheat==0 and tobyn.flour==3 and sim.sale(tobyn)=="flour","mills it")
	sim.apply(tobyn,"trade")
	check(tobyn.flour==0 and market.flour==3 and tobyn.gold==8,"and earns coins by selling the flour")
	sim.apply(bram,"trade")
	check(bram.goods==1 and bram.gold==4,"a baker without a tool buys one first")
	sim.apply(bram,"trade")
	check(bram.flour==2 and bram.gold==0,"then all the flour they can pay for")
	sim.apply(bram,"work")
	check(bram.food==5 and bram.flour==1,"one flour makes two loaves")
	bram.goods=0
	sim.apply(bram,"work")
	check(bram.food==6 and bram.flour==0,"or one without a tool")
	sim.apply(bram,"trade")
	check(bram.food==3 and market.food==3 and bram.gold==6 and sim.total("gold")==coins,"bakers sell bread and keep some; coins only change hands")
	check(sim.job(bram)=="craft" and sim.supply(bram)=="flour","and need more flour")
	market.flour=0
	market.wheat=4
	check(sim.supply(bram)=="wheat","a baker grinds their own when nobody sells flour")
	# Nobody starves holding grain.
	tobyn.merge({"food":0,"gold":0,"goods":0,"wheat":1,"reserve":20.0,"hunger":0.8},true)
	check(sim.job(tobyn)=="cook" and sim.apply(tobyn,"work") and tobyn.food==1 and tobyn.wheat==0,"a starving miller cooks the wheat")
	# The Traveler works at a villager's pace.
	sim.traveler.merge({"wheat":2,"flour":0,"food":0,"goods":0},true)
	check(sim.traveler_work("mill") and sim.traveler.flour==1 and not sim.traveler_work("mill"),"the Traveler can mill, one batch at a time")
	sim.turn+=sim.ROUND
	check(sim.traveler_work("bake") and sim.traveler.food==1 and not sim.traveler_work("bake"),"and bake")
	sim.turn+=sim.ROUND
	check(not sim.traveler_work("bake"),"but not without flour")
	sim.traveler.gold=50
	for stock in range(0,41):
		market.food=stock
		if sim.deal_price("sell food")>sim.deal_price("buy food"): check(false,"a market never pays more for bread than it charges")
	# Saving and loading does not rest the Traveler.
	sim.traveler.merge({"wheat":3,"flour":0},true)
	check(sim.traveler_work("mill"),"the Traveler works again")
	sim.turn+=5
	var saved: Dictionary=JSON.parse_string(JSON.stringify(sim.serialize()))
	var fresh=Simulation.new()
	fresh.traveler.wheat=2
	check(fresh.restore(saved.duplicate(true)) and not fresh.traveler_work("mill"),"a restored world remembers the Traveler is tired")
	fresh.turn+=sim.ROUND-6
	check(not fresh.traveler_work("mill"),"until the very last turn")
	fresh.turn+=1
	check(fresh.traveler_work("mill"),"and then lets them work")
	var rested: Dictionary=saved.duplicate(true)
	rested.erase("traveler_works_at")
	check(fresh.restore(rested) and fresh.traveler_works_at==0,"an older save starts rested, even in a running world")
	var odd: Dictionary=saved.duplicate(true)
	odd.traveler_works_at=999999
	check(fresh.restore(odd) and fresh.traveler_works_at==fresh.turn+fresh.ROUND,"a wait is never longer than one round")
	for edit in [["traveler_works_at","soon"],["npc",-1],["market",-1]]:
		odd=saved.duplicate(true)
		if edit[0]=="npc": odd.npcs[3].wheat=-1
		elif edit[0]=="market": odd.markets[2].flour=-1
		else: odd[edit[0]]=edit[1]
		check(not fresh.restore(odd),"refuses a broken %s value" % edit[0])
	# Saves from before the chain.
	var text:=JSON.stringify(sim.serialize())
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(text)) and copy.markets[0].wheat==market.wheat and copy.npcs[2].wheat==tobyn.wheat and copy.npcs[1].flour is int,"wheat and flour survive a save")
	var older: Dictionary=JSON.parse_string(text)
	for n in older.npcs:
		n.erase("wheat"); n.erase("flour")
		if n.role=="baker": n.role="merchant"
	for m in older.markets: m.erase("wheat"); m.erase("flour")
	copy=Simulation.new()
	check(copy.restore(older) and copy.npcs[1].role=="baker" and copy.markets[0].wheat==0 and copy.total("flour")==0,"an older save loads, and its merchants become bakers")
	var used: int=0
	for i in 6000:
		copy.advance(0.65,[],terrain)
		used=copy.ledger.flour_used
	check(used>5 and copy.npcs.all(func(n): return n.alive),"and the chain starts up by itself (%d flour used)" % used)
	var damaged: Dictionary=JSON.parse_string(text)
	damaged.markets[0].wheat="many"
	check(not Simulation.new().restore(damaged),"damaged stock is rejected")

func saves() -> void:
	var sim=village()
	starve(sim.npcs[2])
	sim.society.act(sim.npcs[2],"steal",sim.npcs[0])
	sim.society.current_goal(sim.npcs[1])
	var text:=JSON.stringify(sim.serialize())
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(text)) and copy.npcs[0].facts==sim.npcs[0].facts and copy.npcs[1].goal==sim.npcs[1].goal and Society.feel(copy.npcs[0],2,"grudge")==Society.feel(sim.npcs[0],2,"grudge") and copy.deeds==sim.deeds,"beliefs, feelings and goals survive a save")
	check(JSON.parse_string(text).npcs[2].action=="socialize","saves use only actions older versions know")
	var old: Dictionary=JSON.parse_string(text)
	old.erase("deeds")
	old.erase("thefts")
	for n in old.npcs:
		for key in ["bonds","facts","goal"]: n.erase(key)
	old.npcs[0].relations={"1":7}
	copy=Simulation.new()
	check(copy.restore(old) and copy.npcs[0].facts.is_empty() and Society.friendship(copy.npcs[0],1)==7,"a save from before v0.5 loads and keeps its friendships")
	for i in 60: copy.advance(0.65,[],terrain)
	check(copy.total_actions>sim.total_actions,"and the world carries on")
	var accepted: Array=[]
	for edit in [["bonds",{"1":4}],["bonds",{"1":{"trust":"high"}}],["bonds",{"99":{"trust":1}}],["bonds",{"x":{"trust":1}}],["bonds",{"1":{"envy":1}}],["facts",[7]],["facts",[{"kind":"theft"}]],["facts",{}],["goal",{"kind":"rule"}],["goal",{"kind":"befriend","who":99,"amount":1,"day":1}],["goal",{"kind":"explore","who":-2,"amount":0,"day":1}]]:
		var data: Dictionary=JSON.parse_string(text)
		data.npcs[0][edit[0]]=edit[1]
		if Simulation.new().restore(data): accepted.append(edit)
	for change in [["actor",99],["victim",-1],["source",50],["deed",999],["certainty","sure"],["told",["Bram"]],["settled",0]]:
		var data: Dictionary=JSON.parse_string(text)
		data.npcs[0].facts[0][change[0]]=change[1]
		if Simulation.new().restore(data): accepted.append(change)
	check(accepted.is_empty(),"damaged beliefs, feelings and goals are rejected "+str(accepted))

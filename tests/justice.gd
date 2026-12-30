extends SceneTree
## Guards and bandits: robbery, witnesses, arrest, prison, the Traveler's choices and older saves.
const Simulation=preload("res://scripts/simulation.gd")
const Society=preload("res://scripts/society.gd")
const Justice=preload("res://scripts/justice.gd")
const Realm=preload("res://scripts/realm.gd")
const LocalLLM=preload("res://scripts/local_llm.gd")
const RAID:={"kind":"raid","who":0,"amount":0,"day":1}
var passed:=0
var failed:=0
var game

func _initialize() -> void:
	call_deferred("run")

func check(value: bool,description: String) -> void:
	if value:
		passed+=1
		print("PASS: ",description)
	else:
		failed+=1
		push_error("FAIL: "+description)

# Noon in Briarwick, with only the people named here nearby. The rest are far off.
func scene(ids: Array):
	var sim=Simulation.new()
	sim.speech_terrain=game.terrain
	sim.hour=12.0
	for n in sim.npcs: put(n,Vector2(2900,1900),5)
	sim.traveler.pos=Vector2(2900,150)
	sim.traveler.village=2
	for i in ids.size(): put(sim.person(ids[i]),Vector2(450,600)+Vector2(i*25,0),0)
	return sim

func put(n: Dictionary,p: Vector2,village: int) -> void:
	n.pos=p
	n.target=p
	n.village=village

func coins(sim) -> Array:
	return [sim.total("gold"),sim.total("food")]

func run() -> void:
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	robbery()
	guards()
	prison()
	living()
	traveler()
	saves()
	await panel()
	print("RESULT: %d passed / %d failed" % [passed,failed])
	game.queue_free()
	await process_frame
	quit(0 if failed==0 else 1)

func robbery() -> void:
	# Find someone timid and someone brave: personality comes from the id.
	var villagers: Array=range(18)
	villagers.sort_custom(func(a,b): return Society.courage({"id":a})<Society.courage({"id":b}))
	var timid: int=villagers[0]
	var brave: int=villagers[-1]
	var sim=scene([19+2,timid])
	var bandit: Dictionary=sim.npcs[21]
	var victim: Dictionary=sim.npcs[timid]
	bandit.merge({"food":0,"gold":0,"goal":RAID.duplicate()},true)
	victim.merge({"food":4,"gold":9},true)
	var before:=coins(sim)
	check(sim.society.suits(bandit,"rob",victim,bandit.goal),"a bandit without food or coins considers robbery")
	sim.justice.rob(bandit,victim)
	check(bandit.food==1 and bandit.gold==3 and victim.food==3 and victim.gold==6 and coins(sim)==before,"a robbery moves real food and coins, and creates none")
	check(Society.feel(victim,21,"grudge")>0 and victim.facts.any(func(f): return f.kind=="robbery" and f.actor==21),"the victim knows who did it and resents it")
	check(not sim.society.suits(bandit,"rob",victim,bandit.goal),"nobody is robbed twice in a day by the same person")
	sim=scene([21,brave])
	bandit=sim.npcs[21]
	victim=sim.npcs[brave]
	victim.action="work" # Awake.
	bandit.merge({"food":0,"gold":0,"goal":RAID.duplicate()},true)
	victim.merge({"food":4,"gold":9},true)
	sim.justice.rob(bandit,victim)
	check(victim.gold==9 and victim.food==4 and bandit.vitality<100 and Society.feel(bandit,brave,"fear")>0 and bandit.goal.kind=="lie_low","a brave villager fights back, and the bandit flees")
	bandit.merge({"food":2,"gold":9},true)
	check(not sim.society.suits(bandit,"rob",sim.npcs[timid],RAID),"a bandit with food and coins has no reason to rob")
	bandit.merge({"food":0,"gold":0},true)
	check(not sim.society.suits(bandit,"rob",sim.npcs[19],RAID) and not sim.society.suits(bandit,"rob",sim.npcs[22],RAID),"bandits do not rob guards or each other")
	sim.npcs[timid].merge({"food":1,"gold":0},true)
	check(not sim.society.suits(bandit,"rob",sim.npcs[timid],RAID),"and nobody loses their last ration")
	sim.npcs[timid].merge({"food":4,"gold":9},true)
	Society.adjust(bandit,timid,"gratitude",10.0)
	Society.adjust(bandit,timid,"trust",10.0)
	check(not sim.society.suits(bandit,"rob",sim.npcs[timid],RAID),"a bandit spares someone who was kind to them")

func guards() -> void:
	var sim=scene([18,21,0])
	var guard: Dictionary=sim.npcs[18]
	var bandit: Dictionary=sim.npcs[21]
	bandit.merge({"food":0,"gold":0,"goal":RAID.duplicate(),"vitality":20.0},true)
	sim.npcs[0].merge({"food":4,"gold":9,"vitality":50.0},true)
	put(guard,Vector2(2900,1900),5) # Out of sight.
	sim.justice.rob(bandit,sim.npcs[0])
	guard.facts.clear()
	guard.pos=Vector2(520,600)
	check(sim.justice.wanted(guard)==Society.UNKNOWN,"a guard who saw and heard nothing suspects nobody")
	var deed: Dictionary=Society.belief(sim.npcs[0],sim.deeds)
	sim.society.learn(guard,deed.merged({"source":0,"certainty":0.8},true))
	check(sim.justice.wanted(guard)==21 and sim.society.current_goal(guard).kind=="arrest","a guard who is told goes after the robber")
	guard.village=0
	var before:=coins(sim)
	sim.justice.arrest(guard,bandit)
	check(bandit.held>0 and bandit.gold==0 and sim.npcs[0].gold==9 and sim.npcs[0].food==4 and coins(sim)==before,"an arrest returns what was taken to the victim")
	check(sim.justice.wanted(guard)==Society.UNKNOWN,"a crime is answered for once")
	# Someone who stole while starving.
	sim=scene([18,1,0])
	guard=sim.npcs[18]
	sim.npcs[1].merge({"food":0,"reserve":10.0},true)
	sim.npcs[0].food=3
	sim.society.act(sim.npcs[1],"steal",sim.npcs[0])
	sim.society.learn(guard,{"deed":sim.deeds,"kind":"theft","actor":1,"victim":0,"day":sim.day,"source":0,"certainty":0.9,"hops":1,"settled":false,"told":[]})
	sim.justice.arrest(guard,sim.npcs[1])
	check(sim.npcs[1].held==0 and sim.npcs[1].food==1,"a starving thief is warned, not jailed, and keeps a last ration")
	# Bribes need an unpaid guard with few scruples.
	var crooked:=-1
	for id in [18,19,20]:
		if Society.honesty({"id":id})<0.3: crooked=id
	check(crooked<0 or bribe(crooked),"an unpaid guard with few scruples can be bought")
	for id in [18,19,20]:
		if Society.honesty({"id":id})>=0.3: check(not bribe(id),sim.npcs[id].name+" cannot be bought")

	# A suspect who keeps moving is still caught, between turns.
	sim=scene([18,21,0])
	guard=sim.npcs[18]
	bandit=sim.npcs[21]
	bandit.merge({"food":0,"gold":3,"vitality":20.0},true)
	guard.merge({"gold":8,"pos":Vector2(600,600),"target":Vector2(600,600)},true)
	sim.society.learn(guard,{"deed":1,"kind":"robbery","actor":21,"victim":0,"day":sim.day,"source":0,"certainty":0.9,"hops":1,"settled":false,"told":[]})
	sim.approach(guard,"arrest",21)
	sim.cursor=0
	for i in 300:
		if bandit.held==0: bandit.target=Vector2(400 if int(i/20)%2==0 else 460,600)
		sim.advance(1.0/60.0,[],game.terrain)
	check(bandit.held>0 and guard.gold==8,"a guard catches a suspect who keeps moving")

func bribe(id: int) -> bool:
	var sim=scene([id,21,0])
	sim.npcs[id].gold=0
	sim.npcs[21].merge({"food":0,"gold":0,"vitality":20.0,"goal":RAID.duplicate()},true)
	sim.npcs[0].merge({"food":4,"gold":9,"vitality":50.0},true)
	sim.justice.rob(sim.npcs[21],sim.npcs[0])
	if sim.justice.charges(sim.npcs[id],21).is_empty(): sim.society.learn(sim.npcs[id],Society.belief(sim.npcs[0],sim.deeds).merged({"source":0,"certainty":0.9},true))
	sim.justice.arrest(sim.npcs[id],sim.npcs[21])
	return sim.npcs[21].held==0 and sim.npcs[id].gold==3

func prison() -> void:
	var sim=scene([21])
	var bandit: Dictionary=sim.npcs[21]
	bandit.merge({"held":sim.turn+Justice.SENTENCE*sim.ROUND,"food":0,"reserve":30.0},true)
	sim.markets[0].food=5
	var spot: Vector2=bandit.pos
	var before: int=sim.total("food")+sim.ledger.food_eaten
	for i in 60*60:
		sim.advance(1.0/60.0,[],game.terrain)
		if i==60*30: check(bandit.pos==spot and bandit.held>0,"a prisoner stays put")
	check(bandit.alive and bandit.reserve>30,"and is fed by the village")
	for i in 60*100: sim.advance(1.0/60.0,[],game.terrain)
	check(bandit.held==0 and bandit.pos!=spot,"then goes free")
	check(sim.total("food")+sim.ledger.food_eaten+sim.ledger.food_spoiled-sim.ledger.food_made==before,"with every ration accounted for")

func living() -> void:
	# Everyone gets one turn in the time a round of villagers takes.
	var round=Simulation.new()
	var turns: Dictionary={}
	var was: int=round.turn
	for i in 1171:
		var id: int=round.seats[round.cursor]
		round.advance(0.01,[],game.terrain)
		if round.turn!=was and id>=0: turns[id]=int(turns.get(id,0))+1
		was=round.turn
	check(turns.size()==24 and turns.values().max()<=2,"everyone gets a turn every 11.7 seconds")
	var sim=scene([18])
	var guard: Dictionary=sim.npcs[18]
	sim.markets[0].merge({"food":0,"gold":20},true)
	guard.gold=0
	guard.food=1
	var before: int=sim.total("gold")
	sim.justice.patrol(guard)
	check(guard.gold==1 and sim.markets[0].gold==19 and sim.total("gold")==before,"a village pays its guard from its own coins")
	sim.markets[0].gold=2
	sim.justice.patrol(guard)
	check(guard.gold==1,"a poor village cannot")
	var bandit: Dictionary=sim.npcs[21]
	put(bandit,Justice.CAMP,4)
	bandit.merge({"food":0,"gold":9,"reserve":20.0,"goal":{"kind":"lie_low","who":-2,"amount":0,"day":1}},true)
	sim.markets[4].food=9
	check(sim.society.candidates(bandit)[0].verb=="travel" and sim.justice.destination(bandit)!=Justice.CAMP,"a starving bandit with coins goes to a market")
	# The road is not tried again right after meeting a monster.
	var n: Dictionary=sim.npcs[2]
	put(n,Realm.VILLAGES[0].pos,0)
	n.merge({"food":0,"gold":9,"reserve":20.0},true)
	sim.markets[0].food=0
	sim.markets[1].food=9
	check(sim.society.candidates(n)[0].verb=="travel","someone starving seeks food in another village")
	sim.apply(n,"shelter",true)
	check(sim.society.candidates(n)[0].verb!="travel","but after fleeing a monster they look for food at home first")
	sim.turn+=Simulation.SCARE*sim.ROUND
	check(sim.society.candidates(n)[0].verb=="travel","and try the road again later")

func traveler() -> void:
	var sim=scene([21,-1])
	var bandit: Dictionary=sim.npcs[21]
	bandit.merge({"food":0,"gold":0,"goal":RAID.duplicate()},true)
	sim.traveler.merge({"food":3,"gold":10},true)
	var before:=coins(sim)
	sim.justice.rob(bandit,sim.traveler)
	check(sim.justice.demand=={"who":21,"kind":"rob"} and coins(sim)==before and sim.traveler.gold==10,"a bandit asks the Traveler first")
	check(not sim.society.suits(bandit,"rob",sim.traveler,RAID),"and only once a day")
	sim.justice.traveler_gives_in(21)
	check(sim.traveler.gold==7 and sim.traveler.food==2 and bandit.gold==3 and coins(sim)==before,"giving in costs a ration and three coins")
	sim.justice.traveler_refuses(21)
	check(sim.justice.hostile.has(21),"refusing means a fight")
	var blows:=0
	while not sim.justice.traveler_strikes(21,24) and blows<20: blows+=1
	check(blows==2 and bandit.alive and bandit.vitality>0 and not sim.justice.hostile.has(21),"a beaten bandit yields and lives")
	check(sim.traveler.gold==10 and sim.traveler.food==3 and coins(sim)==before,"and hands back what they took")
	check(Society.feel(bandit,-1,"fear")>=5.0,"and remembers the beating")
	sim.justice.hostile[21]=sim.turn+50
	check(sim.justice.traveler_falls_to(21)==5 and bandit.gold==5 and coins(sim)==before,"a Traveler who falls loses coins to the bandit, not to nowhere")
	falling()
	# A theft by the Traveler.
	sim=scene([18,0,-1])
	var guard: Dictionary=sim.npcs[18]
	sim.npcs[0].food=3
	sim.traveler.merge({"food":0,"gold":10},true)
	guard.facts.clear()
	sim.society.traveler_steals(sim.npcs[0])
	if sim.justice.charges(guard,-1).is_empty(): sim.society.learn(guard,{"deed":sim.deeds,"kind":"theft","actor":-1,"victim":0,"day":sim.day,"source":0,"certainty":0.9,"hops":1,"settled":false,"told":[]})
	check(sim.justice.wanted(guard)==-1,"a guard who knows the Traveler stole comes for them")
	sim.justice.arrest(guard,sim.traveler)
	check(sim.justice.demand.kind=="fine" and sim.justice.fine(guard)==Justice.FINE,"and asks for a fine")
	before=coins(sim)
	check(sim.justice.traveler_pays(18) and coins(sim)==before and sim.traveler.gold==7 and sim.justice.charges(guard,-1).is_empty(),"which settles the matter, with no coin lost")
	check(not sim.justice.traveler_pays(18),"and cannot be paid twice")

# Coins lost in a fight are a robbery like any other.
func falling() -> void:
	var sim=scene([21,18,-1])
	var bandit: Dictionary=sim.npcs[21]
	var guard: Dictionary=sim.npcs[18]
	guard.action="work" # Awake.
	bandit.merge({"food":0,"gold":0,"goal":RAID.duplicate()},true)
	sim.traveler.merge({"food":3,"gold":10},true)
	var before:=coins(sim)
	var deeds: int=sim.deeds
	sim.justice.traveler_refuses(21)
	sim.justice.traveler_falls_to(21)
	var row: Dictionary=sim.thefts.get(str(sim.deeds),{})
	check(sim.deeds==deeds+1 and row.get("victim")==-1 and row.get("gold")==5 and row.get("food")==0,"coins taken from a fallen Traveler are recorded as a robbery")
	check(sim.justice.wanted(guard)==21,"a guard who saw it goes after the bandit")
	bandit.vitality=20.0
	sim.justice.traveler_strikes(21,24)
	check(sim.traveler.gold==10 and sim.traveler.food==3 and coins(sim)==before,"beating the bandit later returns exactly those coins")
	bandit.gold+=5
	sim.justice.traveler_strikes(21,24)
	check(sim.traveler.gold==10,"but only once")
	sim.traveler.gold=0
	deeds=sim.deeds
	check(sim.justice.traveler_falls_to(21)==0 and sim.deeds==deeds,"a penniless Traveler is not robbed of anything")

func saves() -> void:
	var sim=scene([21,0])
	sim.npcs[21].merge({"food":0,"gold":0,"goal":RAID.duplicate(),"held":0},true)
	sim.npcs[0].merge({"food":4,"gold":9,"vitality":50.0},true)
	sim.justice.rob(sim.npcs[21],sim.npcs[0])
	sim.traveler.merge({"food":4,"gold":9,"pos":Vector2(450,620)},true)
	sim.justice.take(sim.npcs[21],sim.traveler)
	sim.npcs[21].held=sim.turn+40
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(JSON.stringify(sim.serialize()))) and copy.npcs[21].held==sim.npcs[21].held and copy.thefts==sim.thefts and copy.npcs[21].gold==sim.npcs[21].gold,"robberies and sentences survive a save")
	# A world saved before v0.9.
	var old: Dictionary=JSON.parse_string(JSON.stringify(sim.serialize()))
	old.npcs.resize(18)
	for n in old.npcs:
		n.erase("held")
		n.facts=n.facts.filter(func(f): return f.actor<18)
		for table in ["ties","bonds","relations"]:
			for key in n[table].keys():
				if int(key)>=18: n[table].erase(key)
	old.thefts={}
	copy=Simulation.new()
	check(copy.restore(old) and copy.npcs.size()==24 and copy.npcs[18].role=="guard" and copy.npcs[21].role=="bandit" and copy.npcs[0].gold==sim.npcs[0].gold,"a world from before v0.9 loads, and the newcomers arrive")
	for i in 60*30: copy.advance(1.0/60.0,[],game.terrain)
	check(copy.total_actions>30,"and carries on")
	old.npcs.resize(17)
	check(not Simulation.new().restore(old),"a save with missing villagers is still refused")
	var words: String=LocalLLM.describe({"role":"bandit","name":"Skerry"})
	check("outlaws" in words and "keep watch" in LocalLLM.describe({"role":"guard","name":"Hale"}),"the model is told what they do")
	check(["rob","arrest"].all(func(v): return LocalLLM.ACTIONS.has(v) and Society.VERBS.has(v)),"and may choose among the same actions")

# The real screen: a demand opens, and each answer works.
func panel() -> void:
	var sim=game.sim
	var bandit: Dictionary=sim.npcs[21]
	bandit.merge({"food":0,"gold":0},true)
	sim.traveler.merge({"food":3,"gold":10},true)
	sim.justice.rob(bandit,sim.traveler)
	game.show_demand()
	await process_frame
	check(game.modal=="demand" and game.demand_buttons.yes.is_visible_in_tree() and game.demand_buttons.no.is_visible_in_tree(),"the demand appears on screen with two answers")
	game.answer_demand(true)
	check(game.modal!="demand" and sim.traveler.gold==7 and sim.justice.demand.is_empty() and not game.demand_buttons.yes.is_visible_in_tree(),"giving in closes it")
	sim.justice.rob(bandit,sim.traveler)
	game.show_demand()
	game.close_modal()
	check(sim.justice.hostile.has(21) and game.in_combat() and game.modal!="demand","walking away is a refusal, and counts as combat")
	bandit.pos=game.player+Vector2(20,0)
	var health: int=game.hp
	for i in 40: game.update_bandits(1.0/60.0)
	check(game.hp<health,"an angry bandit lands blows")
	for i in 5:
		game.sword_timer=0.0
		game.attack()
	check(not sim.justice.hostile.has(21) and sim.traveler.gold==10,"and the player can beat them and get the coins back")
	# A bandit who starves in the middle of a fight.
	bandit.merge({"food":0,"reserve":0.0,"vitality":10.0,"pos":game.player+Vector2(20,0)},true)
	sim.intents.clear()
	sim.justice.hostile[21]=sim.turn+500
	sim.justice.demand={"who":21,"kind":"rob"}
	sim.cursor=21
	sim.clock=0.0
	sim.advance(0.65,[],game.terrain)
	health=game.hp
	game.hurt_timer=0.0
	game.update_bandits(1.5)
	check(not bandit.alive and game.hp==health,"a bandit who dies in a fight lands no more blows")
	check(not sim.justice.hostile.has(21) and sim.justice.demand.is_empty() and not game.in_combat(),"and the fight is over")
	for state in [{"alive":false,"held":0},{"alive":true,"held":99999}]:
		bandit.merge(state,true)
		sim.justice.hostile[21]=sim.turn+500
		game.blows[21]=0.0
		game.hurt_timer=0.0
		game.update_bandits(1.5)
		check(game.hp==health and not game.in_combat() and not game.blows.has(21),"nor does anyone "+("held" if bandit.alive else "dead"))

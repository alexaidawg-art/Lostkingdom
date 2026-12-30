extends SceneTree
## 30 days at 60 steps per second, as played. Usage: --script tests/longrun.gd -- --test --seed=1 [--days=30] [--socialize-every=18] [--choose-every=18] [--scarce=1]
## --socialize-every: every N seconds the next villager is told to socialize, as Qwen3 tends to choose.
## --choose-every: the same, but with a random pick from what the LLM would be offered.
## --scarce: every night all markets empty and half of everyone's food spoils. Deaths are then legitimate.
## Deaths are allowed. Dying with food in reach, or never getting a turn, is not.
const Simulation=preload("res://scripts/simulation.gd")
const MAX_WAIT:=90.0 # The longest road takes about 45 s on foot.
var problems:=0

func _initialize() -> void:
	call_deferred("run")

func option(key: String,fallback: int) -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"+key+"="): return int(a.get_slice("=",1))
	return fallback

func fail(description: String) -> void:
	problems+=1
	push_error("FAIL: "+description)

func run() -> void:
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	var sim=Simulation.new()
	sim.rng.seed=option("seed",1)
	var days:=option("days",30)
	var time:=0.0
	var longest:=0.0
	var last: Array[float]=[]
	var dead: Array[int]=[]
	var choosing:=option("choose-every",0)
	var every:=maxi(option("socialize-every",0),choosing)
	var scarce:=option("scarce",0)>0
	var today: int=sim.day
	var start_food: int=sim.total("food")
	var start_gold: int=sim.total("gold")
	var start_sacks: Array=[sim.total("wheat"),sim.total("flour")]
	var verbs: Dictionary={}
	var events: Dictionary={}
	var seen:=0
	var pick:=RandomNumberGenerator.new()
	pick.seed=option("seed",1)
	var next_proposal:=0.0
	var cursor:=0
	var most:=0
	var fewest:=99
	for n in sim.npcs: last.append(0.0)
	while sim.day<=days:
		var id: int=sim.seats[sim.cursor]
		var pockets: Array=[sim.npcs[id].food,sim.npcs[id].gold] if id>=0 else [0,0]
		var turn: int=sim.turn
		var actions: int=sim.total_actions
		sim.advance(1.0/60.0,game.enemies,game.terrain)
		time+=1.0/60.0
		if every>0 and time>=next_proposal:
			next_proposal+=every
			# Like the game: the next living villager who may socialize.
			for i in sim.npcs.size():
				var target: int=(cursor+i)%sim.npcs.size()
				var verb:="socialize"
				if choosing>0 and sim.npcs[target].alive:
					var offered: Array=sim.society.shortlist(sim.npcs[target]).keys()
					verb=offered[pick.randi_range(0,offered.size()-1)]
				if sim.propose_llm(target,verb):
					cursor=target+1
					break
		if scarce and sim.day!=today:
			today=sim.day
			for m in sim.markets:
				sim.ledger.food_spoiled+=int(m.food)
				m.food=0
			for person in sim.npcs:
				var lost: int=int(person.food)/2
				person.food-=lost
				sim.ledger.food_spoiled+=lost
		for i in mini(sim.noted-seen,sim.chronicle.size()):
			var line: String=sim.chronicle[-1-i]
			# "told" comes first: gossip quotes the other events.
			for kind in ["told","married","turned down","parted","was born","came of age","left everything","inherited","took over","settled in","robbed","arrested","fought off","fought","bribe","warned","asked","gave food","stole","accused","returned","innocent"]:
				if line.contains(kind):
					events[kind]=int(events.get(kind,0))+1
					break
		seen=sim.noted
		while last.size()<sim.npcs.size():
			last.append(time)
		for person in sim.npcs:
			if person.alive or dead.has(int(person.id)): continue
			dead.append(int(person.id))
			var reach: bool=person.end=="hunger" and (pockets[0]>0 or (sim.markets[person.village].food>0 and pockets[1]>=sim.food_price(person.village)))
			print("DEATH: day ",sim.day," ",person.name," (",person.role,", ",sim.family.age(person),") of ",person.end)
			if person.end=="hunger" and (reach or (every>0 and not scarce)): fail("%s starved on day %d with food in reach" % [person.name,sim.day])
		most=maxi(most,sim.npcs.size()-dead.size())
		fewest=mini(fewest,sim.npcs.size()-dead.size())
		if sim.turn==turn or id<0: continue
		if sim.total_actions!=actions: verbs[sim.npcs[id].action]=int(verbs.get(sim.npcs[id].action,0))+1
		var n: Dictionary=sim.npcs[id]
		if not n.alive:
			continue
		if sim.total_actions!=actions: last[id]=time
		longest=maxf(longest,time-last[id])
		if time-last[id]>MAX_WAIT:
			fail("%s made no decision for %d s at %s, target %s" % [n.name,int(MAX_WAIT),n.pos,n.target])
			last[id]=time
	print("LONGRUN: seed ",option("seed",1),", ",days," days, ",sim.npcs.size()-dead.size()," alive, ",sim.total_actions," actions, ",sim.llm_actions," from the LLM, longest wait ",snappedf(longest,.1)," s")
	# Nothing may appear or vanish except through the world's own rules.
	var food: int=start_food+sim.ledger.food_made-sim.ledger.food_eaten-sim.ledger.food_spoiled
	var gold: int=start_gold+sim.ledger.gold_made
	if sim.total("food")!=food: fail("food is not conserved: %d, expected %d" % [sim.total("food"),food])
	if sim.total("gold")!=gold: fail("gold is not conserved: %d, expected %d" % [sim.total("gold"),gold])
	for i in 2:
		var item: String=["wheat","flour"][i]
		var expected: int=start_sacks[i]+sim.ledger[item+"_made"]-sim.ledger[item+"_used"]
		if sim.total(item)!=expected: fail("%s is not conserved: %d, expected %d" % [item,sim.total(item),expected])
	if sim.ledger.flour_used<30: fail("the bread chain stopped: %d flour used" % sim.ledger.flour_used)
	var wealth: Dictionary={}
	for n in sim.npcs: wealth[n.role]=int(wealth.get(n.role,0))+n.gold
	print("CHAIN: ",sim.ledger," | coins ",wealth)
	for n in sim.npcs.slice(18): print("NEWCOMER: %s (%s) food %d gold %d energy %d vitality %d goal %s, %s" % [n.name,n.role,n.food,n.gold,n.reserve,n.vitality,n.goal.get("kind",""),"alive" if n.alive else "dead"])
	print("ACTIONS: ",verbs)
	var living: Array=sim.npcs.filter(func(n): return n.alive)
	print("FAMILIES: ",sim.npcs.size()," ever lived, ",fewest," to ",most," at once, ",living.filter(func(n): return n.partner>=0).size()/2," couples, ",living.filter(func(n): return n.role=="child").size()," children")
	if living.size()<12: fail("the kingdom is dying out")
	print("SOCIAL: ",events," | food ",sim.total("food")," gold ",sim.total("gold"))
	print("RESULT: ","passed" if problems==0 else "%d problems" % problems)
	game.queue_free()
	await process_frame
	quit(0 if problems==0 else 1)

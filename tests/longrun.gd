extends SceneTree
## 30 days at 60 steps per second, as played. Usage: --script tests/longrun.gd -- --test --seed=1 [--days=30] [--socialize-every=18]
## --socialize-every: every N seconds the next villager is told to socialize, as Qwen3 tends to choose.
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
	var every:=option("socialize-every",0)
	var next_proposal:=0.0
	var cursor:=0
	for n in sim.npcs: last.append(0.0)
	while sim.day<=days:
		var id: int=sim.cursor
		var turn: int=sim.turn
		var actions: int=sim.total_actions
		sim.advance(1.0/60.0,game.enemies,game.terrain)
		time+=1.0/60.0
		if every>0 and time>=next_proposal:
			next_proposal+=every
			# Like the game: the next living villager who may socialize.
			for i in sim.npcs.size():
				var target: int=(cursor+i)%sim.npcs.size()
				if sim.propose_llm(target,"socialize"):
					cursor=target+1
					break
		if sim.turn==turn: continue
		var n: Dictionary=sim.npcs[id]
		if not n.alive:
			if dead.has(id): continue
			dead.append(id)
			var affordable: bool=sim.markets[n.village].food>0 and n.gold>=sim.food_price(n.village)
			print("DEATH: day ",sim.day," ",n.name," food ",n.food," gold ",n.gold)
			if n.food>0 or affordable or every>0: fail("%s starved on day %d with food in reach" % [n.name,sim.day])
			continue
		if sim.total_actions!=actions: last[id]=time
		longest=maxf(longest,time-last[id])
		if time-last[id]>MAX_WAIT:
			fail("%s made no decision for %d s at %s, target %s" % [n.name,int(MAX_WAIT),n.pos,n.target])
			last[id]=time
	print("LONGRUN: seed ",option("seed",1),", ",days," days, ",18-dead.size()," alive, ",sim.total_actions," actions, ",sim.llm_actions," from the LLM, longest wait ",snappedf(longest,.1)," s")
	print("RESULT: ","passed" if problems==0 else "%d problems" % problems)
	game.queue_free()
	await process_frame
	quit(0 if problems==0 else 1)

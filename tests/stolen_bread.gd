extends SceneTree
## The stolen-bread benchmark. Only the starting conditions are set: Briarwick's market is empty and its
## fields are blighted, Tobyn is penniless and starving, Elara has a
## little food, Bram may have some, and how well they know each other varies.
## Whether anyone steals, sees, tells, accuses or forgives is up to the villagers.
## Usage: --script tests/stolen_bread.gd -- --test [--runs=24]
const Simulation=preload("res://scripts/simulation.gd")
const Terrain=preload("res://scripts/terrain.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var terrain=Terrain.new()
	root.add_child(terrain)
	await process_frame
	var runs:=24
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--runs="): runs=int(a.get_slice("=",1))
	var totals:={}
	var endings:={}
	var problems: Array=[]
	var best: Array=[]
	var complete:=0
	for seed in runs:
		var sim=Simulation.new()
		sim.rng.seed=seed
		var setup:=RandomNumberGenerator.new()
		setup.seed=seed
		sim.hour=[8.0,13.0,18.0,21.5][seed%4]
		sim.blight_village=0
		sim.markets[0].food=0
		for id in 3:
			var n: Dictionary=sim.npcs[id]
			n.food=3 if id==0 else setup.randi_range(0,3)
			for other in 3:
				if other!=id: n.relations[str(other)]=setup.randi_range(0,8)
		var tobyn: Dictionary=sim.npcs[2]
		tobyn.food=0
		tobyn.gold=0
		tobyn.goods=0
		tobyn.reserve=setup.randf_range(10,20)
		tobyn.hunger=1.0-tobyn.reserve/100.0
		var food: int=sim.total("food")
		var gold: int=sim.total("gold")
		while sim.day<5: sim.advance(0.1,[],terrain)
		var log: String="\n".join(sim.chronicle)
		var found:={"theft":"stole food" in log,"told":RegEx.create_from_string("told .* (took|Someone)").search(log)!=null,"accused":" accused " in log,"returned":"returned the food" in log,"false accusation":"innocent" in log,"asked":"asked" in log,"given":"gave food" in log}
		var grudge:=false
		for n in sim.npcs:
			for key in n.bonds:
				if sim.society.feel(n,int(key),"grudge")>=4: grudge=true
			for fact in n.facts:
				# Provenance: first-hand beliefs belong to people in that village; the rest name another source.
				if (fact.hops==0)!=(fact.source==n.id): problems.append("%s has a belief with no source: %s" % [n.name,fact])
		found["grudge"]=grudge
		for key in found: totals[key]=int(totals.get(key,0))+int(found[key])
		if sim.total("food")!=food+sim.ledger.food_made-sim.ledger.food_eaten-sim.ledger.food_spoiled: problems.append("food not conserved in run %d" % seed)
		if sim.total("gold")!=gold+sim.ledger.gold_made: problems.append("gold not conserved in run %d" % seed)
		var ending:="no theft"
		if found.theft: ending="stole; "+("accused"+(", food returned" if found.returned else ", not repaid") if found.accused else ("others found out" if found.told else "nobody found out"))
		endings[ending]=int(endings.get(ending,0))+1
		if found.theft and found.told and found.accused and found.grudge:
			complete+=1
			if best.is_empty(): best=[seed,sim.chronicle.duplicate()]
	print("BREAD: ",runs," runs | ",totals)
	print("BREAD: endings ",endings)
	print("BREAD: full chain (theft, word of mouth, accusation, grudge) in ",complete," of ",runs)
	if not best.is_empty():
		print("BREAD: example, run ",best[0])
		for line in best[1].slice(0,16): print("  ",line)
	for problem in problems.slice(0,5): push_error("FAIL: "+problem)
	if complete==0: push_error("FAIL: no run produced the whole chain")
	if endings.size()<2: push_error("FAIL: every run ended the same way")
	var ok: bool=problems.is_empty() and complete>0 and endings.size()>=2
	print("RESULT: ","passed" if ok else "failed")
	terrain.queue_free()
	await process_frame
	quit(0 if ok else 1)

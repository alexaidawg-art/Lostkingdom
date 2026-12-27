extends SceneTree
## Fast regressions: navigation, legitimate starvation, recoverable LLM failures, damaged saves.
const Simulation=preload("res://scripts/simulation.gd")
const Realm=preload("res://scripts/realm.gd")
const LocalLLM=preload("res://scripts/local_llm.gd")
const SAVE:="user://regression_test_save.json"
var passed:=0
var failed:=0
var failures: Array[String]=[]

func _initialize() -> void:
	call_deferred("run")

func check(value: bool,description: String) -> void:
	if value:
		passed+=1
		print("PASS: ",description)
	else:
		failed+=1
		push_error("FAIL: "+description)

func run() -> void:
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	navigation(game.terrain)
	starvation(game.terrain)
	starving_proposal()
	llm_failures(game)
	combat(game)
	model_files()
	saves(game)
	print("RESULT: ",passed," passed / ",failed," failed")
	game.queue_free()
	await process_frame
	quit(0 if failed==0 else 1)

# Preparing the model must never delete a file it does not own.
func model_files() -> void:
	const OTHER:="user://custom-model.gguf"
	write(OTHER,"someone else's model")
	LocalLLM._model_file()
	check(FileAccess.get_file_as_string(OTHER)=="someone else's model","other model files are left alone")
	DirAccess.remove_absolute(OTHER)

func combat(game) -> void:
	game.make_enemies()
	var e: Dictionary=game.enemies[9]
	# The player waits just outside the territory; the enemy must not shake at its edge.
	game.player=e.home+Vector2(0,330)
	e.pos=e.home+Vector2(0,270)
	var turns:=0
	var last:=Vector2.ZERO
	for i in 600:
		var before: Vector2=e.pos
		game.update_enemies(1.0/60)
		var step: Vector2=e.pos-before
		if step.dot(last)<0: turns+=1
		if step!=Vector2.ZERO: last=step
	check(turns<=2,"an enemy at the edge of its territory goes home without shaking (%d turns)" % turns)
	game.make_enemies()
	e=game.enemies[9]
	game.player=e.home+Vector2(60,0)
	game.hp=100
	game.hurt_timer=0.0
	check(game.in_combat(),"a nearby enemy counts as combat")
	for i in 180: game.update_enemies(1.0/60)
	check(game.hp<100 and e.pos.distance_to(game.player)>15,"an enemy still attacks, without standing inside the player")
	for other in game.enemies: other.hp=0
	check(not game.in_combat(),"combat ends when enemies are defeated")
	game.make_enemies()
	game.player=Realm.SPAWN
	game.hp=100
	var meshes: int=game.terrain.find_children("*","MeshInstance2D",true,false).size()
	check(meshes>20 and meshes<150,"scenery is baked into %d meshes" % meshes)

func arrives(sim,n: Dictionary,terrain,seconds: float) -> bool:
	for i in int(seconds*60):
		n.pos=sim.walk(n,65.0/60.0,terrain)
		if n.pos.distance_to(n.target)<=3: return true
	return false

func navigation(terrain) -> void:
	var sim=Simulation.new()
	var n: Dictionary=sim.npcs[2]
	var blocked: Array=[]
	for from in Realm.VILLAGES.size():
		for to in Realm.VILLAGES.size():
			if from==to: continue
			n.pos=Realm.VILLAGES[from].pos+Vector2(0,45)
			n.target=Realm.VILLAGES[to].pos+Vector2(0,45)
			if not arrives(sim,n,terrain,70): blocked.append([from,to,n.pos])
	check(blocked.is_empty(),"every village can be reached from every other "+str(blocked))
	for rect in terrain.obstacles:
		var c: Vector2=rect.get_center()
		for offset in [Vector2(0,1),Vector2(1,0),Vector2(1,1),Vector2(-1,1)]:
			n.pos=terrain.nearest_open(c-offset*110)
			n.target=terrain.nearest_open(c+offset*110)
			if not arrives(sim,n,terrain,12): blocked.append([c,offset,n.pos])
	check(blocked.is_empty(),"villagers walk round every building "+str(blocked))
	n.pos=Realm.VILLAGES[0].pos+Vector2(60,75)
	n.target=Realm.VILLAGES[0].pos+Vector2(110,75)
	check(arrives(sim,n,terrain,12) and terrain.passable(n.pos),"a target inside a house is moved outside")
	var a: Dictionary=sim.npcs[0]
	var b: Dictionary=sim.npcs[1]
	var start: Vector2=Realm.VILLAGES[0].pos
	a.pos=start; b.pos=start+Vector2(18,0)
	for i in 40:
		sim.apply(a,"socialize"); a.pos=a.target
		sim.apply(b,"socialize"); b.pos=b.target
	check(a.pos.distance_to(start)<60 and b.pos.distance_to(start)<60,"repeated chats do not drift across the village")
	# Safety net: even with no route at all, a villager gives up and decides again.
	var trapped=Simulation.new()
	var t: Dictionary=trapped.npcs[1]
	t.target=t.pos+Vector2(400,0)
	t.reserve=30.0; t.food=1; t.goods=0; t.fatigue=0.0
	for i in 18*4: trapped.advance(.65,[],Wall.new())
	check(t.alive and t.target.distance_to(t.pos)<400 and trapped.total_actions>0 and t.reserve>30,"unreachable targets are abandoned")

class Wall:
	func passable(_p: Vector2) -> bool: return true if _p==Vector2.INF else false
	func nearest_open(p: Vector2) -> Vector2: return p
	func detour(from: Vector2,_to: Vector2) -> Vector2: return from

func starvation(terrain) -> void:
	var sim=Simulation.new()
	for i in 1200:
		for m in sim.markets: m.food=0
		for n in sim.npcs: n.food=0
		sim.advance(.65,[],terrain)
	var dead:=0
	for n in sim.npcs:
		if not n.alive: dead+=1
	check(dead==sim.npcs.size(),"a famine with no food anywhere still kills (%d dead)" % dead)
	var poor=Simulation.new()
	var p: Dictionary=poor.npcs[1]
	for i in 1200:
		p.food=0; p.gold=0; p.goods=0
		poor.advance(.65,[],terrain)
	check(not p.alive,"a villager with no food, gold or goods still starves beside a stocked market")

# Penniless, starving and unable to buy: the LLM's favourite choice must not replace earning food.
func starving_proposal() -> void:
	var sim=Simulation.new()
	sim.hour=12.0
	# A farmer who must work for food, then a merchant with time to talk.
	for reserve in [10.0,20.0,80.0]:
		var id: int=0 if reserve<25 else 1
		var n: Dictionary=sim.npcs[id]
		n.reserve=reserve
		n.hunger=1.0-reserve/100.0
		n.fatigue=0.0
		n.food=0
		n.gold=0
		n.goods=0
		if id==1: n.food=3
		var proposed: bool=sim.propose_llm(id,"socialize")
		sim.decide(n,false)
		if reserve>=25: check(proposed and n.action=="socialize","a comfortable villager may follow the LLM")
		else: check(not proposed and n.action=="work","a starving farmer works for food despite the LLM (%s, energy %d)" % [n.action,reserve])

func llm_failures(game) -> void:
	var llm=game.llm
	var n: Dictionary=game.sim.npcs[0]
	var ok_body:='{"choices":[{"message":{"content":"{\\"action\\":\\"work\\",\\"dialogue\\":\\"Hello there.\\"}"}}]}'.to_utf8_buffer()
	llm.set_enabled(true)
	llm.pending_allowed=["work"]
	llm.pending_id=0
	llm.completed(HTTPRequest.RESULT_SUCCESS,200,PackedStringArray(),"not json".to_utf8_buffer())
	check(llm.enabled and llm.status()=="RETRYING","one invalid reply does not disable the LLM")
	check(not llm.ask(n,["work"],"Briarwick"),"background requests wait during the back-off")
	var first_wait: int=llm.retry_at-Time.get_ticks_msec()
	llm.completed(HTTPRequest.RESULT_CANT_CONNECT,0,PackedStringArray(),PackedByteArray())
	check(llm.enabled and llm.retry_at-Time.get_ticks_msec()>first_wait,"repeated failures back off for longer")
	for i in 80: llm.fail_soft("test")
	check(llm.enabled and llm.retry_at-Time.get_ticks_msec()<=LocalLLM.RETRY_MAX_MS and llm.cooling_down(),"back-off is capped")
	llm.force_loopback=true
	check(llm.ask(n,["work"],"Briarwick","Hello",true),"a player question can retry straight away")
	llm.request.cancel_request()
	llm.completed(HTTPRequest.RESULT_SUCCESS,200,PackedStringArray(),ok_body)
	check(llm.enabled and llm.failure_streak==0 and not llm.cooling_down(),"a good reply clears the back-off")
	llm.fail_hard("test")
	check(not llm.enabled,"an unusable model still switches off")
	game.toggle_llm()
	check(llm.enabled and not llm.cooling_down(),"the player can switch it back on")
	llm.set_enabled(false)

func write(path: String,text: String) -> void:
	var f:=FileAccess.open(path,FileAccess.WRITE)
	f.store_string(text)
	f.close()

func clean() -> void:
	for file in DirAccess.get_files_at("user://"):
		if file.begins_with(SAVE.get_file()): DirAccess.remove_absolute("user://"+file)

func saves(game) -> void:
	clean()
	game.save_path=SAVE
	game.debug_no_save=false
	game.gold=41
	check(game.save_game(false),"first save written")
	game.gold=42
	game.tools=3
	game.flour=2
	game.wheat=2
	check(game.sim.traveler_work("mill") and game.wheat==1 and game.flour==3,"the player mills a sack")
	check(game.save_game(false) and FileAccess.file_exists(SAVE+".bak"),"second save keeps a backup")
	var good:=FileAccess.get_file_as_string(SAVE)
	game.gold=0
	game.tools=0
	game.wheat=0
	game.sim.traveler_works_at=0
	check(game.load_game() and game.gold==42 and game.tools==3 and game.flour==3 and game.wheat==1 and game.load_notice.is_empty(),"healthy save loads normally")
	check(not game.sim.traveler_work("mill") and game.wheat==1,"reloading does not skip the wait between batches")
	check(game.sim.npcs[0].food is int and not "." in str(game.sim.npcs[0].gold),"whole numbers stay whole after loading")
	var damaged: String=good.left(int(good.length()/2.0))
	write(SAVE,damaged)
	game.gold=0
	check(game.load_game() and game.gold==41 and not game.load_notice.is_empty(),"truncated save falls back to the backup")
	check(FileAccess.get_file_as_string(SAVE+".unreadable-1")==damaged,"damaged save is preserved")
	check(game.save_game(false) and game.save_game(false) and FileAccess.get_file_as_string(SAVE+".unreadable-1")==damaged,"autosaves do not overwrite the damaged save")
	DirAccess.remove_absolute(SAVE)
	check(game.load_game(),"missing save falls back to the backup")
	var before: String=JSON.stringify(game.sim.serialize())
	var cases: Array=["","[]","{}",good.replace('"version":1','"version":99')]
	for edit in [["gold","lots"],["relics","all"],["dead",[[]]],["player",["x",1]],["sim",{}]]:
		var state: Dictionary=JSON.parse_string(good)
		state[edit[0]]=edit[1]
		cases.append(JSON.stringify(state))
	for edit in [["memory","none"],["memory",["Met Bram.",7]],["memory",[{}]],["relations",{"1":[]}],["relations",{"1":"friend"}],["relations",{"1":null}],["food",null],["pos",["a","b"]],["timer",{}],["action","fly"],["color","mud"]]:
		var state: Dictionary=JSON.parse_string(good)
		state.sim.npcs[17][edit[0]]=edit[1]
		cases.append(JSON.stringify(state))
	var state: Dictionary=JSON.parse_string(good)
	state.sim.markets[5].food="empty"
	cases.append(JSON.stringify(state))
	for number in ["1e999","-1e999"]:
		state=JSON.parse_string(good)
		state.sim.npcs[17].reserve="NUMBER"
		cases.append(JSON.stringify(state).replace('"NUMBER"',number))
	var bad:=0
	for text in cases:
		clean()
		write(SAVE,text)
		if game.load_game() or JSON.stringify(game.sim.serialize())!=before or not FileAccess.file_exists(SAVE+".unreadable-1") or game.save_blocked: bad+=1
	check(bad==0,"%d kinds of unusable save are rejected, kept, and leave the world untouched" % cases.size())
	# Relationships from a valid v1 save still load and still work.
	clean()
	state=JSON.parse_string(good)
	state.sim.npcs[0].relations={"1":3.0}
	state.sim.npcs[0].memory=["Shared news with Bram."]
	write(SAVE,JSON.stringify(state))
	check(game.load_game() and game.sim.npcs[0].relations["1"]==3 and game.sim.npcs[0].memory.size()==1,"valid relationships and memories load")
	# If the backup cannot be made, the existing save must not be replaced.
	clean()
	game.gold=41
	check(game.save_game(false),"save written before the backup failure")
	var original:=FileAccess.get_file_as_bytes(SAVE)
	DirAccess.make_dir_absolute(SAVE+".bak")
	game.gold=42
	check(not game.save_game(false) and FileAccess.get_file_as_bytes(SAVE)==original and not FileAccess.file_exists(SAVE+".tmp"),"a failed backup leaves the save untouched and is reported")
	DirAccess.remove_absolute(SAVE+".bak")
	# The new file is missing, so the backup succeeds and the final rename fails.
	check(not game.replace_save(SAVE+".tmp",SAVE) and FileAccess.get_file_as_bytes(SAVE)==original,"a failed replacement puts the old save back")
	check(game.save_game(false) and FileAccess.get_file_as_bytes(SAVE+".bak")==original,"saving works again afterwards")
	clean()
	game.debug_no_save=true

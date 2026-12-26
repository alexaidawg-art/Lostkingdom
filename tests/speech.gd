extends SceneTree
const Simulation=preload("res://scripts/simulation.gd")
const Speech=preload("res://scripts/speech.gd")
const LLM=preload("res://scripts/local_llm.gd")
var passed:=0
var failed:=0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool,label: String) -> void:
	if ok:
		passed+=1
		print("PASS: ",label)
	else:
		failed+=1
		push_error("FAIL: "+label)
class ThickWall:
	func speech_factor(_a: Vector2,_b: Vector2) -> float: return 0.5
# Every question the player asks must get an answer, or a stated reason why not.
func replies(game) -> void:
	var sim=game.sim
	var n: Dictionary=sim.npcs[1]
	for other in sim.npcs:
		if other.id!=1: other.pos=Vector2(3000,100)
	game.close_modal()
	game.player=n.pos+Vector2(30,0)
	n.reserve=90.0
	var ask:=func(text: String):
		game.open_speech()
		game.chat_input.text=text
		game.ask_npc()
	var fresh:=func():
		sim.speech.tick(60)
		sim.speech.clear()
		game.player_requests.clear()
	# As if the model had just started on this question.
	var thinking:=func():
		fresh.call()
		game.active_speech=sim.speak(-1,"Traveler",game.player,"What do you sell").duplicate()
		game.llm.pending_id=1
	var answered:=func() -> bool: return sim.speech.bubbles.has(1)
	fresh.call()
	sim.npc_speak(n,"A fair trade.")
	var before: int=sim.speech.sequence
	ask.call("What do you sell")
	check(sim.speech.sequence==before+2,"a villager who just spoke still answers (model off)")
	thinking.call()
	sim.speech.tick(6)
	sim.npc_speak(n,"A fair trade.")
	game.llm_answer(1,"work","I sell bread.")
	check(sim.speech.bubbles[1].text=="I sell bread.","a villager who just spoke still gives the model's answer")
	thinking.call()
	sim.speech.tick(90)
	game.llm_answer(1,"work","I sell cloth.")
	check(answered.call() and sim.speech.bubbles[1].text=="I sell cloth.","a slow answer still arrives")
	game.llm.set_enabled(true)
	thinking.call()
	game.llm.fail_soft("test")
	check(answered.call() and "stock phrase" in game.notice.text,"a failed model reply falls back to a simple answer, labelled as one")
	thinking.call()
	game.llm.fail_hard("test")
	check(answered.call(),"an unusable model falls back to a simple answer")
	game.llm.set_enabled(true)
	thinking.call()
	game.toggle_llm()
	check(answered.call(),"switching the model off mid-question still gives an answer")
	fresh.call()
	game.active_speech={}
	sim.speech.publish(0,"Elara",n.pos,"Hello","talk",sim.npcs)
	game.llm.set_enabled(true)
	game.active_speech=sim.speech.peek(1).duplicate()
	game.llm.fail_soft("test")
	check(not answered.call(),"failed background chatter stays quiet")
	fresh.call()
	game.llm.set_enabled(true)
	game.llm.busy=true
	for text in ["one","two","three"]: ask.call(text)
	check(game.player_requests.map(func(r): return r.event.text)==["one","two","three"],"questions asked while the model is busy queue in order")
	ask.call("four")
	ask.call("five")
	check(game.player_requests.size()==game.MAX_PLAYER_REQUESTS and answered.call(),"when the queue is full the oldest question gets a simple answer")
	game.llm.busy=false
	game.llm.set_enabled(false)
	before=sim.speech.sequence
	for i in 4: game.dispatch_player_request()
	check(game.player_requests.is_empty() and sim.speech.sequence==before+4,"every queued question is answered")
	fresh.call()
	n.reserve=10.0
	game.simple_reply(n,sim.speak(-1,"Traveler",game.player,"Hello"))
	check(not answered.call() and "urgent" in game.notice.text,"a villager in need does not answer, and the player is told")
	n.reserve=90.0
	# An answer to small talk that arrives too late neither speaks nor acts. One in time does both.
	fresh.call()
	sim.hour=12.0
	n.merge({"fatigue":0.0,"food":3,"hunger":0.1},true)
	var results: Array=[]
	for late in [true,false]:
		sim.llm_proposals.clear()
		var offered: Dictionary=sim.society.inner_state(n)
		var verb: String=offered.options.keys()[0]
		game.thought_targets=offered.targets
		game.active_speech={"speaker":1,"depth":0,"heard_until":sim.speech.time+(-1.0 if late else 5.0)}
		game.llm_answer(int(n.id),verb,"The harvest was good.")
		results.append(sim.llm_proposals.has(int(n.id)))
	check(results==[false,true],"an expired conversation leaves no action behind "+str(results))

func memories(terrain) -> void:
	var gift:="The traveler gave me a ration."
	for id in [0,1,2]:
		var sim=Simulation.new()
		sim.speech_terrain=terrain
		var n: Dictionary=sim.npcs[id]
		sim.donate(n)
		while sim.day<=3: sim.advance(1.0/20,[],terrain)
		check(n.memory.has(gift) and Simulation.salient(n.memory,3)[0]==gift,n.name+" still remembers a gift after three days of small talk")
	var full=Simulation.new()
	var m: Dictionary=full.npcs[0]
	full.donate(m)
	for i in 60: full.remember(m,"Heard Bram: rumor %d" % i)
	check(m.memory.size()==20 and m.memory.has(gift) and m.memory[0]=="Heard Bram: rumor 59","new events still enter a full memory, and a gift outlasts them")
	full.remember(m,"Heard Bram: rumor 59")
	check(m.memory.count("Heard Bram: rumor 59")==1,"repeated events are stored once")

func run() -> void:
	var sim=Simulation.new()
	var origin:=Vector2(100,100)
	for n in sim.npcs: n.pos=Vector2(2000,2000)
	sim.npcs[0].pos=origin+Vector2(40,0)
	sim.npcs[1].pos=origin+Vector2(100,0)
	sim.npcs[2].pos=origin+Vector2(200,0)
	sim.npcs[3].pos=origin+Vector2(300,0)
	sim.npcs[4].pos=origin+Vector2(10,0); sim.npcs[4].alive=false
	var event: Dictionary=sim.speak(-1,"Traveler",origin,"hello friend","whisper")
	check(event.listeners==[0] and sim.npcs[1].memory.is_empty() and sim.npcs[4].memory.is_empty(),"whisper reaches only living listeners within 2 tiles")
	check(sim.npcs[0].memory[0]=="Heard Traveler: hello friend","speech memory attributes the actual speaker")
	event=sim.speak(-1,"Traveler",origin,"bread is missing","talk")
	check(event.listeners==[0,1] and sim.npcs[2].memory.is_empty(),"talk reaches 6 tiles, not distant villagers")
	event=sim.speak(-1,"Traveler",origin,"help please","shout")
	check(event.listeners==[0,1,2] and sim.npcs[3].memory.is_empty(),"shout reaches 12 tiles, not the whole kingdom")
	sim.speech_terrain=ThickWall.new()
	event=sim.speak(-1,"Traveler",origin,"behind a wall","talk")
	check(event.listeners==[0],"wall attenuation reduces the audible range")
	sim.speech_terrain=null
	var relay: Dictionary=sim.npc_speak(sim.npcs[0],"I heard Traveler say help","talk",1)
	check(relay.listeners==[1] and sim.npcs[1].memory[0]=="Heard Elara: I heard Traveler say help" and not relay.listeners.has(0),"local NPC-to-NPC relay preserves attribution and excludes speaker")
	check(sim.npc_speak(sim.npcs[0],"spam").is_empty(),"speaker cooldown bounds chatter")
	check(sim.npc_speak(sim.npcs[2],"too many relays","talk",4).is_empty(),"conversation depth is bounded")
	sim.speech.tick(3.1)
	check(sim.speech.bubbles.is_empty() and not sim.speech.peek(1).is_empty(),"bubble expires at three seconds; hearing outlives display")
	sim.speech.tick(35)
	check(sim.speech.peek(1).is_empty(),"old inbox events expire")
	check(Speech.clean("one two three four five six seven eight nine ten eleven twelve thirteen").split(" ",false).size()==12,"speech limited to twelve words")
	check(Speech.clean("*laughs*")=="*laughs*","emotes are carried through as local speech events")
	for i in 30: sim.remember(sim.npcs[0],"heard "+str(i))
	check(sim.npcs[0].memory.size()==20,"short memory retains twenty events")
	var saved=JSON.parse_string(JSON.stringify(sim.serialize()))
	var restored=Simulation.new()
	check(restored.restore(saved) and restored.npcs[0].memory.size()==20 and restored.speech.bubbles.is_empty(),"v1 save format retains memories, not expired speech")
	check(not LLM.SYSTEM.contains("I must tend the fields"),"LLM prompt has no fixed reply to copy")
	var game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	game.llm.set_enabled(false)
	game.player=game.sim.npcs[0].pos
	game.open_speech()
	game.chat_input.text="Hello neighbor"
	game.ask_npc()
	check(game.modal=="" and game.sim.speech.bubbles.has(-1),"player speech closes the panel and creates a world bubble")
	check(not game.sim.speech.bubbles[-1].listeners.is_empty(),"player and NPC speech share the same delivery rules")
	# Actual map attenuation, rather than only the injected wall.
	var rect: Rect2=game.terrain.obstacles[0]
	var center:=rect.get_center()
	check(game.terrain.speech_factor(center-Vector2(50,0),center+Vector2(50,0))<1.0,"real building blocks some sound")
	replies(game)
	memories(game.terrain)
	print("RESULT: ",passed," passed / ",failed," failed")
	game.queue_free()
	await process_frame
	quit(0 if failed==0 else 1)

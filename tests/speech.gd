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
	print("RESULT: ",passed," passed / ",failed," failed")
	game.queue_free()
	await process_frame
	quit(0 if failed==0 else 1)

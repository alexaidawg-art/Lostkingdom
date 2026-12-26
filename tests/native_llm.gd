extends SceneTree
const Backend=preload("res://scripts/local_llm.gd")
const Simulation=preload("res://scripts/simulation.gd")
var results: Array[Dictionary]=[]
var failure: String=""
var backend
var sim

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	backend=Backend.new()
	root.add_child(backend)
	sim=Simulation.new()
	if not backend.native_supported or not backend.enabled:
		push_error("FAIL: native extension and model must be available and enabled")
		quit(1)
		return
	backend.answered.connect(func(id:int, action:String, sentence:String):
		results.append({"id":id,"action":action,"sentence":sentence}))
	backend.failed.connect(func(reason:String): failure=reason)
	# Two different villagers use the same real weights; constrain to different actions.
	var requests: Array=[{"id":0,"allowed":["work"],"message":"What are you growing?"},{"id":1,"allowed":["eat"],"message":"Are you hungry?"}]
	for item in requests:
		if not backend.ask(sim.npcs[item.id],item.allowed,"Briarwick",item.message):
			push_error("FAIL: could not schedule native inference")
			quit(1)
			return
		var goal: int=results.size()+1
		var deadline:=Time.get_ticks_msec()+120000
		while results.size()<goal and failure.is_empty() and Time.get_ticks_msec()<deadline:
			await process_frame
		if results.size()<goal:
			push_error("FAIL: native model failed or timed out: "+failure)
			quit(1)
			return
		var response: Dictionary=results[-1]
		if response.id!=item.id or not item.allowed.has(response.action) or response.sentence.length()<2 or str(response.sentence).split(" ",false).size()>12 or not str(response.sentence).right(1) in [".","!","?"]:
			push_error("FAIL: invalid native result: "+str(response))
			quit(1)
			return
		print("PASS: native villager ",response.id," ",response.action," / ",response.sentence," (",backend.last_ms,"ms)")
	if backend.native_parameters<100000000 or backend.generated!=2:
		push_error("FAIL: expected real model with >100M parameters and two completions")
		quit(1)
		return
	print("PASS: ",backend.native_parameters," parameters; reused one model for two distinct NPCs")
	backend.queue_free()
	await process_frame
	quit(0)

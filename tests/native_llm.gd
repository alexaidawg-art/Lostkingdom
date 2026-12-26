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
	# Different villagers use the same real weights; constrain to different actions.
	# A hungry merchant and a farmer exercise the contextual prompt, not only format.
	sim.npcs[1].reserve=20.0
	sim.npcs[1].food=2
	var requests: Array=[{"id":0,"allowed":["work"],"message":"What are you growing?"},{"id":1,"allowed":["eat"],"message":"Are you hungry?"},{"id":2,"allowed":["travel","socialize"],"message":"Where are you going?"},{"id":0,"allowed":["rest","work"],"message":"What is your name?"}]
	var latencies: Array[int]=[]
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
		latencies.append(backend.last_ms)
		print("PASS: native villager ",response.id," ",response.action," / ",response.sentence," (",backend.last_ms,"ms) | heard: ",item.message)
	if backend.native_parameters<500000000 or backend.native_parameters>1000000000 or backend.generated!=requests.size():
		push_error("FAIL: expected Qwen3-sized model (500M–1B parameters) and all completions")
		quit(1)
		return
	latencies.sort()
	print("PASS: ",backend.native_parameters," parameters; reused one model across ",requests.size()," requests; total request latency ms: ",latencies)
	backend.queue_free()
	await process_frame
	quit(0)

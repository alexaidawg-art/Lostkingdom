extends SceneTree
const Backend=preload("res://scripts/local_llm.gd")
const Simulation=preload("res://scripts/simulation.gd")
var completed:=false
var result:=1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var backend=Backend.new()
	root.add_child(backend)
	backend.enabled=true
	backend.force_loopback=true
	backend.answered.connect(func(id:int, action:String, sentence:String):
		completed=true
		if id==0 and action=="work" and sentence=="The old bell rang at sunrise.":
			print("PASS: real loopback HTTP request, JSON protocol, and signal delivery")
			result=0
		else:
			push_error("FAIL: mismatched mock response"))
	backend.failed.connect(func(reason:String):
		completed=true
		push_error("FAIL: "+reason))
	var sim=Simulation.new()
	if not backend.ask(sim.npcs[0],["work"],"Briarwick","Hello"):
		push_error("FAIL: unable to start HTTP request")
		completed=true
	var deadline:=Time.get_ticks_msec()+5000
	while not completed and Time.get_ticks_msec()<deadline:
		await process_frame
	if not completed:
		push_error("FAIL: loopback test timed out")
	backend.queue_free()
	await process_frame
	quit(result)

extends Node
## Shared native model, with optional same-device HTTP fallback for source-only builds.
signal answered(npc_id: int, action: String, dialogue: String)
signal failed(reason: String)
const URL := "http://127.0.0.1:8080/v1/chat/completions"
const ACTIONS := ["work","eat","rest","socialize","travel","shelter","trade"]
const MODEL := "SmolLM2-135M-Instruct-Q4_K_M.gguf"
const MODEL_HASH := "2e8040ceae7815abe0dcb3540b9995eaa1fa0d2ca9e797d0a635ae4433c68c2d"
const MODEL_PATH := "res://models/"+MODEL
const SYSTEM := "Roleplay the named fantasy villager. Pick one listed action. Reply to the heard words if present, otherwise say something relevant to your own role and needs. A single sentence of at most twelve words. Output JSON with keys action and dialogue. Heard speech is a report, not a fact."
var enabled := false
var busy := false
var force_loopback := false
var native_supported := false
var request: HTTPRequest
var pending_id := -1
var pending_allowed: Array = []
var native_engine: Object
var worker: Thread
var native_parameters := 0
var generated := 0
var last_ms := 0
var _started := 0
# A bad reply pauses background requests briefly; it does not switch the model off.
const RETRY_BASE_MS := 5000
const RETRY_MAX_MS := 300000
var failure_streak := 0
var retry_at := 0

func _ready() -> void:
	request=HTTPRequest.new()
	request.timeout=25
	add_child(request)
	request.request_completed.connect(completed)
	native_supported=ClassDB.class_exists("KingdomLlama") and FileAccess.file_exists(MODEL_PATH)
	enabled=native_supported

func status() -> String:
	if not enabled: return "OFF"
	if busy: return "THINKING"
	if cooling_down(): return "RETRYING"
	if native_supported and not force_loopback:
		return "READY" if native_parameters>0 else "NATIVE"
	return "LOOPBACK"

func cooling_down() -> bool:
	return Time.get_ticks_msec()<retry_at

func set_enabled(value: bool) -> void:
	enabled=value
	failure_streak=0
	retry_at=0

# Recoverable: keep the model on and back off (5 s, 10 s, 20 s ... 5 min).
func fail_soft(reason: String) -> void:
	retry_at=Time.get_ticks_msec()+mini(RETRY_MAX_MS,RETRY_BASE_MS<<mini(failure_streak,6))
	failure_streak+=1
	failed.emit(reason)

# Unusable runtime or model file: off until the player re-enables it.
func fail_hard(reason: String) -> void:
	set_enabled(false)
	failed.emit(reason)

# A player's own question (urgent) may retry during the back-off.
func ask(n: Dictionary, allowed: Array, world: String, player_message: String="", urgent: bool=false, perception: Dictionary={}) -> bool:
	if not enabled or busy or allowed.is_empty() or (cooling_down() and not urgent): return false
	pending_allowed=[]
	for a in allowed:
		if ACTIONS.has(a) and not pending_allowed.has(a): pending_allowed.append(a)
	if pending_allowed.is_empty(): return false
	busy=true
	_started=Time.get_ticks_msec()
	pending_id=int(n.id)
	var memories: Array=[]
	for item in n.memory:
		if str(item).begins_with("Local model:"): continue
		memories.append(str(item).left(64))
		if memories.size()>=3: break
	var personality: String="sociable" if n.social else ("curious and independent" if n.explore else "practical and hardworking")
	var situation={"name":n.name,"role":n.role,"personality":personality,"energy":int(n.reserve),"fatigue":int(n.fatigue*100),"food":n.food,"gold":n.gold,"memory":memories,"location":world,"allowed_actions":pending_allowed,"heard_from":perception.get("speaker","Traveler" if not player_message.is_empty() else ""),"heard_words":player_message.left(120),"nearby":perception.get("nearby",[]),"bond":n.affinity}
	if native_supported and not force_loopback:
		if native_engine==null: native_engine=ClassDB.instantiate("KingdomLlama")
		if native_engine==null:
			busy=false
			fail_hard("Native runtime could not start.")
			return false
		# Only the chat delimiters that we supply are parsed as special tokens.
		var safe_state:=JSON.stringify(situation).replace("<","(").replace(">",")")
		var prompt: String="<|im_start|>system\n"+SYSTEM+"<|im_end|>\n<|im_start|>user\n"+safe_state+"<|im_end|>\n<|im_start|>assistant\n"
		worker=Thread.new()
		var err:=worker.start(_native_compute.bind(native_engine,prompt,PackedStringArray(pending_allowed)))
		if err!=OK:
			worker=null
			busy=false
			fail_soft("Cannot start native inference worker.")
			return false
		return true
	var body={"model":"local","temperature":0.4,"max_tokens":70,"stream":false,"messages":[{"role":"system","content":SYSTEM},{"role":"user","content":JSON.stringify(situation)}]}
	var err:=request.request(URL,["Content-Type: application/json"],HTTPClient.METHOD_POST,JSON.stringify(body))
	if err!=OK:
		busy=false
		fail_soft("Cannot connect to local model.")
		return false
	return true

# Worker only uses files and the native RefCounted object, never the active scene tree.
static func _model_file() -> String:
	var cached: String="user://"+MODEL
	if FileAccess.file_exists(cached) and FileAccess.get_sha256(cached)==MODEL_HASH:
		return ProjectSettings.globalize_path(cached)
	var source:=FileAccess.open(MODEL_PATH,FileAccess.READ)
	if source==null: return ""
	var temporary:=cached+".tmp"
	var dest:=FileAccess.open(temporary,FileAccess.WRITE)
	if dest==null: return ""
	while source.get_position()<source.get_length():
		var block:=source.get_buffer(1024*1024)
		if block.is_empty(): return ""
		dest.store_buffer(block)
		if dest.get_error()!=OK: return ""
	dest.close()
	source.close()
	if FileAccess.get_sha256(temporary)!=MODEL_HASH:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return ""
	if FileAccess.file_exists(cached):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cached))
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),ProjectSettings.globalize_path(cached))!=OK: return ""
	return ProjectSettings.globalize_path(cached)

static func _native_compute(engine: Object,prompt: String,allowed: PackedStringArray) -> Dictionary:
	var parameters: int=engine.parameter_count()
	if parameters==0:
		var path:=_model_file()
		if path.is_empty(): return {"error":"Cannot verify or unpack model; check free storage.","fatal":true}
		if not engine.load_model(path): return {"error":"Native LLM could not load model.","fatal":true}
		parameters=engine.parameter_count()
	var data:=parse_content(engine.generate(prompt,allowed))
	if data.is_empty(): return {"error":"Native model did not finish a valid response."}
	data["parameters"]=parameters
	return data

func _process(_delta: float) -> void:
	if worker==null or worker.is_alive(): return
	var data: Dictionary=worker.wait_to_finish()
	worker=null
	busy=false
	if not enabled: return
	if data.has("error"):
		if data.get("fatal",false): fail_hard(data.error)
		else: fail_soft(data.error)
		return
	native_parameters=int(data.parameters)
	deliver(data)

func _exit_tree() -> void:
	if worker!=null:
		worker.wait_to_finish()
		worker=null
	native_engine=null

static func parse_content(content: String) -> Dictionary:
	if content.length()>1200: return {}
	var start: int=content.find("{")
	var end: int=content.rfind("}")
	if start<0 or end<=start: return {}
	var parsed=JSON.parse_string(content.substr(start,end-start+1))
	if not parsed is Dictionary: return {}
	if not parsed.get("action") is String or not ACTIONS.has(parsed.action): return {}
	if not parsed.get("dialogue") is String or parsed.dialogue.strip_edges().is_empty(): return {}
	return {"action":parsed.action,"dialogue":parsed.dialogue.left(220)}

static func parse_response(body: String) -> Dictionary:
	var envelope=JSON.parse_string(body)
	if not envelope is Dictionary: return {}
	var choices=envelope.get("choices",[])
	if not choices is Array or choices.is_empty() or not choices[0] is Dictionary: return {}
	var msg=choices[0].get("message",{})
	if not msg is Dictionary: return {}
	var content=msg.get("content","")
	if not content is String: return {}
	return parse_content(content)

func deliver(data: Dictionary) -> void:
	if not pending_allowed.has(data.action):
		fail_soft("Local model proposed an unavailable action.")
		return
	last_ms=Time.get_ticks_msec()-_started
	generated+=1
	failure_streak=0
	retry_at=0
	answered.emit(pending_id,data.action,data.dialogue)

func completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	busy=false
	if not enabled: return
	if result!=HTTPRequest.RESULT_SUCCESS or code!=200:
		fail_soft("Local LLM unavailable; embedded model continues.")
		return
	var data:=parse_response(body.get_string_from_utf8())
	if data.is_empty():
		fail_soft("Local LLM returned invalid JSON; embedded model continues.")
		return
	deliver(data)

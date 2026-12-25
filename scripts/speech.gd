extends RefCounted
## A local event bus: only recipients within the audible radius at emission receive a message.
const TILE:=24.0
const RADII:={"whisper":2.0*TILE,"talk":6.0*TILE,"shout":12.0*TILE}
const BUBBLE_SECONDS:=3.0
const HEARD_SECONDS:=35.0
const MAX_DEPTH:=3
const MAX_WORDS:=12
var time:=0.0
var sequence:=0
var bubbles: Dictionary={}
var inbox: Dictionary={}
var cooldown: Dictionary={}
var transmissions:=0

static func clean(message: String) -> String:
	var words:=message.replace("\n"," ").replace("\r"," ").replace("\t"," ").strip_edges().split(" ",false)
	var bounded: Array[String]=[]
	for word in words.slice(0,MAX_WORDS): bounded.append(str(word).left(20))
	var line: String=" ".join(bounded).left(120).strip_edges()
	return line

func tick(delta: float) -> void:
	time+=delta
	for id in bubbles.keys():
		if float(bubbles[id].expires)<=time: bubbles.erase(id)
	for id in inbox.keys():
		if float(inbox[id].heard_until)<=time: inbox.erase(id)

func hearable(origin: Vector2, listener: Vector2, volume: String, terrain=null) -> bool:
	var distance:=origin.distance_to(listener)
	var radius: float=RADII.get(volume,RADII.talk)
	if distance>radius: return false
	if terrain!=null and terrain.has_method("speech_factor"):
		radius*=terrain.speech_factor(origin,listener)
	return distance<=radius

func publish(speaker: int, name: String, origin: Vector2, text: String, volume: String, npcs: Array, terrain=null, depth: int=0, reply: bool=false) -> Dictionary:
	var line:=clean(text)
	if line.is_empty() or depth>MAX_DEPTH or not RADII.has(volume): return {}
	# The cooldown limits chatter. It must not swallow an answer someone is waiting for.
	if speaker>=0 and not reply and float(cooldown.get(speaker,0.0))>time: return {}
	sequence+=1
	var event:={"id":sequence,"speaker":speaker,"name":name,"origin":origin,"text":line,"volume":volume,"expires":time+BUBBLE_SECONDS,"heard_until":time+HEARD_SECONDS,"depth":depth,"listeners":[]}
	for n in npcs:
		var id: int=n.id
		if id==speaker or not n.alive or not hearable(origin,n.pos,volume,terrain): continue
		event.listeners.append(id)
		# This is a report of speech, not a fact about the world.
		inbox[id]=event
	bubbles[speaker]=event
	if speaker>=0: cooldown[speaker]=time+4.0
	transmissions+=1
	return event

func peek(id: int) -> Dictionary:
	var e: Dictionary=inbox.get(id,{})
	if not e.is_empty() and e.heard_until>time: return e
	return {}

func consume(id: int, event_id: int) -> void:
	if int(peek(id).get("id",-1))==event_id: inbox.erase(id)

func clear() -> void:
	bubbles.clear()
	inbox.clear()
	cooldown.clear()

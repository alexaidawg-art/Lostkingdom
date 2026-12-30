extends RefCounted

const ACTIONS := ["work","eat","rest","socialize","travel","shelter","trade"]
const FALLBACK := {
	"work":"The village needs my hands.",
	"eat":"I need a warm meal.",
	"rest":"Tomorrow can wait until dawn.",
	"socialize":"Come share a story with me.",
	"travel":"I wonder what lies beyond the road.",
	"shelter":"The shadows are not safe.",
	"trade":"A fair trade keeps us alive.",
	# The village mind was trained before these existed, so they always use the line here.
	"ask":"I must find someone who can spare some food.",
	"give":"Someone needs this food more than I do.",
	"steal":"Leave me be. I have nothing to say.",
	"confront":"I have a matter to settle with someone.",
	"rob":"Keep walking. You saw nothing.",
	"arrest":"Stand aside. I am looking for someone.",
	"propose":"There is something I must ask someone dear."
}
var tokens: Array = []
var vocab := {}
var feats := 10
var hidden := 48
var w1 := PackedFloat32Array()
var b1 := PackedFloat32Array()
var w2 := PackedFloat32Array()
var b2 := PackedFloat32Array()
var ready := false
var decisions := 0
var elapsed_usec := 0

func _init() -> void:
	var f := FileAccess.open("res://models/village_mind.json",FileAccess.READ)
	if f == null: return
	var d = JSON.parse_string(f.get_as_text())
	if not d is Dictionary: return
	tokens = d.tokens
	for i in tokens.size(): vocab[tokens[i]]=i
	feats = int(d.features)
	hidden = int(d.hidden)
	w1=decode(d.w1); b1=decode(d.b1); w2=decode(d.w2); b2=decode(d.b2)
	ready = w1.size()==(feats+2*tokens.size())*hidden and w2.size()==hidden*tokens.size() and b1.size()==hidden and b2.size()==tokens.size()

func decode(d: Dictionary) -> PackedFloat32Array:
	var bytes := Marshalls.base64_to_raw(d.data)
	var result := PackedFloat32Array()
	result.resize(bytes.size())
	for i in bytes.size():
		var x: int = bytes[i]
		if x > 127: x -= 256
		result[i] = x*float(d.scale)
	return result

func logits(context: Array, prev: int, last: int) -> PackedFloat32Array:
	var v := tokens.size()
	var h := PackedFloat32Array()
	h.resize(hidden)
	for j in hidden:
		var val: float = b1[j]+w1[(feats+prev)*hidden+j]+w1[(feats+v+last)*hidden+j]
		for i in feats:
			if context[i]: val += w1[i*hidden+j]
		h[j] = tanh(val)
	var out := b2.duplicate()
	for j in hidden:
		for k in v:
			out[k] += h[j]*w2[j*v+k]
	return out

func allowed(context: Array) -> Array:
	if context[3]: return ["shelter"]
	if context[0] and context[4]: return ["eat"]
	if context[1] or context[2]: return ["rest"]
	if context[0] and context[6]: return ["trade"]
	# The game is authoritative: NPCs cannot create food, trade nothing, or sleep in combat.
	var options := ["work","rest","socialize","travel"]
	if context[4]: options.append("eat")
	if context[5] or context[6]: options.append("trade")
	return options

func choose(context: Array) -> String:
	var begin := Time.get_ticks_usec()
	decisions += 1
	var options := allowed(context)
	var action: String = options[0]
	if ready:
		var out := logits(context,int(vocab["<bos>"]),int(vocab["<bos>"]))
		var best := -INF
		for a in options:
			var score: float = out[int(vocab["@"+a])]
			if score > best:
				best=score
				action=a
	else:
		if options.has("eat") and context[0]: action="eat"
		elif options.has("rest") and context[1]: action="rest"
		elif options.has("trade") and (context[5] or context[0]): action="trade"
		elif options.has("travel") and context[8]: action="travel"
		elif options.has("socialize") and context[7]: action="socialize"
	elapsed_usec += Time.get_ticks_usec()-begin
	return action

func speak(context: Array, action: String) -> String:
	if not ready or not vocab.has("@"+action): return FALLBACK.get(action,"The roads are long.")
	var prev: int = vocab["<bos>"]
	var last: int = vocab["@"+action]
	var words: Array[String] = []
	for i in 15:
		var out := logits(context,prev,last)
		var best := -INF
		var index := int(vocab["<eos>"])
		for k in tokens.size():
			if tokens[k]=="<bos>" or String(tokens[k]).begins_with("@"): continue
			if out[k]>best:
				best=out[k]
				index=k
		if tokens[index]=="<eos>": break
		words.append(tokens[index])
		prev=last
		last=index
		if tokens[index] in [".","?"]: break
	var line := " ".join(words).replace(" .",".").replace(" ?","?")
	if line.length()<8 or not (line.ends_with(".") or line.ends_with("?")):
		return FALLBACK.get(action,"The roads are long.")
	return line.substr(0,1).to_upper()+line.substr(1)

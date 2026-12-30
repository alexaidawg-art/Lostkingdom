extends RefCounted
## What villagers want, how they feel about each other, and what they believe happened.
## Everything here is decided by rules. The LLM only picks among options from candidates(), and its
## words never create a belief, a feeling or an item.
const Realm = preload("res://scripts/realm.gd")
const TRAVELER:=-1
const UNKNOWN:=-2
const ANYONE:=-3
const VERBS := ["ask","steal","give","confront","rob","arrest","propose"] # Actions done to a particular person.
const FEELINGS := ["trust","gratitude","fear","grudge"] # Friendship is npc.relations (npc.affinity for the Traveler).
const KINDS := ["theft","gift","repayment","refusal","return","robbery","arrest","marriage","birth","death"]
const TIES := ["robbery","arrest","theft","gift","repayment","refusal","return","trade","tool"] # What lasting memory counts.
const GOALS := ["store","save","explore","befriend","patrol","raid","lie_low"]
const REACH:=48.0
const SIGHT:=150.0
const MAX_PAST:=64
const MAX_FACTS:=16
const PATIENCE:=6 # Days before a villager gives up on a long-term goal and picks another.
const GRIEVANCE_DAYS:=6 # How long a theft is worth confronting someone about, and any news worth telling.
# Below this energy, with nothing to eat, survival decides and the LLM is not consulted.
const STARVING:=25.0
# Options scoring this close to the best are comparable, so the LLM may choose between them.
const COMPARABLE:=0.2
var owner: WeakRef # A plain reference would form a cycle and never be freed.
var sim:
	get: return owner.get_ref()

func _init(simulation) -> void:
	owner=weakref(simulation)

# --- Personality: fixed for life. The first inhabitants' comes from their id; children take after their parents.
static func honesty(n: Dictionary) -> float: return n.get("traits",{}).get("honesty",fmod(n.id*0.618+0.3,1.0))
static func generosity(n: Dictionary) -> float: return n.get("traits",{}).get("generosity",fmod(n.id*0.382+0.5,1.0))
static func courage(n: Dictionary) -> float: return n.get("traits",{}).get("courage",fmod(n.id*0.755+0.2,1.0))

func name_of(id: int) -> String:
	if id==TRAVELER: return "the Traveler"
	return "someone" if id<0 else str(sim.npcs[id].name)

static func capital(text: String) -> String:
	return text.left(1).to_upper()+text.substr(1)

# --- Relationships
static func friendship(n: Dictionary,who: int) -> int:
	return int(n.affinity) if who==TRAVELER else int(n.relations.get(str(who),0))

static func feel(n: Dictionary,who: int,kind: String) -> float:
	return float(n.bonds.get(str(who),{}).get(kind,0.0))

static func adjust(n: Dictionary,who: int,kind: String,amount: float) -> void:
	if who<TRAVELER or who==int(n.id): return
	var key:=str(who)
	if not n.bonds.has(key): n.bonds[key]={}
	n.bonds[key][kind]=clampf(feel(n,who,kind)+amount,-20.0 if kind=="trust" else 0.0,20.0)

static func opinion(n: Dictionary,who: int) -> float:
	return friendship(n,who)*0.5+feel(n,who,"trust")+feel(n,who,"gratitude")-feel(n,who,"grudge")*1.5-feel(n,who,"fear")*0.5

# --- Beliefs. Each remembers who it came from, how many mouths it passed through and how sure it is.
static func belief(n: Dictionary,deed: int) -> Dictionary:
	for fact in n.facts:
		if fact.deed==deed: return fact
	return {}

# Something happened. The people involved know, and so does anyone awake who can see it.
func witness(kind: String,actor: int,victim: int) -> void:
	sim.deeds+=1
	var fact:={"deed":sim.deeds,"kind":kind,"actor":actor,"victim":victim,"source":0,"hops":0,"certainty":1.0,"day":sim.day,"told":[],"settled":false}
	if kind in ["theft","robbery"]:
		for key in sim.thefts.keys():
			if sim.day-sim.thefts[key].day>GRIEVANCE_DAYS: sim.thefts.erase(key)
		sim.thefts[str(sim.deeds)]={"thief":actor,"victim":victim,"day":sim.day,"returned":false}
	var place: Vector2=sim.person(victim).pos
	for n in sim.npcs:
		if not n.alive: continue
		var id: int=n.id
		# Being handed something is noticed even while resting. Being robbed is not.
		var seen: bool=id==actor or (id==victim and kind!="theft") or (n.action!="rest" and n.pos.distance_to(place)<SIGHT and clear_view(n.pos,place))
		var copy: Dictionary=fact.duplicate(true)
		copy.source=id
		if id==victim and not seen:
			# They only notice the loss. Someone they already mistrust becomes a suspect, rightly or not.
			copy.actor=UNKNOWN
			for other in sim.npcs:
				if other.alive and other.id!=id and other.village==n.village and opinion(n,other.id)<=-5.0:
					copy.actor=int(other.id)
					copy.certainty=0.35
					break
			if copy.actor==UNKNOWN and near(n,sim.traveler) and opinion(n,TRAVELER)<=-5.0:
				copy.actor=TRAVELER
				copy.certainty=0.35
			learn(n,copy)
		elif seen: learn(n,copy)

func clear_view(a: Vector2,b: Vector2) -> bool:
	if sim.speech_terrain==null: return true
	for wall in sim.speech_terrain.obstacles:
		if sim.speech_terrain.crosses(a,b,wall): return false
	return true

# Adopts a belief if it is new, or more certain than what this villager believed before.
func learn(n: Dictionary,fact: Dictionary) -> bool:
	if fact.certainty<0.15: return false
	var known:=belief(n,fact.deed)
	var past: Array=n.past.filter(func(old): return old.deed==fact.deed) if known.is_empty() else []
	if not past.is_empty(): known=past[0] # Forgotten, but still recognized.
	# Too long ago to tell whether it was already counted.
	elif known.is_empty() and fact.hops>0 and fact.victim==n.id and fact.deed<=n.past_deed and tie(n,fact.actor,fact.kind)>0: return false
	if not known.is_empty():
		if fact.actor==UNKNOWN or (known.actor!=UNKNOWN and fact.certainty<=known.certainty): return false
		# The new account replaces the old one, along with the feelings it caused.
		react(n,known,-1.0)
		fact.told=[]
		n.facts.erase(known)
		n.past.erase(known)
	n.facts.push_front(fact)
	react(n,fact,1.0)
	if n.facts.size()>MAX_FACTS:
		var drop: int=n.facts.size()-1
		for i in range(n.facts.size()-1,0,-1):
			if weight(n,n.facts[i])<weight(n,n.facts[drop]): drop=i
		set_aside(n,n.facts.pop_at(drop))
	return true

# Details that leave recent memory are kept while others may still talk about them, only to recognize
# the same event and to correct it. They never reach a prompt, a goal or gossip.
func set_aside(n: Dictionary,fact: Dictionary) -> void:
	if fact.kind=="refusal": return # Nobody tells these.
	fact.told=[]
	n.past.push_front(fact)
	n.past.sort_custom(func(a,b): return a.deed>b.deed)
	while not n.past.is_empty() and (n.past.size()>MAX_PAST or sim.day-n.past[-1].day>GRIEVANCE_DAYS):
		n.past_deed=maxi(n.past_deed,int(n.past.pop_back().deed))

func weight(n: Dictionary,fact: Dictionary) -> float:
	var value: float={"marriage":1.2,"birth":1.2,"death":1.5,"robbery":3.5,"arrest":1.5,"theft":3.0,"gift":2.0,"repayment":1.0,"return":2.0,"refusal":0.5}[fact.kind]*fact.certainty
	if fact.actor==n.id or fact.victim==n.id: value*=3.0
	return value-0.05*(sim.day-fact.day)

func react(n: Dictionary,fact: Dictionary,sign: float) -> void:
	var actor: int=fact.actor
	if actor==UNKNOWN or actor==int(n.id): return
	var c: float=fact.certainty*sign
	var mine: bool=fact.victim==n.id
	if mine and fact.certainty>=0.5 and TIES.has(fact.kind): tally(n,fact,int(sign))
	if not mine and n.role=="bandit" and actor>=0 and sim.npcs[actor].role=="bandit": return # Honor among thieves.
	match fact.kind:
		"robbery":
			adjust(n,actor,"trust",(-6.0 if mine else -4.0)*c)
			adjust(n,actor,"grudge",(8.0 if mine else (3.0 if friendship(n,fact.victim)>=5 else 0.0))*c)
			adjust(n,actor,"fear",(6.0 if mine else 3.0)*(1.0-courage(n))*c)
		"arrest":
			if mine:
				adjust(n,actor,"fear",6.0*c)
				adjust(n,actor,"grudge",3.0*c)
			else: adjust(n,actor,"trust",1.5*c)
		"theft":
			adjust(n,actor,"trust",(-6.0 if mine else -4.0)*c)
			adjust(n,actor,"grudge",(10.0 if mine else (3.0 if friendship(n,fact.victim)>=5 else 0.0))*c)
			if not mine: adjust(n,actor,"fear",3.0*(1.0-courage(n))*c)
		"gift":
			adjust(n,actor,"trust",(3.0 if mine else 2.0)*c)
			if mine: adjust(n,actor,"gratitude",6.0*c)
		"repayment": adjust(n,actor,"trust",2.0*c) # Settles a debt; it must not start a new one.
		"refusal":
			if mine: adjust(n,actor,"grudge",2.0*c)
		"return":
			adjust(n,actor,"trust",(3.0 if mine else 2.0)*c)
			if mine: adjust(n,actor,"grudge",-8.0*c)

# --- Lasting memory: how often each person did something to this villager. Beliefs fade and are
# replaced by newer ones; this is small, and never forgotten.
static func tie(n: Dictionary,who: int,kind: String) -> int:
	return int(n.ties.get(str(who),{}).get(kind,0))

static func tally(n: Dictionary,fact: Dictionary,change: int) -> void:
	var key:=str(fact.actor)
	if not n.ties.has(key): n.ties[key]={}
	n.ties[key][fact.kind]=clampi(tie(n,fact.actor,fact.kind)+change,0,999)

func history(n: Dictionary,who: int,kind: String) -> String:
	var times:=tie(n,who,kind)
	var often: String="" if times==1 else (" twice" if times==2 else " %d times" % times)
	var did: String={"robbery":"has robbed you","arrest":"has arrested you","theft":"has taken food from you","gift":"has given you food","repayment":"has repaid you with food","return":"has given back what they took from you","refusal":"has refused you food","trade":"has traded with you","tool":"has given you a tool"}[kind]
	return "%s %s%s." % [capital(name_of(who)),did,often]

# Listeners take in a spoken belief. Each retelling is less certain, more so from someone mistrusted.
func tell(speaker: Dictionary,event: Dictionary,fact: Dictionary) -> void:
	for id in event.get("listeners",[]):
		if not fact.told.has(id): fact.told.append(id)
		var listener: Dictionary=sim.npcs[id]
		var copy: Dictionary=fact.duplicate(true)
		copy.source=int(speaker.id)
		copy.hops=int(fact.hops)+1
		copy.certainty=float(fact.certainty)*(0.4 if opinion(listener,speaker.id)<=-5.0 else 0.8)
		copy.told=[int(speaker.id)]
		copy.settled=false
		if id!=fact.actor and learn(listener,copy): sim.note("%s told %s: %s" % [speaker.name,listener.name,spoken(speaker,fact)])

# The belief this villager most wants to share with someone in earshot who has not heard it from them.
func gossip(n: Dictionary) -> Dictionary:
	var best: Dictionary={}
	var top:=0.0
	for fact in n.facts:
		if fact.kind=="refusal" or sim.day-fact.day>GRIEVANCE_DAYS: continue
		if fact.kind in ["theft","robbery"] and (fact.actor==n.id or (fact.actor!=UNKNOWN and fact.victim!=n.id and opinion(n,fact.actor)>=5.0)): continue # Own guilt, or covering for a friend.
		var audience:=0
		for other in sim.npcs:
			if other.alive and other.id!=n.id and other.id!=fact.actor and not fact.told.has(int(other.id)) and sim.speech.hearable(n.pos,other.pos,"talk",sim.speech_terrain): audience+=1
		if audience>0 and weight(n,fact)>top:
			top=weight(n,fact)
			best=fact
	return best

func spoken(n: Dictionary,fact: Dictionary) -> String:
	var actor:=name_of(fact.actor)
	var saw: bool=fact.hops==0 and fact.certainty>=1.0
	var mine: bool=fact.victim==n.id
	var victim: String="me" if mine else name_of(fact.victim)
	var line:=""
	match fact.kind:
		"theft":
			if fact.actor==UNKNOWN: return "Someone took my food! Did you see who?" if mine else "Someone took food from %s." % victim
			line="%s took %s" % [actor,"my food" if mine else "food from "+victim]
		"robbery": line="%s robbed %s" % [actor,victim]
		"arrest": line="%s arrested %s" % [actor,victim]
		"marriage": line="%s married %s" % [actor,victim]
		"birth": line="%s had a child, %s" % [actor,victim]
		"death": line="%s has died" % actor
		"gift": line="%s gave food to %s" % [actor,victim]
		"repayment": line="%s repaid %s with food" % [actor,victim]
		"return": line="%s returned what they took from %s" % [actor,victim]
		_: line="%s refused %s food" % [actor,victim]
	if mine and saw: return capital(line)+"."
	if saw: return "I saw it: "+line+"."
	return ("I think " if fact.hops==0 else "I heard ")+line+"."

# How the villager's own prompt and the dialogue panel describe a belief.
func recalled(n: Dictionary,fact: Dictionary) -> String:
	var me:=int(n.id)
	var actor: String="You" if fact.actor==me else capital(name_of(fact.actor))
	var victim: String="you" if fact.victim==me else name_of(fact.victim)
	var line:=""
	match fact.kind:
		"theft": line="%s took food from %s" % [actor,victim]+(" because you were starving" if fact.actor==me else "")
		"robbery": line="%s robbed %s" % [actor,victim]
		"arrest": line="%s arrested %s" % [actor,victim]
		"marriage": line="%s married %s" % [actor,victim]
		"birth": line="%s had a child, %s" % [actor,victim]
		"death": line="%s has died" % actor
		"gift": line="%s gave food to %s" % [actor,victim]
		"repayment": line="%s repaid %s with food" % [actor,victim]
		"return": line="%s gave back what they took from %s" % [actor,victim]
		_: line="%s refused %s food" % [actor,victim]
	if fact.hops>0: return "%s told you that %s." % [capital(name_of(fact.source)),line if fact.actor>=0 else line.left(1).to_lower()+line.substr(1)]
	if fact.actor!=me and fact.victim!=me: line+=". You saw it"
	elif fact.certainty<1.0: line+=". You only suspect it"
	return line+"."

# --- Goals. A long-term goal lasts until it is met; pressing troubles come first.
func current_goal(n: Dictionary) -> Dictionary:
	if n.role=="child": return {"kind":"grow","who":UNKNOWN,"amount":0,"day":sim.day}
	if n.food==0 and n.reserve<45: return {"kind":"survive","who":UNKNOWN,"amount":0,"day":sim.day}
	if n.role=="guard":
		var suspect: int=sim.justice.wanted(n)
		if suspect!=UNKNOWN: return {"kind":"arrest","who":suspect,"amount":0,"day":sim.day}
	for fact in n.facts:
		if fact.kind!="theft" or fact.victim!=n.id or fact.settled or sim.day-fact.day>GRIEVANCE_DAYS: continue
		if fact.actor==UNKNOWN: return {"kind":"find_thief","who":UNKNOWN,"amount":fact.deed,"day":fact.day}
		if fact.certainty>=0.5 and sim.person(fact.actor).alive: return {"kind":"confront","who":fact.actor,"amount":fact.deed,"day":fact.day}
	for key in n.bonds:
		var who:=int(key)
		if who>=0 and sim.npcs[who].alive and feel(n,who,"gratitude")>=5.0: return {"kind":"repay","who":who,"amount":0,"day":sim.day}
	var over: bool=not n.goal.is_empty() and sim.day-n.goal.day>PATIENCE
	if n.goal.is_empty() or over or met(n,n.goal):
		if not n.goal.is_empty() and met(n,n.goal): sim.remember(n,"Reached a goal: "+goal_text(n,n.goal)+".")
		n.goal=new_goal(n)
	return n.goal

func met(n: Dictionary,goal: Dictionary) -> bool:
	if goal.kind in ["patrol","raid","lie_low"]: return sim.justice.met(n,goal)
	match goal.kind:
		"store": return n.food>=goal.amount
		"save": return n.gold>=goal.amount
		"explore": return n.village==goal.who
		"befriend": return not sim.npcs[goal.who].alive or friendship(n,goal.who)>=goal.amount
	return true

func new_goal(n: Dictionary) -> Dictionary:
	if n.role in ["guard","bandit"]: return sim.justice.new_goal(n)
	# Occupation sets the usual goal; personality takes turns with it.
	var last: String=n.goal.get("kind","")
	if n.social and last!="befriend":
		var least: Dictionary={}
		for other in sim.npcs:
			if other.alive and other.role!="child" and other.id!=n.id and other.village==n.village and opinion(n,other.id)>-5.0 and friendship(n,other.id)<20 and (least.is_empty() or friendship(n,other.id)<friendship(n,least.id)): least=other
		if not least.is_empty(): return {"kind":"befriend","who":int(least.id),"amount":mini(20,friendship(n,least.id)+5),"day":sim.day}
	if last!="explore":
		var village: int=sim.family.company(n)
		if village>=0: return {"kind":"explore","who":village,"amount":0,"day":sim.day}
	if n.role=="wanderer" and last!="explore":
		return {"kind":"explore","who":(int(n.village)+1+sim.rng.randi_range(0,4))%Realm.VILLAGES.size(),"amount":0,"day":sim.day}
	if n.role=="farmer" and n.food<8: return {"kind":"store","who":UNKNOWN,"amount":8,"day":sim.day}
	return {"kind":"save","who":UNKNOWN,"amount":int(n.gold)+4,"day":sim.day}

func goal_text(n: Dictionary,goal: Dictionary) -> String:
	match goal.kind:
		"grow": return "grow up"
		"survive": return "find food before you starve"
		"find_thief": return "find out who took your food"
		"confront": return "confront %s about your stolen food" % name_of(goal.who)
		"repay": return "repay %s for their kindness" % name_of(goal.who)
		"arrest": return "stop %s, who is accused of a crime" % name_of(goal.who)
		"patrol": return "keep watch over "+Realm.VILLAGES[goal.who].name
		"raid": return "find food and coins in "+Realm.VILLAGES[goal.who].name
		"lie_low": return "stay out of sight for a while"
		"store": return "store %d rations of food" % goal.amount
		"save": return "save %d gold coins" % goal.amount
		"explore": return "visit "+Realm.VILLAGES[goal.who].name
		"befriend": return "become friends with "+name_of(goal.who)
	return "get through the day"

# --- Choices: what this villager could really do now, best first.
func candidates(n: Dictionary,danger: bool=false) -> Array:
	var context: Array=sim.context(n,danger)
	var legal: Array=sim.mind.allowed(context)
	# Danger, exhaustion, night and hunger that can be fixed at once leave no choice.
	if legal.size()==1: return [{"verb":legal[0],"who":UNKNOWN,"score":1.0,"why":""}]
	var goal:=current_goal(n)
	var market: Dictionary=sim.markets[n.village]
	var need: float=1.0-n.reserve/100.0
	var hungry: bool=goal.kind=="survive"
	var refuge: bool=hungry and n.reserve<STARVING and n.role!="farmer" and market.food<=0 and sim.food_refuge(n)>=0
	var harvest: bool=n.role=="farmer" and n.village!=sim.blight_village
	var options: Array=[]
	var add:=func(verb: String,score: float,why: String="",who: int=UNKNOWN) -> void:
		options.append({"verb":verb,"who":who,"score":score,"why":why})
	# Farmers eat from their own fields. Others can only forage, which often fails.
	var task: String=sim.job(n)
	var wage: float=0.95 if harvest or (n.role!="farmer" and task in ["bake","cook"]) else 0.66
	add.call("work",wage if hungry else 0.5+(0.1 if n.gold<4 else 0.0)+(0.15 if goal.kind in ["store","save"] else 0.0)+(0.15 if n.role!="farmer" and task in ["bake","mill","patrol"] else 0.0)-(0.2 if task=="lurk" else 0.0),"grow wheat" if harvest else ("tend the fields" if n.role=="farmer" else {"bake":"bake bread","mill":"mill flour","cook":"cook a plain meal","forage":"look for wild food","craft":"make tools to sell","patrol":"keep watch over the village","lurk":"watch the road"}[task]))
	add.call("rest",maxf(n.fatigue*0.75,0.6 if goal.kind=="lie_low" else 0.0),"recover your strength")
	var news:=gossip(n)
	var chat: float=0.35+(0.2 if n.social else 0.0)+(0.15 if not news.is_empty() else 0.0)+(0.15 if goal.kind=="befriend" else 0.0)+(0.3 if goal.kind=="find_thief" else 0.0)
	add.call("socialize",chat-(0.25 if n.action=="socialize" else 0.0)-(0.5 if hungry else 0.0),"ask who took your food" if goal.kind=="find_thief" else ("share news with neighbors" if not news.is_empty() else "talk with neighbors"))
	var trip: float=0.3+(0.2 if n.explore else 0.0)+(0.15 if goal.kind=="explore" else 0.0)-(0.2 if n.action=="travel" else 0.0)-(0.4 if n.food==0 and n.reserve<60 else 0.0)
	if n.role in ["guard","bandit"]: trip=sim.justice.trip(n,goal)
	# Setting out again at once would meet the same monster: people used to starve walking back and forth.
	if sim.scares.get(int(n.id),0)>sim.turn:
		trip=0.0
		refuge=false
	add.call("travel",0.97 if refuge else trip,"seek food in another village" if refuge else ("visit "+Realm.VILLAGES[goal.who].name if goal.kind in ["explore","patrol","raid"] else ("go back to the camp" if goal.kind=="lie_low" else "visit another village")))
	if legal.has("eat"): add.call("eat",0.4+need*0.6 if n.reserve<60 else 0.05,"eat one ration")
	if legal.has("trade"):
		var sells: float=0.4+(0.15 if n.role=="baker" else 0.0)+(0.1 if goal.kind=="save" else 0.0)+0.05*n.goods if sim.can_sell(n) else 0.0
		if sells>0.0 and hungry and market.food>0: sells=0.85 # The quickest way to a meal.
		if sim.can_buy_tool(n): sells=0.7
		var material: String=sim.supply(n)
		if sells==0.0 and material!="" and not hungry: sells=0.6
		var buys: float=0.45+need*0.3 if n.food<2 and context[6] else 0.0
		add.call("trade",maxf(sells,buys),"buy food" if buys>sells else ({"food":"sell bread","flour":"sell flour","wheat":"sell wheat","goods":"sell tools"}.get(sim.sale(n),"buy %s to work with" % material if material!="" else "buy a new tool")))
	people(n,goal,hungry,add)
	var habit: String=sim.mind.choose(context)
	for option in options:
		if option.verb==habit and not hungry: option.score+=0.12
	options.sort_custom(func(a,b): return a.score>b.score)
	return options

# Whether doing this to that person is possible and sensible right now.
func can(n: Dictionary,verb: String,other: Dictionary) -> bool:
	if sim.mind.allowed(sim.context(n)).size()==1: return false # Exhaustion, night or urgent hunger.
	return (near(n,other) or verb=="arrest") and suits(n,verb,other,current_goal(n))

func near(n: Dictionary,other: Dictionary) -> bool:
	return other.alive and other.id!=n.id and other.village==n.village and n.pos.distance_to(other.pos)<=260.0

func suits(n: Dictionary,verb: String,other: Dictionary,goal: Dictionary) -> bool:
	if verb=="propose": return sim.family.suits(n,other)
	if other.role=="child" and verb!="give": return false
	if verb in ["rob","arrest"]: return sim.justice.suits(n,verb,other,goal)
	match verb:
		"ask": return goal.kind=="survive" and other.food>=2 and not refused_today(n,other.id)
		# Nobody steals while they have food or coins to buy it.
		"steal": return goal.kind=="survive" and n.reserve<STARVING and other.food>=1
		# Nobody gives away their last ration.
		"give": return n.food>=2 and n.reserve>=40 and ((goal.kind=="repay" and goal.who==other.id) or (other.food==0 and other.reserve<40))
		"confront": return goal.kind=="confront" and goal.who==other.id
	return false

func people(n: Dictionary,goal: Dictionary,hungry: bool,add: Callable) -> void:
	sim.justice.options(n,goal,add)
	var donor: Dictionary={}
	var mark: Dictionary={}
	var needy: Dictionary={}
	for other in sim.npcs:
		if not near(n,other): continue
		if suits(n,"ask",other,goal) and (donor.is_empty() or opinion(n,other.id)>opinion(n,donor.id)): donor=other
		if suits(n,"steal",other,goal) and (mark.is_empty() or opinion(n,other.id)<opinion(n,mark.id)): mark=other
		if suits(n,"give",other,goal) and (needy.is_empty() or opinion(n,other.id)>opinion(n,needy.id)): needy=other
	if hungry:
		if not donor.is_empty(): add.call("ask",0.72+clampf(opinion(n,donor.id)*0.01,-0.2,0.2),"ask %s for food" % donor.name,int(donor.id))
		# Desperation against conscience.
		if not mark.is_empty():
			add.call("steal",0.55+(STARVING-n.reserve)/STARVING*0.45-honesty(n)*0.3-maxf(0.0,opinion(n,mark.id))*0.02+(0.1 if mark.action=="rest" else 0.0),"take food from %s" % mark.name,int(mark.id))
		return
	sim.family.options(n,add)
	if goal.kind=="repay" and near(n,sim.npcs[goal.who]) and suits(n,"give",sim.npcs[goal.who],goal): add.call("give",0.8,"repay %s with food" % name_of(goal.who),int(goal.who))
	elif not needy.is_empty(): add.call("give",0.35+generosity(n)*0.4+clampf(opinion(n,needy.id)*0.03,-0.6,0.3),"give food to %s, who is starving" % needy.name,int(needy.id))
	if goal.kind=="confront" and near(n,sim.person(goal.who)):
		add.call("confront",0.7+courage(n)*0.25-feel(n,goal.who,"fear")*0.04,"accuse %s of taking your food" % name_of(goal.who),int(goal.who))

func refused_today(n: Dictionary,who: int) -> bool:
	for fact in n.facts:
		if fact.kind=="refusal" and fact.actor==who and fact.victim==n.id and sim.day-fact.day<1: return true
	return false

# The few options close enough to the best for the LLM to choose between; only the best when starving.
func comparable(n: Dictionary,options: Array) -> Array:
	var result: Array=[]
	for option in options:
		if result.size()>=3 or option.score<options[0].score-COMPARABLE: break
		# Qwen3 would rather chat than help. With someone starving nearby, chatting is not an option.
		if option.verb=="socialize" and options.any(func(other): return other.verb=="give" and other.score>=options[0].score-COMPARABLE): continue
		if result.all(func(other): return other.verb!=option.verb): result.append(option)
		if n.reserve<STARVING: break
	return result

# The same options as {verb: reason}.
func shortlist(n: Dictionary) -> Dictionary:
	var result: Dictionary={}
	for option in comparable(n,candidates(n)): result[option.verb]=option.why
	return result

# --- Acting on another person. Every transfer moves existing items; none are created.
# Both sides remember an honest trade.
func traded(a: Dictionary,b: Dictionary) -> void:
	for pair in [[a,b],[b,a]]:
		if pair[0].id!=TRAVELER: tally(pair[0],{"actor":int(pair[1].id),"kind":"trade"},1)

static func transfer(from: Dictionary,to: Dictionary,item: String,amount: int) -> bool:
	if amount<=0 or not to.get("alive",true) or int(from[item])<amount: return false
	from[item]-=amount
	to[item]+=amount
	return true

# Kind people and friends share, and anyone finds it easier with plenty in store.
func willing(donor: Dictionary,asker: Dictionary) -> bool:
	return generosity(donor)*10.0+opinion(donor,asker.id)+(3.0 if asker.reserve<STARVING else 0.0)+(3.0 if donor.food>=6 else 0.0)>10.0

func act(n: Dictionary,verb: String,other: Dictionary) -> void:
	n.action=verb
	sim.total_actions+=1
	match verb:
		"ask":
			sim.npc_speak(n,"I am hungry, %s. Can you spare some food?" % other.name,"talk",0,true,true)
			var price: int=sim.food_price(n.village)
			if n.gold>=price and other.food>=2 and opinion(other,n.id)>-8.0:
				transfer(n,other,"gold",price)
				transfer(other,n,"food",1)
				adjust(n,other.id,"trust",1.0)
				adjust(other,n.id,"trust",1.0)
				traded(n,other)
				sim.npc_speak(other,"I will sell you a ration.","talk",1,true,true)
				sim.remember(n,"Bought food from %s." % other.name)
				sim.record("%s sold food to %s." % [other.name,n.name])
			elif other.food>=2 and willing(other,n):
				transfer(other,n,"food",1)
				witness("gift",other.id,n.id)
				sim.npc_speak(other,"Take this, %s. Eat." % n.name,"talk",1,true,true)
				sim.record("%s gave food to %s." % [other.name,n.name])
			else:
				witness("refusal",other.id,n.id)
				sim.npc_speak(other,"I do not trust you with my food." if feel(other,n.id,"trust")<=-3.0 else "I have none to spare.","talk",1,true,true)
				sim.record("%s refused to feed %s." % [other.name,n.name])
			sim.note("%s asked %s for food" % [n.name,other.name])
		"give":
			if n.food<2 or not transfer(n,other,"food",1): return
			var owed: bool=feel(n,other.id,"gratitude")>=5.0
			adjust(n,other.id,"gratitude",-20.0)
			witness("repayment" if owed else "gift",n.id,other.id)
			sim.npc_speak(n,"This is for you, %s." % other.name,"talk",0,true,true)
			sim.record("%s gave food to %s." % [n.name,other.name])
			sim.note("%s gave food to %s" % [n.name,other.name])
		"steal":
			if not transfer(other,n,"food",1): return
			witness("theft",n.id,other.id)
			# The journal reports what the village would notice, not who did it.
			sim.record("Food went missing from %s in %s." % [other.name,Realm.VILLAGES[n.village].name])
			sim.note("%s stole food from %s" % [n.name,other.name])
		"confront": confront(n,other)
		"rob": sim.justice.rob(n,other)
		"arrest": sim.justice.arrest(n,other)
		"propose": sim.family.propose(n,other)

func confront(n: Dictionary,other: Dictionary) -> void:
	var fact: Dictionary={}
	for item in n.facts:
		if item.kind=="theft" and item.actor==other.id and item.victim==n.id and not item.settled: fact=item
	if fact.is_empty(): return
	fact.settled=true
	sim.record("%s accused %s of theft." % [n.name,other.name])
	sim.note("%s accused %s" % [n.name,other.name])
	tell(n,sim.npc_speak(n,"%s, you took my food!" % other.name,"talk",0,true,true),fact)
	# The accused may have forgotten, so guilt comes from the record. Saves without one rely on memory.
	var record: Dictionary=sim.thefts.get(str(fact.deed),{})
	if other.id==TRAVELER:
		# The player answers for themselves: by giving it back, or not.
		sim.accuser=int(n.id)
		if not record.is_empty() and record.thief!=TRAVELER:
			fact.certainty=minf(fact.certainty,0.4)
			sim.note("the Traveler was innocent")
		return
	var guilty: bool=record.thief==other.id if not record.is_empty() else belief(other,fact.deed).get("actor",UNKNOWN)==other.id
	adjust(other,n.id,"fear",4.0*(1.0-courage(other)))
	if not guilty:
		adjust(other,n.id,"grudge",5.0)
		sim.npc_speak(other,"I took nothing from you!","talk",1,true,true)
		# A denial leaves doubt, but the accuser keeps the grudge.
		fact.certainty=minf(fact.certainty,0.4)
		sim.note("%s was innocent" % other.name if not record.is_empty() else "%s denied it" % other.name)
	elif record.get("returned",false):
		sim.npc_speak(other,"I already paid you back.","talk",1,true,true)
		sim.note("%s had already paid" % other.name)
	elif other.food>=2 and transfer(other,n,"food",1):
		if not record.is_empty(): record.returned=true
		witness("return",other.id,n.id)
		sim.npc_speak(other,"Forgive me. I was starving. Here.","talk",1,true,true)
		sim.record("%s gave back what they took from %s." % [other.name,n.name])
		sim.note("%s returned the food" % other.name)
	else:
		sim.npc_speak(other,"I was starving. I have nothing to give back.","talk",1,true,true)
		sim.note("%s could not repay" % other.name)

# --- The Traveler and one villager. The same transfers, witnesses and memories as between villagers.
func price_for_traveler(n: Dictionary) -> int:
	var regard:=opinion(n,TRAVELER)
	return maxi(1,sim.food_price(int(n.village))+(1 if regard<=-3.0 else (-1 if regard>=8.0 else 0)))

# Villagers keep two rations for themselves, and do not deal with people they despise.
func sells_to_traveler(n: Dictionary) -> bool:
	return n.alive and n.role!="child" and n.food>=3 and n.reserve>=40 and opinion(n,TRAVELER)>-8.0

func traveler_buys(n: Dictionary) -> bool:
	var price:=price_for_traveler(n)
	if not sells_to_traveler(n) or not transfer(sim.traveler,n,"gold",price): return false
	transfer(n,sim.traveler,"food",1)
	adjust(n,TRAVELER,"trust",0.5)
	traded(n,sim.traveler)
	sim.remember(n,"Sold food to the Traveler.")
	sim.record("%s sold food to the Traveler." % n.name)
	return true

func traveler_gives_tool(n: Dictionary) -> bool:
	if not transfer(sim.traveler,n,"goods",1): return false
	adjust(n,TRAVELER,"trust",2.0)
	adjust(n,TRAVELER,"gratitude",4.0 if n.role=="farmer" else 2.0)
	tally(n,{"actor":TRAVELER,"kind":"tool"},1)
	sim.remember(n,"The traveler gave me a tool.")
	sim.record("The traveler gave a tool to %s." % n.name)
	return true

func traveler_steals(n: Dictionary) -> bool:
	if n.role=="child" or not transfer(n,sim.traveler,"food",1): return false
	witness("theft",TRAVELER,int(n.id))
	sim.record("Food went missing from %s in %s." % [n.name,Realm.VILLAGES[n.village].name])
	sim.note("the Traveler stole food from %s" % n.name)
	return true

# Numbers of the thefts from this villager that the Traveler has not made good.
func owed_by_traveler(n: Dictionary) -> Array:
	return sim.thefts.keys().filter(func(key): return sim.thefts[key].thief==TRAVELER and sim.thefts[key].victim==n.id and not sim.thefts[key].returned)

func traveler_returns(n: Dictionary) -> bool:
	var owed:=owed_by_traveler(n)
	if owed.is_empty() or not transfer(sim.traveler,n,"food",1): return false
	sim.thefts[owed[0]].returned=true
	var fact:=belief(n,int(owed[0]))
	if not fact.is_empty(): fact.settled=true
	witness("return",TRAVELER,int(n.id))
	sim.record("The traveler gave back what they took from %s." % n.name)
	sim.note("the Traveler returned the food")
	return true

# --- What the LLM may know about this villager's inner life.
func inner_state(n: Dictionary,mentioned: String="") -> Dictionary:
	var ranked: Array=n.facts.duplicate()
	var relevance:=func(fact: Dictionary) -> float:
		var value:=weight(n,fact)
		for id in [fact.actor,fact.victim]:
			if id>=0 and id!=n.id and mentioned.containsn(name_of(id)): value+=5.0
		return value
	ranked.sort_custom(func(a,b): return relevance.call(a)>relevance.call(b))
	var facts: Array=[]
	var covered: Dictionary={}
	# Someone mentioned by name brings back what they did, even if the details are long forgotten.
	for key in n.ties:
		if not mentioned.containsn(name_of(int(key)).trim_prefix("the ")): continue
		for kind in ["robbery","theft","gift","tool","trade"]:
			if tie(n,int(key),kind)>0 and not ranked.any(func(fact): return fact.actor==int(key) and fact.kind==kind and fact.victim==n.id):
				facts.append(history(n,int(key),kind))
	for fact in ranked:
		if facts.size()>=3: break
		# Three gifts from one person are one memory, not three.
		if fact.victim==n.id and tie(n,fact.actor,fact.kind)>1:
			var event:="%d %s" % [fact.actor,fact.kind]
			if covered.has(event): continue
			covered[event]=true
			facts.append(history(n,fact.actor,fact.kind))
		else: facts.append(recalled(n,fact))
	# With room to spare, the oldest kindnesses and wrongs still count.
	for key in n.ties:
		for kind in ["robbery","theft","gift","tool"]:
			if facts.size()<3 and tie(n,int(key),kind)>0 and not n.facts.any(func(fact): return fact.actor==int(key) and fact.kind==kind and fact.victim==n.id) and not facts.has(history(n,int(key),kind)): facts.append(history(n,int(key),kind))
	facts=facts.slice(0,3)
	var goal:=current_goal(n)
	var options: Dictionary={}
	var targets: Dictionary={} # Who each option concerns, so a late answer cannot apply to someone else.
	for option in comparable(n,candidates(n)):
		options[option.verb]=option.why
		targets[option.verb]=option.who
	# Qwen3 answers unrelated questions with its goal, so in conversation a long-term one is mentioned
	# only if asked about. Hunger, debts and grievances always are.
	var private: bool=not mentioned.is_empty() and GOALS.has(goal.kind) and RegEx.create_from_string("(?i)\\b(goals?|plans?|planning|hopes?|hoping|dreams?|wish|want|going|doing|today|tomorrow)\\b").search(mentioned)==null
	return {"family":sim.family.told(n,mentioned),"goal":"" if private else goal_text(n,goal),"facts":facts,"people":attitudes(n),"options":options,"targets":targets,"sells_at":price_for_traveler(n) if sells_to_traveler(n) else 0}

func attitudes(n: Dictionary) -> Array:
	var lines: Array=[]
	var ids: Array=n.bonds.keys()
	ids.sort_custom(func(a,b): return absf(opinion(n,int(a)))>absf(opinion(n,int(b))))
	for key in ids:
		var who:=int(key)
		if who>=0 and not sim.npcs[who].alive: continue
		var person:=name_of(who)
		if feel(n,who,"grudge")>=4.0: lines.append("You hold a grudge against %s." % person)
		elif feel(n,who,"fear")>=2.0: lines.append("You are afraid of %s." % person)
		elif feel(n,who,"gratitude")>=4.0: lines.append("You are grateful to %s." % person)
		elif feel(n,who,"trust")<=-3.0: lines.append("You do not trust %s." % person)
		elif feel(n,who,"trust")>=4.0: lines.append("You trust %s." % person)
		if lines.size()>=2: break
	return lines

# --- Saves. Old saves have none of this; damaged values are rejected like any other.
static func migrate(n: Dictionary,deeds: int) -> void:
	# Earlier versions did not keep these, so anything up to now may already have been counted.
	if not n.has("past_deed"): n.past_deed=deeds
	if not n.has("met_day"): n.met_day=0
	if not n.has("held"): n.held=0 # Before v0.9.
	for key in ["wheat","flour"]:
		if not n.has(key): n[key]=0
	if n.get("role")=="merchant": n.role="baker" # Before v0.8.
	for key in [["bonds",{}],["facts",[]],["goal",{}],["past",[]]]:
		if not n.has(key[0]): n[key[0]]=key[1]
	if n.has("ties"): return
	n.ties={}
	# Before v0.6: start from the beliefs that are left. Damaged ones are rejected later by valid().
	if not n.facts is Array: return
	for fact in n.facts:
		if fact is Dictionary and KINDS.has(fact.get("kind")) and number(fact.get("actor")) and number(fact.get("victim")) and number(fact.get("certainty")) and int(fact.victim)==int(n.get("id",-1)) and int(fact.actor)!=UNKNOWN and fact.certainty>=0.5:
			tally(n,{"actor":int(fact.actor),"kind":fact.kind},1)

static func number(value) -> bool:
	return value is int or (value is float and is_finite(value))

# Returns the checked record, or null if it is damaged. Saves from before it existed are rebuilt from
# what thieves remember of their own deeds.
static func restore_thefts(data,rows: Array,deeds: int):
	var result: Dictionary={}
	if data==null:
		var accused: Array=[]
		var repaid: Array=[] # Newest first, by [thief, victim, deed].
		for n in rows:
			for fact in n.facts:
				if fact.kind=="theft" and fact.actor==n.id: result[str(fact.deed)]={"thief":fact.actor,"victim":fact.victim,"day":fact.day,"returned":false}
				if fact.kind=="theft" and fact.victim==n.id and fact.settled: accused.append(str(fact.deed))
				if fact.kind=="return" and not repaid.has([fact.actor,fact.victim,fact.deed]): repaid.append([fact.actor,fact.victim,fact.deed])
		for payment in repaid:
			var latest:=0
			for key in result:
				if result[key].thief==payment[0] and result[key].victim==payment[1] and int(key)<payment[2] and accused.has(key): latest=maxi(latest,int(key))
			if latest>0: result[str(latest)].returned=true
		# Accused, but whether it was repaid is unknown: keep no record rather than a wrong one.
		for key in accused:
			if result.has(key) and not result[key].returned: result.erase(key)
		return result
	if not data is Dictionary: return null
	for key in data:
		var row=data[key]
		if not str(key).is_valid_int() or int(key)<1 or int(key)>deeds or not row is Dictionary or not row.get("returned") is bool: return null
		for field in ["thief","victim","day"]:
			if not number(row.get(field)): return null
		if int(row.thief)<TRAVELER or int(row.thief)>=rows.size() or int(row.victim)<TRAVELER or int(row.victim)>=rows.size(): return null
		for field in ["food","gold"]:
			if row.has(field) and (not number(row[field]) or row[field]<0): return null
		result[str(key)]={"thief":int(row.thief),"victim":int(row.victim),"day":int(row.day),"returned":row.returned}
		for field in ["food","gold"]:
			if row.has(field): result[str(key)][field]=int(row[field])
	return result

static func valid(n: Dictionary,count: int,deeds: int) -> bool:
	for key in n.bonds:
		if not str(key).is_valid_int() or int(key)<TRAVELER or int(key)>=count or not n.bonds[key] is Dictionary: return false
		for kind in n.bonds[key]:
			if not FEELINGS.has(kind) or not number(n.bonds[key][kind]): return false
	for key in n.ties:
		if not str(key).is_valid_int() or int(key)<TRAVELER or int(key)>=count or not n.ties[key] is Dictionary: return false
		for kind in n.ties[key]:
			if not TIES.has(kind) or not number(n.ties[key][kind]) or n.ties[key][kind]<0: return false
			n.ties[key][kind]=int(n.ties[key][kind])
	if n.facts.size()>MAX_FACTS or n.past.size()>MAX_PAST: return false
	for fact in n.facts+n.past:
		if not fact is Dictionary or not KINDS.has(fact.get("kind")) or not fact.get("told") is Array or not fact.get("settled") is bool: return false
		for key in ["deed","actor","victim","source","hops","certainty","day"]:
			if not number(fact.get(key)): return false
			if key!="certainty": fact[key]=int(fact[key])
		if fact.actor<UNKNOWN or fact.actor>=count or fact.victim<(TRAVELER if fact.kind=="robbery" else 0) or fact.victim>=count or fact.source<0 or fact.source>=count or fact.deed>deeds: return false
		for i in fact.told.size():
			if not number(fact.told[i]): return false
			fact.told[i]=int(fact.told[i])
	if n.goal.is_empty(): return true
	if not GOALS.has(n.goal.get("kind")): return false
	for key in ["who","amount","day"]:
		if not number(n.goal.get(key)): return false
		n.goal[key]=int(n.goal[key])
	if n.goal.kind=="befriend": return n.goal.who>=0 and n.goal.who<count
	return not n.goal.kind in ["explore","patrol","raid"] or (n.goal.who>=0 and n.goal.who<Realm.VILLAGES.size())

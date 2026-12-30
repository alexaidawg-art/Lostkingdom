extends RefCounted
## Guards and bandits. They are ordinary people with the same needs, pockets, memory and feelings as any
## villager; only their work differs. Bandits rob when they lack food or coins. Guards act only on what
## they saw or were told.
const Realm = preload("res://scripts/realm.gd")
const Society = preload("res://scripts/society.gd")
const CAMP := Vector2(1520,1290)
# They follow the eighteen villagers. Ids are fixed, because personality comes from them.
const NEWCOMERS := [
	{"name":"Hale","role":"guard","home":1,"beat":[1,0],"color":"8fa3b8"},
	{"name":"Corin","role":"guard","home":4,"beat":[4,3],"color":"8fa3b8"},
	{"name":"Isolde","role":"guard","home":5,"beat":[5,2],"color":"8fa3b8"},
	{"name":"Skerry","role":"bandit","home":4,"color":"7d5a55"},
	{"name":"Brannoch","role":"bandit","home":4,"color":"7d5a55"},
	{"name":"Tamsin","role":"bandit","home":4,"color":"7d5a55"}
]
const FIRST := 18
const CRIMES := ["theft","robbery"]
const SENTENCE := 12 # A prisoner's own turns, about eight hours.
const WAGE_LIMIT := 8 # A village pays a guard only up to this many coins, and only while it has as many itself.
const PURSUIT := 400.0
const YIELD := 30.0 # Below this vitality anyone gives up. Nobody is beaten to death.
const FINE := 3
var owner: WeakRef
var sim:
	get: return owner.get_ref()
# None of these are saved; the people involved simply decide again.
var demand: Dictionary = {} # Someone is waiting for the Traveler's answer: {who, kind: "rob" or "fine"}.
var asked: Dictionary = {} # The day each of them last made a demand of the Traveler.
var hostile: Dictionary = {} # Bandits fighting the Traveler, and the turn at which they lose interest.

func _init(simulation) -> void:
	owner=weakref(simulation)

# Someone died: whatever they were fighting for or demanding ends with them.
func forget(id: int) -> void:
	hostile.erase(id)
	if demand.get("who",Society.UNKNOWN)==id: demand={}

static func newcomer(id: int) -> Dictionary:
	var who: Dictionary=NEWCOMERS[id-FIRST]
	var bandit: bool=who.role=="bandit"
	var p: Vector2=(CAMP if bandit else Realm.VILLAGES[who.home].pos)+Vector2.from_angle(id*TAU/3+0.5)*(26 if bandit else 60)
	var relations: Dictionary={}
	if bandit:
		for i in NEWCOMERS.size():
			if NEWCOMERS[i].role=="bandit" and FIRST+i!=id: relations[str(FIRST+i)]=10
	return {"id":id,"name":who.name,"role":who.role,"home":who.home,"village":who.home,"pos":p,"target":p,"hunger":0.2,"reserve":80.0,"vitality":100.0,"alive":true,"fatigue":0.1,"gold":5,"food":2,"goods":0,"wheat":0,"flour":0,"affinity":0,"social":false,"explore":false,"action":"rest","memory":[],"relations":relations,"bonds":{},"facts":[],"ties":{},"past":[],"past_deed":0,"met_day":0,"goal":{},"color":who.color,"timer":0.0,"held":0}

func reset() -> void:
	demand={}
	asked.clear()
	hostile.clear()

# --- What they want
# The two villages a guard walks between: their own, and the nearest other one.
static func rounds(n: Dictionary) -> Array:
	if n.id>=FIRST and n.id<FIRST+NEWCOMERS.size() and NEWCOMERS[n.id-FIRST].has("beat"): return NEWCOMERS[n.id-FIRST].beat
	var here: Vector2=Realm.VILLAGES[n.home].pos
	var others: Array=range(Realm.VILLAGES.size()).filter(func(v): return v!=n.home)
	others.sort_custom(func(a,b): return here.distance_squared_to(Realm.VILLAGES[a].pos)<here.distance_squared_to(Realm.VILLAGES[b].pos))
	return [n.home,others[0]]

func new_goal(n: Dictionary) -> Dictionary:
	if n.role=="guard":
		var beat:=rounds(n)
		return {"kind":"patrol","who":beat[1] if n.village==beat[0] else beat[0],"amount":0,"day":sim.day}
	if not needy(n): return {"kind":"lie_low","who":Society.UNKNOWN,"amount":0,"day":sim.day}
	# The three villages nearest the camp, avoiding those with a guard they fear.
	var near: Array=range(Realm.VILLAGES.size())
	near.sort_custom(func(a,b): return CAMP.distance_squared_to(Realm.VILLAGES[a].pos)<CAMP.distance_squared_to(Realm.VILLAGES[b].pos))
	near=near.slice(0,4)
	var calm: Array=near.filter(func(v): return not sim.npcs.any(func(g): return g.role=="guard" and g.alive and g.village==v and Society.feel(n,g.id,"fear")>=4.0))
	if not calm.is_empty(): near=calm
	return {"kind":"raid","who":near[sim.rng.randi_range(0,near.size()-1)],"amount":0,"day":sim.day}

# Bandits rob because they are short of food or coins, not because they are bandits. With enough coins they buy.
static func needy(n: Dictionary) -> bool:
	return n.gold<3 or (n.food==0 and n.gold<8)

func met(n: Dictionary,goal: Dictionary) -> bool:
	match goal.kind:
		"patrol": return n.village==goal.who and sim.day>goal.day
		"raid": return not needy(n)
	return needy(n) and sim.day>goal.day # Lying low ends when supplies do, but never the same day.

func at_camp(n: Dictionary) -> bool:
	return n.pos.distance_to(CAMP)<90.0

# How much a guard or bandit wants to be on the road.
func trip(n: Dictionary,goal: Dictionary) -> float:
	match goal.kind:
		# Nobody can eat coins: a hungry bandit goes where there is something to buy.
		"survive": return 0.97 if n.role=="bandit" and shop(n)>=0 and not in_village(n,shop(n)) else 0.1
		"patrol": return 0.8 if n.village!=goal.who and sim.day>goal.day else 0.1
		"raid": return 0.1 if in_village(n,goal.who) else 0.8
		"lie_low": return 0.1 if at_camp(n) else 0.8
	return 0.2

func in_village(n: Dictionary,village: int) -> bool:
	return n.village==village and n.pos.distance_to(Realm.VILLAGES[village].pos)<=260.0

# The nearest village with food this person can pay for, or -1.
func shop(n: Dictionary) -> int:
	var best:=-1
	for i in Realm.VILLAGES.size():
		if sim.markets[i].food<=0 or n.gold<sim.food_price(i): continue
		if best<0 or n.pos.distance_squared_to(Realm.VILLAGES[i].pos)<n.pos.distance_squared_to(Realm.VILLAGES[best].pos): best=i
	return best

func destination(n: Dictionary) -> Vector2:
	if n.food==0 and n.reserve<45 and shop(n)>=0: return Realm.VILLAGES[shop(n)].pos+Vector2(0,45)
	if n.role=="bandit" and n.goal.get("kind","")!="raid": return CAMP
	return Realm.VILLAGES[int(n.goal.who)].pos+Vector2(0,45) if n.goal.get("kind","") in ["patrol","raid"] else Vector2.INF

# --- Crimes a guard knows of, saw or was told about, and that nobody has answered for.
# Suspicion comes from the guard's own beliefs. Whether a crime has been put right is bookkeeping shared by
# the whole world (`thefts`), so nobody is punished twice for the same deed by guards who have not met.
func charges(guard: Dictionary,who: int) -> Array:
	return guard.facts.filter(func(fact): return CRIMES.has(fact.kind) and fact.actor==who and fact.actor!=guard.id and fact.certainty>=0.5 and not fact.settled and sim.day-fact.day<=Society.GRIEVANCE_DAYS and not sim.thefts.get(str(fact.deed),{}).get("returned",false))

func in_range(n: Dictionary,other: Dictionary) -> bool:
	return other.alive and other.id!=n.id and n.pos.distance_to(other.pos)<=PURSUIT

# The nearest person this guard should go after now, or UNKNOWN.
func wanted(guard: Dictionary) -> int:
	var best:=Society.UNKNOWN
	var closest:=INF
	for fact in guard.facts:
		if not CRIMES.has(fact.kind) or fact.actor==Society.UNKNOWN or fact.actor==guard.id: continue
		var other: Dictionary=sim.person(fact.actor)
		var d: float=guard.pos.distance_to(other.pos)
		if d>=closest or not in_range(guard,other) or other.held>0 or charges(guard,fact.actor).is_empty(): continue
		if fact.actor==Society.TRAVELER and asked.get(int(guard.id),0)==sim.day: continue
		closest=d
		best=int(fact.actor)
	return best

func guard_near(n: Dictionary) -> bool:
	return sim.npcs.any(func(g): return g.role=="guard" and g.alive and g.action!="rest" and g.pos.distance_to(n.pos)<Society.SIGHT)

func suits(n: Dictionary,verb: String,other: Dictionary,goal: Dictionary) -> bool:
	if verb=="arrest": return n.role=="guard" and goal.kind=="arrest" and goal.who==other.id and in_range(n,other)
	if n.role!="bandit" or not goal.kind in ["raid","survive"] or not needy(n) or other.role in ["bandit","guard","child"] or other.held>0: return false
	if other.food<2 and other.gold<1: return false # Not worth it, and nobody loses their last ration.
	if other.id==Society.TRAVELER and asked.get(int(n.id),0)==sim.day: return false
	# Kindness and a beating are both remembered.
	if sim.society.opinion(n,other.id)>=4.0 or Society.feel(n,other.id,"fear")>=5.0: return false
	return not n.facts.any(func(fact): return fact.kind=="robbery" and fact.actor==n.id and fact.victim==other.id and fact.day==sim.day)

func options(n: Dictionary,goal: Dictionary,add: Callable) -> void:
	if goal.kind=="arrest":
		add.call("arrest",0.98,"stop %s, who is accused of a crime" % sim.society.name_of(goal.who),int(goal.who))
		return
	if n.role!="bandit": return
	var mark: Dictionary={}
	for other in sim.npcs+[sim.traveler]:
		if not sim.society.near(n,other) or not suits(n,"rob",other,goal): continue
		if mark.is_empty() or worth(other)>worth(mark): mark=other
	if mark.is_empty(): return
	var nerve: float=0.8+(0.1 if goal.kind=="survive" else 0.0)-(0.6*(1.0-Society.courage(n)) if guard_near(n) else 0.0)
	add.call("rob",nerve,"rob "+sim.society.name_of(mark.id),int(mark.id))

static func worth(n: Dictionary) -> int:
	return mini(3,int(n.gold))+(2 if n.food>=2 else 0)

# --- Robbery
func rob(n: Dictionary,other: Dictionary) -> void:
	if other.id==Society.TRAVELER:
		# The player answers for themselves.
		asked[int(n.id)]=sim.day
		demand={"who":int(n.id),"kind":"rob"}
		sim.npc_speak(n,"Your food or your coins, Traveler!","talk",0,true,true)
		return
	sim.npc_speak(n,"Your food or your coins, %s!" % other.name,"talk",0,true,true)
	if other.action!="rest" and other.vitality>60 and other.reserve>40 and Society.courage(other)>0.7:
		hurt(n,20)
		Society.adjust(n,other.id,"fear",3.0)
		Society.adjust(other,n.id,"grudge",4.0)
		sim.remember(other,"Fought off %s, a robber." % n.name)
		sim.npc_speak(other,"Get away from me, thief!","shout",1,true,true)
		sim.record("%s fought off a robber in %s." % [other.name,Realm.VILLAGES[n.village].name])
		sim.note("%s fought off %s" % [other.name,n.name])
		flee(n)
		return
	take(n,other)
	# A cry for help carries far. Whoever hears it knows only what was said.
	sim.society.tell(other,sim.npc_speak(other,"Help! %s robbed me!" % n.name,"shout",1,true,true),Society.belief(other,sim.deeds))
	if not needy(n) or guard_near(n): flee(n)

func take(n: Dictionary,other: Dictionary) -> void:
	var food: int=1 if other.food>=2 else 0
	var coins: int=mini(3,int(other.gold))
	Society.transfer(other,n,"food",food)
	Society.transfer(other,n,"gold",coins)
	sim.society.witness("robbery",int(n.id),int(other.id))
	sim.thefts[str(sim.deeds)].merge({"food":food,"gold":coins},true)
	sim.record("%s robbed %s in %s." % [n.name,other.name,Realm.location_name(n.pos)])
	sim.note("%s robbed %s" % [n.name,other.name])

func flee(n: Dictionary) -> void:
	n.goal={"kind":"lie_low","who":Society.UNKNOWN,"amount":0,"day":sim.day}
	n.action="travel"
	n.target=CAMP

static func hurt(n: Dictionary,amount: float) -> void:
	n.vitality=maxf(minf(n.vitality,10.0),n.vitality-amount)

# --- Arrest
func arrest(guard: Dictionary,other: Dictionary) -> void:
	var known:=charges(guard,other.id)
	if known.is_empty(): return
	if other.id==Society.TRAVELER:
		asked[int(guard.id)]=sim.day
		demand={"who":int(guard.id),"kind":"fine"}
		sim.npc_speak(guard,"Halt, Traveler. You are accused of theft.","talk",0,true,true)
		return
	if known.all(func(fact): return fact.kind=="theft"):
		# Whoever stole a ration while starving gives back what they can, and is not locked up.
		var paid:=0
		for fact in known: paid+=restore(guard,other,fact)
		Society.adjust(other,guard.id,"fear",2.0)
		sim.npc_speak(guard,"That was not yours, %s. Do not do it again." % other.name,"talk",0,true,true)
		sim.record("%s made %s answer for stolen food." % [guard.name,other.name])
		sim.note("%s warned %s%s" % [guard.name,other.name,"" if paid>0 else ", who had nothing left"])
		return
	# An unpaid guard with few scruples can be bought.
	if Society.honesty(guard)<0.3 and guard.gold<4 and other.gold>=3:
		Society.transfer(other,guard,"gold",3)
		for fact in known: fact.settled=true
		sim.npc_speak(guard,"I saw nothing. Go.","whisper",0,true,true)
		sim.note("%s took a bribe from %s" % [guard.name,other.name])
		flee(other)
		return
	if other.vitality>YIELD and sim.rng.randf()<Society.courage(other)*0.6:
		hurt(other,25)
		hurt(guard,10)
		sim.note("%s fought %s" % [other.name,guard.name])
		return
	for fact in known: restore(guard,other,fact)
	other.held=sim.turn+SENTENCE*sim.ROUND
	other.action="rest"
	other.target=other.pos
	sim.intents.erase(int(other.id))
	hostile.erase(int(other.id))
	sim.society.witness("arrest",int(guard.id),int(other.id))
	sim.npc_speak(guard,"You are under arrest, %s." % other.name,"talk",0,true,true)
	sim.record("%s arrested %s in %s." % [guard.name,other.name,Realm.location_name(guard.pos)])
	sim.note("%s arrested %s" % [guard.name,other.name])

# A guard acts the moment they reach someone. Waiting for their next turn let a pacing suspect slip by for hours.
func catch_up(guard: Dictionary) -> void:
	var intent: Dictionary=sim.intents.get(int(guard.id),{})
	if intent.get("verb","")!="arrest": return
	var other: Dictionary=sim.person(intent.who)
	if guard.pos.distance_to(other.pos)>Society.REACH or not sim.society.can(guard,"arrest",other): return
	sim.intents.erase(int(guard.id))
	guard.target=guard.pos
	arrest(guard,other)

# Gives back what is left of the loot: to the victim if they are here, otherwise to the village store.
func restore(guard: Dictionary,culprit: Dictionary,fact: Dictionary) -> int:
	fact.settled=true
	var row: Dictionary=sim.thefts.get(str(fact.deed),{})
	if row.is_empty() or row.returned or row.thief!=culprit.id: return 0
	row.returned=true
	var victim: Dictionary=sim.person(row.victim)
	var present: bool=victim.alive and victim.pos.distance_to(guard.pos)<=PURSUIT
	var total:=0
	for item in ["food","gold"]:
		# A villager keeps their last ration.
		var amount: int=mini(int(row.get(item,1 if item=="food" else 0)),int(culprit[item])-(1 if item=="food" and culprit.role!="bandit" else 0))
		if amount<=0: continue
		total+=amount
		if present: Society.transfer(culprit,victim,item,amount)
		else:
			culprit[item]-=amount
			sim.markets[guard.village][item]+=amount
	if total>0 and present and row.victim!=Society.TRAVELER:
		Society.adjust(victim,guard.id,"trust",2.0)
		Society.adjust(victim,guard.id,"gratitude",2.0)
		sim.remember(victim,"%s got my things back from %s." % [guard.name,culprit.name])
	return total

# A prisoner's turn: they eat, are fed by the village if they have nothing, and are freed in time.
func hold(n: Dictionary) -> void:
	sim.total_actions+=1
	n.fatigue=maxf(0,n.fatigue-0.1)
	if n.reserve<45:
		var market: Dictionary=sim.markets[n.village]
		if n.food==0 and market.food>0:
			market.food-=1
			n.food+=1
		if n.food>0: sim.eat(n)
	if sim.turn<n.held: return
	n.held=0
	sim.remember(n,"Released after an arrest.")
	sim.record(n.name+" was released.")
	flee(n)

# A village pays its guard from its own store, in bread or coins, so a poor village has a hungry guard.
func patrol(n: Dictionary) -> void:
	var market: Dictionary=sim.markets[n.village]
	if market.food>=4 and n.food<2:
		market.food-=1
		n.food+=1
	elif market.gold>=WAGE_LIMIT and n.gold<WAGE_LIMIT:
		market.gold-=1
		n.gold+=1
	n.target=Realm.VILLAGES[n.village].pos+Vector2.from_angle(sim.rng.randf()*TAU)*120

# --- The Traveler's answers
func traveler_gives_in(id: int) -> void:
	var n: Dictionary=sim.npcs[id]
	if sim.traveler.food>=2 or sim.traveler.gold>0: take(n,sim.traveler)
	flee(n)

func traveler_refuses(id: int) -> void:
	var n: Dictionary=sim.npcs[id]
	if n.role=="bandit":
		hostile[id]=sim.turn+sim.ROUND*3
		return
	Society.adjust(n,Society.TRAVELER,"trust",-4.0)
	Society.adjust(n,Society.TRAVELER,"grudge",3.0)
	sim.record("The traveler refused to answer to %s." % n.name)

func fine(guard: Dictionary) -> int:
	return FINE*charges(guard,Society.TRAVELER).size()

func traveler_pays(id: int) -> bool:
	var guard: Dictionary=sim.npcs[id]
	var known:=charges(guard,Society.TRAVELER)
	if known.is_empty() or sim.traveler.gold<fine(guard): return false
	for fact in known:
		fact.settled=true
		var row: Dictionary=sim.thefts.get(str(fact.deed),{})
		if not row.is_empty() and row.thief==Society.TRAVELER: row.returned=true
		var victim: Dictionary=sim.person(fact.victim)
		if fact.victim>=0 and victim.alive and victim.pos.distance_to(guard.pos)<=PURSUIT:
			Society.transfer(sim.traveler,victim,"gold",FINE)
			var own:=Society.belief(victim,fact.deed)
			if not own.is_empty(): own.settled=true
			Society.adjust(victim,Society.TRAVELER,"grudge",-5.0)
		else:
			sim.traveler.gold-=FINE
			sim.markets[guard.village].gold+=FINE
	sim.record("The traveler paid a fine to %s." % guard.name)
	sim.note("the Traveler paid a fine")
	return true

# The Traveler strikes a bandit who attacked them. Beaten bandits give up, hand back what they took and remember it.
func traveler_strikes(id: int,amount: float) -> bool:
	var n: Dictionary=sim.npcs[id]
	hurt(n,amount)
	if n.vitality>YIELD: return false
	for key in sim.thefts:
		var row: Dictionary=sim.thefts[key]
		if row.thief!=id or row.victim!=Society.TRAVELER or row.returned: continue
		row.returned=true
		for item in ["food","gold"]: Society.transfer(n,sim.traveler,item,mini(int(row.get(item,0)),int(n[item])))
	Society.adjust(n,Society.TRAVELER,"fear",8.0)
	sim.remember(n,"The Traveler beat me and let me live.")
	sim.npc_speak(n,"Enough! I yield. Let me live!","talk",0,true,true)
	sim.record("%s yielded to the traveler." % n.name)
	sim.note("%s yielded to the Traveler" % n.name)
	hostile.erase(id)
	flee(n)
	return true

# A bandit who beats the Traveler takes the coins, rather than having them vanish.
func traveler_falls_to(id: int) -> int:
	var n: Dictionary=sim.npcs[id]
	var lost: int=mini(5,int(sim.traveler.gold))
	if lost>0:
		Society.transfer(sim.traveler,n,"gold",lost)
		sim.society.witness("robbery",id,Society.TRAVELER)
		sim.thefts[str(sim.deeds)].merge({"food":0,"gold":lost},true)
	sim.record("%s robbed the fallen traveler." % n.name)
	hostile.erase(id)
	flee(n)
	return lost

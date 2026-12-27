extends RefCounted
const Realm = preload("res://scripts/realm.gd")
const Mind = preload("res://scripts/mind.gd")
const Speech = preload("res://scripts/speech.gd")
const Society = preload("res://scripts/society.gd")
const Justice = preload("res://scripts/justice.gd")
const Family = preload("res://scripts/family.gd")
var speech=Speech.new()
var speech_terrain
var mind = Mind.new()
var npcs: Array[Dictionary] = []
var markets: Array[Dictionary] = []
# The player follows the same rules: same pockets, same exchanges, same witnesses. The game moves them.
var traveler := {"id":-1,"name":"Traveler","role":"traveler","alive":true,"pos":Realm.SPAWN,"village":0,"action":"travel","reserve":100.0,"food":4,"gold":12,"goods":0,"wheat":0,"flour":0,"held":0}
var traveler_works_at := 0 # The turn from which the Traveler can work again. Nobody works faster than a villager.
var accuser := -1 # The last villager to accuse the Traveler, until the game has shown it.
var journal: Array[String] = []
var rng := RandomNumberGenerator.new()
var day := 1
var hour := 8.0
var clock := 0.0
var turn := 0
var cursor := 0
var total_actions := 0
var llm_proposals: Dictionary = {}
var llm_actions := 0
var blight_village := -1
var society=Society.new(self)
var justice=Justice.new(self)
var family=Family.new(self)
var seats: Array[int]=[] # Who acts at each point of a round: an id, or -1 for an empty seat.
var deeds := 0 # Numbers each remembered event.
# What really happened in recent thefts, by deed number, since beliefs can be wrong or forgotten.
# Only confront() reads it; it never reaches a prompt or another villager.
var thefts: Dictionary = {}
# Errands to another person, by NPC id. Not saved; the villager simply decides again.
var intents: Dictionary = {}
var scares: Dictionary={} # Until which turn those who fled a monster stay off the road. Not saved.
# Every ration and coin that enters or leaves the world, so tests can check that none appear from nowhere.
var ledger := {"food_made":0,"food_eaten":0,"food_spoiled":0,"gold_made":0,"wheat_made":0,"wheat_used":0,"flour_made":0,"flour_used":0}
# Recent social events in plain words, for tests and debugging. Villagers never read it.
var chronicle: Array[String] = []
var noted := 0
# Temporary waypoints around buildings, by NPC id. Not saved; rebuilt on demand.
var detours: Dictionary = {}
const HARVEST:=3
const TOOL_WEAR:=0.4
# The chance that someone short of food, with nothing to sell, finds a wild meal. Wanderers know the land.
const FORAGE:={"baker":0.4,"wanderer":0.5,"guard":0.3,"bandit":0.4,"child":0.35}
const SCARE:=8 # Turns of their own before someone who fled tries the road again.
const TURN:=0.65 # Seconds between the first eighteen seats. All others act in between, so villagers keep their pace.
const ROUND:=Family.SEATS # Turns in which everyone acts once: 11.7 seconds.
# From field to table: one wheat makes one flour, and one flour two loaves with a good tool,
# or one without. A loaf is a ration.
const LOAVES:=2
const PRICE:={"wheat":1,"flour":2}
const WANTED:={"food":40,"goods":12,"wheat":24,"flour":12} # How much a market has room for.
const BATCH:=3 # Wheat, flour or bread moved in one visit to the market.
const TOOL_PRICE:=2
const GOODS_CARRIED:=6
const NAMES := ["Elara","Bram","Tobyn","Mira","Cassian","Nim","Orin","Vale","Iona","Rowan","Lark","Fen","Sable","Wren","Pip","Nessa","Aster","Kestrel"]
const ROLES := ["farmer","baker","wanderer"]
const COLORS := ["d6ac65","729fbd","b3cf9b","c4869b","b4a5d5","91c4bb"]

func _init() -> void:
	rng.seed=995421
	for i in Realm.VILLAGES.size():
		markets.append({"food":18,"goods":6,"gold":30,"wheat":6,"flour":4})
		for j in 3:
			var p: Vector2=Realm.VILLAGES[i].pos+Vector2.from_angle(j*TAU/3)*45
			var id := i*3+j
			npcs.append({"id":id,"name":NAMES[id],"role":ROLES[j],"home":i,"village":i,"pos":p,"target":p,"hunger":0.2,"reserve":rng.randf_range(65,95),"vitality":100.0,"alive":true,"fatigue":rng.randf_range(.0,.4),"gold":5+j,"food":2,"goods":0,"wheat":0,"flour":0,"affinity":0,"social":j==1,"explore":j==2,"action":"rest","memory":[],"relations":{},"bonds":{},"facts":[],"ties":{},"past":[],"past_deed":0,"met_day":0,"goal":{},"color":COLORS[id%COLORS.size()],"timer":0.0,"held":0})
	for i in Justice.NEWCOMERS.size(): npcs.append(Justice.newcomer(Justice.FIRST+i))
	for n in npcs: Family.migrate(n,day)
	seats=Family.seating(npcs,null)
	record("The six settlements wake beneath Aurel Crown.")

func record(line: String) -> void:
	journal.push_front("D%d %02d:00  %s" % [day,int(hour),line])
	if journal.size()>40: journal.pop_back()

func note(line: String) -> void:
	chronicle.append("D%d %02d:%02d %s" % [day,int(hour),int(fmod(hour,1.0)*60),line])
	noted+=1
	if chronicle.size()>400: chronicle.pop_front()

func total(item: String) -> int:
	var sum:=int(traveler[item])
	for n in npcs: sum+=int(n[item])
	for m in markets: sum+=int(m[item])
	return sum

func person(id: int) -> Dictionary:
	return traveler if id==Society.TRAVELER else npcs[id]

func place_traveler(at: Vector2) -> void:
	traveler.pos=at
	traveler.village=Realm.nearest_village(at)

# Coins from outside the villages, such as a bandit's purse, or lost to them.
func loot(amount: int) -> void:
	amount=maxi(amount,-int(traveler.gold))
	traveler.gold+=amount
	ledger.gold_made+=amount

# The Traveler at the market. Everything bought or sold changes hands with its real stock and coins.
func market_deal(kind: String) -> bool:
	var market: Dictionary=markets[int(traveler.village)]
	var price:=deal_price(kind)
	var item: String={"tool":"goods"}.get(kind.get_slice(" ",1),kind.get_slice(" ",1))
	match kind.get_slice(" ",0):
		"buy":
			if market[item]<=0 or traveler.gold<price: return false
			market[item]-=1
			traveler[item]+=1
			traveler.gold-=price
			market.gold+=price
		"sell":
			if traveler[item]<=0 or market.gold<price or market[item]>=WANTED[item]: return false
			market[item]+=1
			traveler[item]-=1
			traveler.gold+=price
			market.gold-=price
		_:
			# Healing: a service, so only coins move.
			if traveler.gold<price: return false
			traveler.gold-=price
			market.gold+=price
	return true

func deal_price(kind: String) -> int:
	var village:=int(traveler.village)
	return {"buy food":food_price(village),"buy tool":TOOL_PRICE,"sell food":bread_pay(village),"sell tool":1,"draught":4,"inn":3,"buy wheat":PRICE.wheat,"sell wheat":PRICE.wheat,"buy flour":PRICE.flour,"sell flour":PRICE.flour}[kind]

# The Traveler can mill and bake too, one step per villager's turn.
func traveler_work(job: String) -> bool:
	if turn<traveler_works_at or not process(traveler,job): return false
	traveler_works_at=turn+ROUND
	return true

# One step of the chain, for anyone: the material is used up, never conjured.
func process(n: Dictionary,job: String) -> bool:
	match job:
		"mill":
			if n.wheat<=0: return false
			n.wheat-=1
			n.flour+=1
			ledger.wheat_used+=1
			ledger.flour_made+=1
		"bake":
			if n.flour<=0: return false
			var loaves: int=LOAVES if n.goods>0 else 1
			if n.goods>0 and rng.randf()<TOOL_WEAR: n.goods-=1
			n.flour-=1
			n.food+=loaves
			ledger.flour_used+=1
			ledger.food_made+=loaves
		"cook":
			# A plain meal straight from the sack: far less than bread, but nobody starves holding grain.
			var item: String="wheat" if n.wheat>0 else "flour"
			if n[item]<=0: return false
			n[item]-=1
			n.food+=1
			ledger[item+"_used"]+=1
			ledger.food_made+=1
		_: return false
	return true

func remember(n: Dictionary, event: String) -> void:
	# A repeat refreshes the existing memory instead of crowding out others.
	n.memory.erase(event)
	n.memory.push_front(event)
	if n.memory.size()<=20: return
	# Forget the oldest of the least important memories first.
	var drop: int=n.memory.size()-1
	for i in range(n.memory.size()-1,0,-1):
		if importance(n.memory[i])<importance(n.memory[drop]): drop=i
	n.memory.remove_at(drop)

# 0 routine, 1 things heard or experienced, 2 what the player did for this villager.
static func importance(event: String) -> int:
	for lasting in ["The traveler gave","Lost my ","Married ","Our child "]:
		if event.begins_with(lasting): return 2
	for routine in ["Spoke near ","Set out toward ","Met the traveler."]:
		if event.begins_with(routine): return 0
	return 1

# The most important memories, newest first within each level.
static func salient(memory: Array, count: int) -> Array:
	var result: Array=[]
	for level in [2,1,0]:
		for event in memory:
			if result.size()>=count: return result
			if str(event).begins_with("Local model:"): continue
			if importance(str(event))==level: result.append(str(event))
	return result

# Only actual listeners write a memory; words are attributed to the speaker, not treated as facts.
func speak(speaker: int, name: String, origin: Vector2, line: String, volume: String="talk", depth: int=0, small_talk: bool=false, reply: bool=false) -> Dictionary:
	var event: Dictionary=speech.publish(speaker,name,origin,line,volume,npcs,speech_terrain,depth,reply)
	if event.is_empty(): return {}
	# Stock phrases are heard and can be answered, but are not worth remembering.
	if small_talk: return event
	for id in event.listeners:
		var listener: Dictionary=npcs[id]
		remember(listener,"Heard %s: %s" % [name,event.text])
	return event

func npc_speak(n: Dictionary,line: String,volume: String="talk",depth: int=0,small_talk: bool=false,reply: bool=false) -> Dictionary:
	if not n.alive: return {}
	return speak(int(n.id),n.name,n.pos,line,volume,depth,small_talk,reply)

func food_price(village: int) -> int:
	var stock: int=markets[village].food
	return 3 if stock<5 else (2 if stock<16 else 1)

# What the market pays for a loaf: more when it runs low, never more than it charges.
func bread_pay(village: int) -> int:
	return 2 if markets[village].food<10 else 1

func pay(item: String,village: int) -> int:
	return bread_pay(village) if item=="food" else int(PRICE.get(item,1))

# What this villager would sell now. The market buys only while it has room and coins.
func sale(n: Dictionary) -> String:
	var market: Dictionary=markets[int(n.village)]
	for item in ["food","flour","wheat","goods"]:
		if n[item]<=(3 if item=="food" else 0) or market[item]>=WANTED[item] or market.gold<pay(item,int(n.village)): continue
		match item:
			"food": if n.role!="baker": continue
			"flour": if n.role=="baker": continue # Their own material.
			"wheat": if n.role!="farmer": continue
			"goods": if n.role=="farmer" or (n.role=="baker" and n.goods<2): continue # Bakers keep one to work with.
		return item
	return ""

func can_sell(n: Dictionary) -> bool:
	return sale(n)!=""

# Material this villager would buy to work with. Bakers grind their own wheat when nobody sells flour.
func supply(n: Dictionary) -> String:
	var market: Dictionary=markets[int(n.village)]
	if not n.role in ["baker","wanderer"] or n.wheat+n.flour>0: return ""
	if n.role=="baker":
		if n.food>=9 or market.food>=30: return ""
		if market.flour>0: return "flour" if n.gold>=PRICE.flour else ""
	elif market.flour>=WANTED.flour-BATCH: return ""
	return "wheat" if market.wheat>0 and n.gold>=PRICE.wheat else ""

# The work at hand for everyone but farmers.
func job(n: Dictionary) -> String:
	if n.food==0 and n.reserve<Society.STARVING and n.wheat+n.flour>0 and not (n.role=="baker" and n.flour>0): return "cook"
	if n.role=="baker" and n.flour>0: return "bake"
	if n.wheat>0: return "mill"
	if must_forage(n): return "forage"
	if n.role=="bandit": return "forage" if n.food<2 else "lurk" # The woods feed them, badly.
	if n.role=="guard": return "forage" if n.food==0 and markets[int(n.village)].food<4 else "patrol"
	return "craft"

# Foraging is a last resort for the hungry with nothing to sell, not a living.
func must_forage(n: Dictionary) -> bool:
	return n.role!="farmer" and n.food==0 and n.reserve<45 and not can_sell(n)

# Farmers and bakers work with tools bought as goods. Without one, a harvest is a third of the size and a batch of bread half.
func can_buy_tool(n: Dictionary) -> bool:
	var market: Dictionary=markets[int(n.village)]
	return n.role in ["farmer","baker"] and n.goods==0 and market.goods>0 and n.gold>=TOOL_PRICE

func context(n: Dictionary, danger: bool=false) -> Array:
	var market: Dictionary=markets[int(n.village)]
	var critical: bool=float(n.reserve)<15.0
	var bedtime: float=23.0 if n.role in ["guard","bandit"] else 21.0
	# The camp has no market; a bandit has to walk into a village to buy anything.
	var shop: bool=n.role!="bandit" or justice.in_village(n,int(n.village))
	return [float(n.hunger)>.57,float(n.fatigue)>.68 and not critical,(hour<6.0 or hour>=bedtime) and not critical,danger,int(n.food)>0,shop and (can_sell(n) or can_buy_tool(n) or supply(n)!=""),shop and int(n.gold)>=food_price(int(n.village)) and market.food>0,n.social,n.explore,n.home!=n.village]

func advance(delta: float, enemies: Array, terrain) -> void:
	speech_terrain=terrain
	speech.tick(delta)
	hour += delta/18.0
	if hour>=24:
		day+=1
		hour-=24.0
		record("A new day begins.")
		# Spoilage and an occasional localized blight put pressure on the finite food market.
		for market in markets:
			if market.food>0:
				market.food-=1
				ledger.food_spoiled+=1
		blight_village=-1
		if day%3==0:
			blight_village=(int(day/3)-1)%markets.size()
			ledger.food_spoiled+=int(markets[blight_village].food)
			markets[blight_village].food=0
			ledger.wheat_used+=int(markets[blight_village].wheat)
			markets[blight_village].wheat=0
			record("Crop blight emptied the market at "+Realm.VILLAGES[blight_village].name+".")
		family.new_day()
	for n in npcs:
		if not n.alive or n.held>0: continue
		if intents.has(int(n.id)):
			pursue(n)
			if n.action=="arrest": justice.catch_up(n)
		elif justice.hostile.has(int(n.id)): n.target=beside(n,traveler)
		var p: Vector2 = n.pos
		var target: Vector2 = n.target
		if p.distance_to(target)>3:
			n.pos=walk(n,delta*family.pace(n)*(85.0 if n.action=="arrest" else (75.0 if justice.hostile.has(int(n.id)) else 65.0)),terrain)
		else:
			n.village=Realm.nearest_village(p)
	clock+=delta
	while clock>=TURN/2:
		clock-=TURN/2
		take_turn(enemies)

# Every other turn belongs to one of the first eighteen seats; the rest take the turns in between.
static func next_seat(seat: int) -> int:
	if seat<Justice.FIRST: return seat+Justice.FIRST
	return (seat-Justice.FIRST+1)%Justice.FIRST

func take_turn(enemies: Array) -> void:
	turn+=1
	var who:=seats[cursor]
	cursor=next_seat(cursor)
	if who<0: return
	# One decision per tick, staggered across all villagers.
	var n := npcs[who]
	if not n.alive: return
	metabolize(n)
	if not n.alive: return
	if n.held>0:
		justice.hold(n)
		return
	n.fatigue=clampf(n.fatigue+.043,0,1)
	if justice.hostile.has(int(n.id)):
		if turn<justice.hostile[int(n.id)]: return
		justice.hostile.erase(int(n.id))
		justice.flee(n)
	var danger := false
	for e in enemies:
		if e.hp>0 and n.pos.distance_to(e.pos)<145:
			danger=true
			break
	if Family.is_child(n):
		family.raise(n,danger)
		return
	var gap: float=n.pos.distance_to(n.target)
	# n.timer holds the gap at this villager's previous turn. No progress since then means
	# the target is unreachable: abandon it, so nobody starves waiting to arrive.
	if gap>12 and n.timer>0.0 and gap>=n.timer-1.0:
		n.target=n.pos
		n.village=Realm.nearest_village(n.pos)
		intents.erase(int(n.id))
		gap=0.0
	n.timer=gap if gap>12 and not danger else 0.0
	if danger: intents.erase(int(n.id))
	elif intents.has(int(n.id)) and not society.can(n,intents[int(n.id)].verb,person(intents[int(n.id)].who)):
		# On the way to someone, but it no longer makes sense: stop here and decide again.
		intents.erase(int(n.id))
		n.target=n.pos
		n.timer=0.0
		gap=0.0
	if gap>12 and not danger:
		if n.reserve<45 and n.food>0:
			# Eating on the road is allowed; the traveler retains their destination.
			var destination: Vector2=n.target
			var old_action: String=n.action
			apply(n,"eat")
			n.target=destination
			n.action=old_action
		return
	if not danger and errand(n): return
	decide(n,danger)

# Finishes, or keeps pursuing, something this villager set out to do to another person, provided it
# still makes sense: needs, possessions and the other person may have changed on the way.
func errand(n: Dictionary) -> bool:
	var intent: Dictionary=intents.get(int(n.id),{})
	intents.erase(int(n.id))
	if intent.is_empty(): return false
	var other:=person(intent.who)
	if intent.tries>2 or not society.can(n,intent.verb,other): return false
	approach(n,intent.verb,intent.who,intent.tries+1)
	return true

# Someone looking for a neighbor walks to where they are now, not where they were.
func pursue(n: Dictionary) -> void:
	var other:=person(intents[int(n.id)].who)
	if other.alive and (other.village==n.village or intents[int(n.id)].verb=="arrest") and n.target.distance_to(other.pos)>Society.REACH: n.target=beside(n,other)

func beside(n: Dictionary,other: Dictionary) -> Vector2:
	return other.pos+(n.pos-other.pos).normalized()*18

func approach(n: Dictionary,verb: String,who: int,tries: int=0) -> void:
	var other:=person(who)
	if n.pos.distance_to(other.pos)<=Society.REACH:
		n.target=n.pos
		society.act(n,verb,other)
		return
	intents[int(n.id)]={"verb":verb,"who":who,"tries":tries}
	n.action=verb
	n.target=beside(n,other)

# One step toward the target, going round buildings in the way.
func walk(n: Dictionary, step: float, terrain) -> Vector2:
	var p: Vector2=n.pos
	if not terrain.passable(p): return p.move_toward(terrain.nearest_open(p),step)
	var route: Dictionary=detours.get(n.id,{})
	if not route.is_empty() and (route.target!=n.target or p.distance_to(route.point)<1.0):
		detours.erase(n.id)
		route={}
	var next:=p.move_toward(n.target if route.is_empty() else route.point,step)
	if terrain.passable(next): return next
	n.target=terrain.nearest_open(n.target)
	var point: Vector2=terrain.detour(p,n.target)
	detours[n.id]={"target":n.target,"point":point}
	next=p.move_toward(point,step)
	return next if terrain.passable(next) else p

func metabolize(n: Dictionary) -> void:
	if not n.alive: return
	var burn:=2.2
	if n.action in ["work","travel","shelter"]: burn+=2.0
	elif n.action=="rest": burn-=0.8
	if Family.is_child(n): burn*=0.7
	n.reserve=maxf(0,float(n.reserve)-burn)
	n.hunger=clampf(1.0-n.reserve/100.0,0.0,1.0)
	if n.reserve<=0:
		n.vitality=maxf(0,float(n.vitality)-12.0)
		if n.vitality<=0:
			remember(n,"Succumbed to starvation.")
			family.pass_away(n,"hunger")
	elif n.reserve>25:
		n.vitality=minf(100,float(n.vitality)+2.0)

func donate(n: Dictionary) -> bool:
	if not Society.transfer(traveler,n,"food",1): return false
	n.affinity=mini(30,n.affinity+3)
	society.witness("gift",Society.TRAVELER,int(n.id))
	remember(n,"The traveler gave me a ration.")
	record("The traveler gave food to "+n.name+".")
	return true

func decide(n: Dictionary,danger: bool) -> void:
	if not n.alive: return
	intents.erase(int(n.id))
	var options: Array=society.comparable(n,society.candidates(n,danger))
	var choice: Dictionary=options[0]
	var proposal: Dictionary=llm_proposals.get(int(n.id),{})
	llm_proposals.erase(int(n.id))
	# A starving villager ignores the LLM: chatting while penniless and hungry could kill them.
	if not proposal.is_empty() and int(proposal.expires)>=turn and n.reserve>=Society.STARVING:
		for option in options:
			if option.verb!=proposal.action or option.who!=proposal.who: continue
			choice=option
			llm_actions+=1
			break
	if Society.VERBS.has(choice.verb): approach(n,choice.verb,choice.who)
	else: apply(n,choice.verb,danger)

# Accepts the LLM's choice only while it is still comparable to the best option, and checks again in
# decide(). `who` is the person the model was asked about; ANYONE takes whoever the option names now.
func propose_llm(id: int, action: String, who: int=Society.ANYONE) -> bool:
	if id<0 or id>=npcs.size() or not npcs[id].alive or Family.is_child(npcs[id]): return false
	for option in society.comparable(npcs[id],society.candidates(npcs[id])):
		if option.verb==action and (who==Society.ANYONE or option.who==who):
			llm_proposals[id]={"action":action,"who":option.who,"expires":turn+ROUND*2}
			return true
	return false

func food_refuge(n: Dictionary) -> int:
	var selected:=-1
	var nearest:=INF
	for i in markets.size():
		if i==n.village or markets[i].food<=0 or n.gold<food_price(i): continue
		var d: float=n.pos.distance_squared_to(Realm.VILLAGES[i].pos)
		if d<nearest:
			nearest=d
			selected=i
	return selected

func apply(n: Dictionary,a: String,danger: bool=false) -> bool:
	if not n.alive or not mind.allowed(context(n,danger)).has(a): return false
	var village: int=n.village
	var market := markets[village]
	var center: Vector2=Realm.VILLAGES[village].pos
	var previous: String=n.action
	n.action=a
	total_actions+=1
	match a:
		"shelter":
			n.target=Justice.CAMP if n.role=="bandit" else Realm.VILLAGES[n.home].pos
			scares[int(n.id)]=turn+SCARE*ROUND
			remember(n,"Fled a dangerous creature.")
		"work":
			n.target=center+Vector2(48,48)
			# Work makes things, never coins. Those only change hands.
			if n.role!="farmer":
				var task:=job(n)
				if task=="forage":
					if rng.randf()<FORAGE[n.role]:
						n.food+=1
						ledger.food_made+=1
				elif task=="patrol": justice.patrol(n)
				elif task=="lurk": pass
				elif task=="craft": n.goods=mini(n.goods+1,GOODS_CARRIED)
				else: process(n,task)
			elif village!=blight_village:
				var harvest: int=HARVEST if n.goods>0 else 1
				if n.goods>0 and rng.randf()<TOOL_WEAR: n.goods-=1
				# A farmer cooks some of the wheat for their own store, then sells what the market has room and
				# coins for. The rest is left standing.
				var kept: int=mini(harvest,1 if n.food>=3 and n.food<12 else (0 if n.food>=12 else harvest))
				var sold: int=mini(harvest-kept,mini(maxi(0,WANTED.wheat-int(market.wheat)),int(market.gold)))
				n.food+=kept
				market.wheat+=sold
				market.gold-=sold
				n.gold+=sold
				ledger.food_made+=kept
				ledger.wheat_made+=kept+sold
				ledger.wheat_used+=kept
		"eat":
			if not eat(n): return false
		"rest":
			n.target=center+Vector2(-40,30)
			if n.role=="bandit": n.target=Justice.CAMP if n.pos.distance_to(Justice.CAMP)<600 else n.pos
			n.fatigue=maxf(0,n.fatigue-.78)
		"trade":
			n.target=center+Vector2(28,-25)
			if n.food==0: buy_ration(n) # A meal comes before business.
			var item:=sale(n)
			var material:=supply(n)
			if item!="":
				for i in (1 if item=="goods" else BATCH):
					if sale(n)!=item: break
					var earned:=pay(item,village)
					n[item]-=1
					n.gold+=earned
					market[item]+=1
					market.gold-=earned
			elif can_buy_tool(n):
				n.goods+=1
				n.gold-=TOOL_PRICE
				market.goods-=1
				market.gold+=TOOL_PRICE
			elif material!="":
				for i in BATCH:
					if market[material]<=0 or n.gold<PRICE[material]: break
					n[material]+=1
					n.gold-=PRICE[material]
					market[material]-=1
					market.gold+=PRICE[material]
			if n.food<3 and not (n.role=="baker" and n.flour>0): buy_ration(n)
		"socialize":
			var best: Dictionary={}
			var d:=INF
			for other in npcs:
				if other.alive and other.id!=n.id and other.village==village and society.opinion(n,int(other.id))>-5.0 and n.pos.distance_to(other.pos)<d:
					d=n.pos.distance_to(other.pos)
					best=other
			if not best.is_empty():
				# Stop on the near side. A fixed offset made pairs drift across the village into houses.
				var side: Vector2=n.pos-best.pos
				n.target=best.pos+(side.normalized()*18 if side.length()>1 else Vector2(18,8))
				var key:=str(best.id)
				if speech.hearable(n.pos,best.pos,"talk",speech_terrain):
					n.relations[key]=mini(20,int(n.relations.get(key,0))+1)
					# Time spent together counts for both when they might become more than friends.
					if family.match_for(n,best): best.relations[str(n.id)]=mini(20,int(best.relations.get(str(n.id),0))+1)
					# Sharing news is an actual local event, not a remote memory write.
					var news: Dictionary=society.gossip(n)
					if not news.is_empty():
						society.tell(n,npc_speak(n,society.spoken(n,news),"talk",0,true),news)
					elif not speech.peek(int(n.id)).is_empty() and speech.peek(int(n.id)).depth<Speech.MAX_DEPTH:
						var heard: Dictionary=speech.peek(int(n.id))
						if heard.speaker!=best.id and heard.speaker!=n.id:
							var relayed: Dictionary=npc_speak(n,"I heard "+str(heard.name)+": "+str(heard.text),"talk",int(heard.depth)+1)
							if not relayed.is_empty(): speech.consume(int(n.id),int(heard.id))
					else:
						npc_speak(n,mind.speak(context(n),n.action),"talk",0,true)
					remember(n,"Spoke near "+best.name+".")
		"travel":
			var next: int=(village+1+rng.randi_range(0,4))%Realm.VILLAGES.size()
			if n.goal.get("kind","")=="explore" and int(n.goal.who)!=village: next=int(n.goal.who)
			if n.reserve<25 and n.food==0:
				var refuge:=food_refuge(n)
				if refuge>=0: next=refuge
			var bound: Vector2=justice.destination(n) if n.role in ["guard","bandit"] else Vector2.INF
			n.target=bound if bound!=Vector2.INF else Realm.VILLAGES[next].pos+Vector2(0,45)
			remember(n,"Set out toward "+("the camp" if bound==Justice.CAMP else str(Realm.VILLAGES[Realm.nearest_village(n.target)].name))+".")
	if previous!=a:
		record(n.name+" chose "+a+" in "+Realm.VILLAGES[village].name+".")
	return true

func eat(n: Dictionary) -> bool:
	if n.food<=0: return false
	n.food-=1
	ledger.food_eaten+=1
	n.reserve=minf(100,float(n.reserve)+47.0)
	n.hunger=1.0-n.reserve/100.0
	n.vitality=minf(100,float(n.vitality)+8.0)
	return true

func buy_ration(n: Dictionary) -> void:
	var market: Dictionary=markets[int(n.village)]
	var price:=food_price(int(n.village))
	if n.gold<price or market.food<=0: return
	n.gold-=price
	n.food+=1
	market.food-=1
	market.gold+=price

# Talking builds a little goodwill once a day. Words alone do not mend a grudge.
func acquaint(n: Dictionary) -> void:
	if n.met_day==day or Society.feel(n,Society.TRAVELER,"grudge")>=4.0: return
	n.met_day=day
	n.affinity=mini(30,n.affinity+1)

func player_visit(n: Dictionary, message: String="") -> String:
	if not n.alive: return "Their story has ended."
	acquaint(n)
	remember(n,"Met the traveler"+(": "+message.left(120) if not message.is_empty() else "."))
	record(n.name+" spoke with the traveler.")
	if Family.is_child(n): return family.child_line(n)
	return mind.speak(context(n),n.action)

func serialize() -> Dictionary:
	var rows: Array=[]
	for n in npcs:
		var row := n.duplicate(true)
		row.pos=[n.pos.x,n.pos.y]
		row.target=[n.target.x,n.target.y]
		# Errands are not saved, and older versions do not know these actions.
		if Society.VERBS.has(row.action): row.action="socialize"
		rows.append(row)
	return {"npcs":rows,"seats":seats,"markets":markets,"journal":journal,"day":day,"hour":hour,"turn":turn,"total_actions":total_actions,"blight_village":blight_village,"deeds":deeds,"thefts":thefts,"traveler_works_at":traveler_works_at}

static func is_number(value) -> bool:
	return value is int or (value is float and is_finite(value))

# Validates everything before changing any state, so a rejected save leaves the world intact.
func restore(data: Dictionary) -> bool:
	if not data.has("npcs") or not data.npcs is Array or (data.npcs.size()!=Justice.FIRST and (data.npcs.size()<Justice.FIRST+6 or data.npcs.size()>Family.MAX_ROWS)): return false
	var today: int=int(data.get("day",1)) if is_number(data.get("day",1)) else 1
	if not data.has("markets") or not data.markets is Array or data.markets.size()!=markets.size(): return false
	var rows: Array[Dictionary]=[]
	for raw in data.npcs:
		if not raw is Dictionary or not raw.get("pos") is Array or not raw.get("target") is Array or raw.pos.size()!=2 or raw.target.size()!=2: return false
		if not is_number(raw.pos[0]) or not is_number(raw.pos[1]) or not is_number(raw.target[0]) or not is_number(raw.target[1]): return false
		var n: Dictionary=raw.duplicate(true)
		Society.migrate(n,int(data.deeds) if is_number(data.get("deeds")) else 0)
		Family.migrate(n,today)
		for key in npcs[0].keys():
			if not n.has(key): return false
			if key in ["pos","target"]: continue
			var expected=npcs[0][key]
			if is_number(expected):
				if not is_number(n[key]): return false
				# JSON has no integers; restore them so inventories do not read "2.0".
				if expected is int: n[key]=int(n[key])
			elif typeof(expected)!=typeof(n[key]): return false
		for event in n.memory:
			if not event is String: return false
		for other in n.relations:
			if not is_number(n.relations[other]): return false
			n.relations[other]=int(n.relations[other])
		if not Society.valid(n,maxi(data.npcs.size(),Justice.FIRST+6),int(data.get("deeds",0)) if is_number(data.get("deeds",0)) else -1): return false
		if not Family.valid(n,maxi(data.npcs.size(),Justice.FIRST+6),today): return false
		if not Color.html_is_valid(n.color): return false
		if not Mind.ACTIONS.has(n.action) and (n.alive or n.action!="deceased"): return false
		n.pos=Vector2(float(raw.pos[0]),float(raw.pos[1]))
		n.target=Vector2(float(raw.target[0]),float(raw.target[1]))
		if n.id!=rows.size() or n.wheat<0 or n.flour<0: return false
		if n.home<0 or n.home>=markets.size() or n.village<0 or n.village>=markets.size(): return false
		n.held=clampi(n.held,0,int(data.get("turn",0))+Justice.SENTENCE*ROUND) if is_number(data.get("turn",0)) else 0
		rows.append(n)
	# Before v0.9 there were no guards or bandits. They arrive now, as in a new world.
	while rows.size()<Justice.FIRST+6:
		rows.append(Justice.newcomer(rows.size()))
		Family.migrate(rows[-1],today)
	for n in rows:
		# A marriage takes two.
		if n.partner>=0 and rows[n.partner].partner!=n.id: return false
	var places:=Family.seating(rows,data.get("seats"))
	if places.is_empty(): return false
	var new_markets: Array[Dictionary]=[]
	for m in data.markets:
		if not m is Dictionary or not m.has_all(["food","goods","gold"]): return false
		for key in ["food","goods","gold","wheat","flour"]:
			if not m.has(key): m[key]=0 # Before v0.8.
			if not is_number(m[key]): return false
			m[key]=int(m[key])
			if key in ["wheat","flour"] and m[key]<0: return false
		new_markets.append(m)
	var entries=data.get("journal",[])
	if not entries is Array: return false
	for key in ["day","hour","turn","total_actions","blight_village","deeds","traveler_works_at"]:
		if data.has(key) and not is_number(data[key]): return false
	var new_thefts=Society.restore_thefts(data.get("thefts"),rows,int(data.get("deeds",0)))
	if new_thefts==null: return false
	npcs=rows
	seats=places
	family.asked.clear()
	thefts=new_thefts
	markets=new_markets
	detours.clear()
	intents.clear()
	justice.reset()
	scares.clear()
	llm_proposals.clear()
	speech.clear()
	journal.clear()
	for entry in entries: journal.append(str(entry))
	day=int(data.get("day",1))
	hour=float(data.get("hour",8))
	turn=int(data.get("turn",0))
	total_actions=int(data.get("total_actions",0))
	blight_village=int(data.get("blight_village",-1))
	deeds=int(data.get("deeds",0))
	# Older saves have no cooldown, and none can be longer than one round of villagers.
	traveler_works_at=clampi(int(data.get("traveler_works_at",0)),0,turn+ROUND)
	return true

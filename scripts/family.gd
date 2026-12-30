extends RefCounted
## Age, marriage, children, death and inheritance. One day in the kingdom is one year of life.
## Nothing here creates food or coins: whatever someone leaves behind goes to somebody else.
const Realm = preload("res://scripts/realm.gd")
const Society = preload("res://scripts/society.gd")
const Justice = preload("res://scripts/justice.gd")
const NOBODY := -2
const HELPS := 13 # Old enough to look for food.
const ADULT := 18
const ELDER := 60
const LAST_BIRTH := 45 # The age up to which the younger parent may have a child.
const SEATS := 36 # How many can live in the kingdom at once: a phone has limits too.
const SPACING := 3 # Years between children.
const MAX_CHILDREN := 3
const AGE_GAP := 15
const PRIDE := 4 # Days before someone who was turned down asks again.
const FEW := 18 # With fewer adults than this, settlers come.
const PURSE := 40 # Coins a market keeps for itself overnight.
const MAX_ROWS := 4000 # Everyone who ever lived, in one save.
const NAMES := ["Joss","Linnea","Perrin","Maren","Tilda","Osric","Hazel","Corwin","Ivy","Edda","Bryn","Falk","Runa","Dorian","Selma","Alder","Petra","Leif","Maude","Quill","Thea","Garrick","Odette","Finch","Greta","Ansel","Willa","Emeric","Sorrel","Hollis","Juniper","Torin","Vesna","Lorcan","Marigold","Ewan","Clove","Bastian","Ottilie","Ridley","Saffron","Ulric","Wynn","Yara","Dunstan","Elowen","Harlan","Isaura"]
const CHILD_LINES := ["Want to see my best stone?","I am going to be tall one day.","Do you live in the castle?","I saw a fox this morning!","Race you to the well!","Is it far, where you come from?"]
var owner: WeakRef
var sim:
	get: return owner.get_ref()
var asked: Dictionary = {} # The day until which each person will not propose again. Not saved.

func _init(simulation) -> void:
	owner=weakref(simulation)

# --- Age
# People from the start of the world, or from a save before v0.10, are 20 to 50 years old on arrival.
static func migrate(n: Dictionary,day: int) -> void:
	var id:=int(n.get("id",0)) if Society.number(n.get("id",0)) else 0
	for pair in [["born",day-20-(id*7)%31],["span",62+(id*11)%24],["partner",NOBODY],["parents",[]],["traits",{}],["hard",0],["last_birth",-100],["died",0],["end",""]]:
		if not n.has(pair[0]): n[pair[0]]=pair[1]

func age(n: Dictionary) -> int:
	return int((sim.day if n.alive else n.died)-n.born)

static func is_child(n: Dictionary) -> bool:
	return n.get("role","")=="child"

func pace(n: Dictionary) -> float:
	return 0.85 if is_child(n) or age(n)>=ELDER else 1.0

# --- Kinship
func living(ids: Array) -> Array:
	return ids.filter(func(id): return id>=0 and sim.npcs[id].alive)

func children(n: Dictionary) -> Array:
	return sim.npcs.filter(func(other): return other.parents.has(int(n.id))).map(func(other): return int(other.id))

func siblings(n: Dictionary) -> Array:
	return sim.npcs.filter(func(other): return other.id!=n.id and other.parents.any(func(p): return n.parents.has(p))).map(func(other): return int(other.id))

# This person, their parents and their grandparents.
static func line(rows: Array,n: Dictionary) -> Array:
	var result: Array=[int(n.id)]
	for p in n.parents:
		result.append(p)
		result.append_array(rows[p].parents)
	return result

static func related(rows: Array,a: Dictionary,b: Dictionary) -> bool:
	var other:=line(rows,b)
	return line(rows,a).any(func(id): return other.has(id))

func household(n: Dictionary) -> Array:
	return living([int(n.partner)]+children(n)+n.parents)

# --- Marriage
func single(n: Dictionary) -> bool:
	return n.alive and n.id>=0 and not is_child(n) and age(n)>=ADULT and n.partner==NOBODY and n.held==0

# Whether these two could ever marry: both grown, unattached, near in age, no kin, on the same side of the law.
func match_for(n: Dictionary,other: Dictionary) -> bool:
	return other.id>=0 and single(n) and single(other) and absi(age(n)-age(other))<=AGE_GAP and (n.role=="bandit")==(other.role=="bandit") and not related(sim.npcs,n,other)

# The nearest other village with someone they could marry, if there is nobody at home. -1 if none.
func company(n: Dictionary) -> int:
	if not single(n) or age(n)>LAST_BIRTH: return -1
	var best:=-1
	for other in sim.npcs:
		if not match_for(n,other): continue
		if other.home==n.home: return -1
		if best<0 or n.pos.distance_squared_to(Realm.VILLAGES[other.home].pos)<n.pos.distance_squared_to(Realm.VILLAGES[best].pos): best=int(other.home)
	return best if best!=n.village else -1

func suits(n: Dictionary,other: Dictionary) -> bool:
	if not match_for(n,other) or asked.get(int(n.id),0)>sim.day: return false
	return Society.friendship(n,other.id)>=10 and Society.opinion(n,other.id)>=5.0

func options(n: Dictionary,add: Callable) -> void:
	if not single(n) or asked.get(int(n.id),0)>sim.day: return
	var best: Dictionary={}
	for other in sim.npcs:
		if sim.society.near(n,other) and suits(n,other) and (best.is_empty() or Society.opinion(n,other.id)>Society.opinion(n,best.id)): best=other
	if not best.is_empty(): add.call("propose",0.82,"ask %s to marry you" % best.name,int(best.id))

func propose(n: Dictionary,other: Dictionary) -> void:
	asked[int(n.id)]=sim.day+PRIDE
	sim.npc_speak(n,"%s, will you share your life with me?" % other.name,"talk",0,true,true)
	if Society.friendship(other,n.id)<6 or Society.opinion(other,n.id)<3.0:
		sim.npc_speak(other,"You are dear to me, but no.","talk",1,true,true)
		sim.remember(n,"%s would not marry me." % other.name)
		sim.note("%s turned down %s" % [other.name,n.name])
		return
	sim.npc_speak(other,"Yes. With all my heart.","talk",1,true,true)
	n.partner=int(other.id)
	other.partner=int(n.id)
	# A guard's home is where they are needed; otherwise the one who asked moves in.
	if n.role=="guard": other.home=n.home
	else: n.home=other.home
	for pair in [[n,other],[other,n]]:
		pair[0].relations[str(pair[1].id)]=20
		sim.remember(pair[0],"Married %s." % pair[1].name)
	sim.society.witness("marriage",int(n.id),int(other.id))
	sim.record("%s and %s were married in %s." % [n.name,other.name,Realm.location_name(n.pos)])
	sim.note("%s married %s" % [n.name,other.name])

func part(n: Dictionary) -> void:
	var other: Dictionary=sim.npcs[n.partner]
	n.partner=NOBODY
	other.partner=NOBODY
	for pair in [[n,other],[other,n]]:
		pair[0].relations[str(pair[1].id)]=mini(5,int(pair[0].relations.get(str(pair[1].id),0)))
		sim.remember(pair[0],"Parted from %s." % pair[1].name)
	sim.record("%s and %s parted." % [n.name,other.name])
	sim.note("%s and %s parted" % [n.name,other.name])

# --- Birth
func free_seat() -> int:
	for i in sim.seats.size():
		if sim.seats[i]<0 or not sim.npcs[sim.seats[i]].alive: return i
	return -1

func ready_for_child(a: Dictionary,b: Dictionary) -> bool:
	if not a.alive or not b.alive or a.partner!=b.id or b.partner!=a.id: return false
	if is_child(a) or is_child(b) or mini(age(a),age(b))<ADULT: return false
	if maxi(age(a),age(b))>LAST_BIRTH+AGE_GAP or mini(age(a),age(b))>LAST_BIRTH or a.village!=b.village: return false
	if sim.day-maxi(a.last_birth,b.last_birth)<SPACING or living(children(a)).size()>=MAX_CHILDREN: return false
	# A family needs enough to eat, and so does the village.
	return minf(a.reserve,b.reserve)>=35 and a.food+b.food>=2 and sim.markets[a.home].food>=5

func birth(a: Dictionary,b: Dictionary) -> Dictionary:
	var seat:=free_seat()
	if seat<0 or sim.npcs.size()>=MAX_ROWS: return {}
	var traits: Dictionary={}
	for pair in [["honesty",Society.honesty],["generosity",Society.generosity],["courage",Society.courage]]:
		traits[pair[0]]=clampf(lerpf(pair[1].call(a),pair[1].call(b),sim.rng.randf())+sim.rng.randf_range(-0.2,0.2),0.0,0.99)
	var n:=person(a.home,a.pos+Vector2(8,10),0)
	n.merge({"role":"child","color":a.color if sim.rng.randf()<0.5 else b.color,"social":(a if sim.rng.randf()<0.5 else b).social,"explore":(a if sim.rng.randf()<0.5 else b).explore,"parents":[int(a.id),int(b.id)],"traits":traits,"reserve":70.0,"hunger":0.3},true)
	n.village=int(a.village)
	settle(n,seat)
	for parent in [a,b]:
		parent.last_birth=sim.day
		parent.relations[str(n.id)]=20
		n.relations[str(parent.id)]=20
		sim.remember(parent,"Our child %s was born." % n.name)
	sim.society.witness("birth",int(a.id),int(n.id))
	sim.record("%s was born to %s and %s." % [n.name,a.name,b.name])
	sim.note("%s was born to %s and %s" % [n.name,a.name,b.name])
	return n

func person(home: int,p: Vector2,years: int) -> Dictionary:
	var n: Dictionary=Justice.newcomer(Justice.FIRST)
	n.merge({"id":sim.npcs.size(),"name":new_name(),"home":home,"village":home,"pos":p,"target":p,"gold":0,"food":0,"relations":{},"fatigue":0.0,"past_deed":sim.deeds},true)
	migrate(n,sim.day)
	n.born=sim.day-years
	n.span=62+sim.rng.randi_range(0,23)
	return n

func settle(n: Dictionary,seat: int) -> void:
	sim.npcs.append(n)
	sim.seats[seat]=int(n.id)

func new_name() -> String:
	var used: Dictionary={}
	for n in sim.npcs: used[n.name]=true
	var start: int=sim.rng.randi_range(0,NAMES.size()-1)
	for suffix in [""," the Younger"," the Third"," the Fourth"," the Fifth"]:
		for i in NAMES.size():
			var candidate: String=NAMES[(start+i)%NAMES.size()]+suffix
			if not used.has(candidate): return candidate
	return "%s %d" % [NAMES[start],sim.npcs.size()]

# --- Childhood
func parents_near(n: Dictionary) -> Array:
	return living(n.parents).map(func(id): return sim.npcs[id]).filter(func(p): return p.pos.distance_to(n.pos)<=260.0 and p.held==0)

func hearth(n: Dictionary) -> Vector2:
	var outlaws: bool=living(n.parents).any(func(id): return sim.npcs[id].role=="bandit")
	return (Justice.CAMP if outlaws else Realm.VILLAGES[n.home].pos)+Vector2.from_angle(n.id*2.4)*55

# A child's turn. They follow a parent around, play, and are fed by whoever will feed them.
func raise(n: Dictionary,danger: bool) -> void:
	sim.total_actions+=1
	n.fatigue=0.0
	if n.reserve<Society.STARVING: n.hard+=1
	if danger:
		n.action="shelter"
		n.target=hearth(n)
		return
	if n.reserve<60 and (n.food>0 or fed(n)): sim.eat(n)
	if sim.hour<6.0 or sim.hour>=20.0:
		n.action="rest"
		n.target=hearth(n)
		return
	if age(n)>=HELPS and n.food==0 and n.reserve<75:
		n.action="work"
		if sim.rng.randf()<sim.FORAGE.child:
			n.food+=1
			sim.ledger.food_made+=1
		return
	n.action="socialize"
	var near:=parents_near(n)
	n.target=near[0].pos+Vector2.from_angle(n.id*2.4)*22 if not near.is_empty() else hearth(n)
	for other in sim.npcs:
		if not other.alive or not is_child(other) or other.id==n.id or other.pos.distance_to(n.pos)>120: continue
		n.relations[str(other.id)]=mini(20,int(n.relations.get(str(other.id),0))+1)
		n.target=other.pos+Vector2(16,6)
		break
	if age(n)>=3 and sim.rng.randf()<0.1: sim.npc_speak(n,child_line(n),"talk",0,true)

# Parents first, then the village store, then a kind neighbor. A parent pays the store if they can;
# otherwise the village feeds its children for nothing.
func fed(n: Dictionary) -> bool:
	for p in parents_near(n):
		if Society.transfer(p,n,"food",1): return true
	var market: Dictionary=sim.markets[n.village]
	var in_village: bool=n.pos.distance_to(Realm.VILLAGES[n.village].pos)<=260.0
	if in_village and market.food>0:
		var price: int=sim.food_price(n.village)
		for p in parents_near(n):
			if Society.transfer(p,market,"gold",price): break
		return Society.transfer(market,n,"food",1)
	for other in sim.npcs:
		if is_child(other) or not sim.society.near(n,other) or other.food<2: continue
		Society.transfer(other,n,"food",1)
		sim.society.witness("gift",int(other.id),int(n.id))
		return true
	return false

func child_line(n: Dictionary) -> String:
	if n.reserve<45: return "I am hungry."
	return CHILD_LINES[(int(n.id)+int(sim.turn/sim.ROUND))%CHILD_LINES.size()]

# --- Growing up: what they lived through, then what their village lacks, then a parent's trade.
func come_of_age(n: Dictionary) -> void:
	var adults: Array=sim.npcs.filter(func(other): return other.alive and not is_child(other))
	var count:=func(role: String,home: int=-1) -> int: return adults.filter(func(other): return other.role==role and (home<0 or other.home==home)).size()
	var wronged: bool=n.bonds.keys().any(func(key): return int(key)>=0 and sim.npcs[int(key)].role=="bandit" and Society.feel(n,int(key),"grudge")>=2.0)
	var outlaws: bool=living(n.parents).any(func(id): return sim.npcs[id].role=="bandit")
	var why:=""
	if wronged and Society.courage(n)>=0.4 and count.call("guard")<4:
		n.role="guard"
		why=", after what bandits did to their family"
	elif (outlaws or (n.hard>=6 and Society.honesty(n)<0.4)) and count.call("bandit")<4:
		n.role="bandit"
		why=", like a parent" if outlaws else ", after a hungry childhood"
	elif count.call("guard")<2 and Society.courage(n)>=0.4: n.role="guard"
	elif count.call("farmer",n.home)==0: n.role="farmer"
	elif count.call("baker",n.home)==0: n.role="baker"
	else:
		var trades: Array=n.parents.map(func(id): return sim.npcs[id].role).filter(func(role): return role in ["farmer","baker","wanderer"])
		n.role="wanderer" if n.explore or trades.is_empty() else trades[sim.rng.randi_range(0,trades.size()-1)]
	n.goal={}
	sim.remember(n,"Came of age and became a %s." % n.role)
	sim.record("%s came of age and became a %s%s." % [n.name,n.role,why])
	sim.note("%s came of age as a %s%s" % [n.name,n.role,why])

# --- Death. `end` is what they died of.
func pass_away(n: Dictionary,end: String) -> void:
	if not n.alive: return
	n.alive=false
	n.died=sim.day
	n.end=end
	n.held=0
	n.action="deceased"
	n.target=n.pos
	for table in [sim.llm_proposals,sim.intents,sim.scares,sim.detours,asked]: table.erase(int(n.id))
	sim.justice.forget(int(n.id))
	sim.record("%s died of %s in %s, aged %d." % [n.name,end,Realm.location_name(n.pos),age(n)])
	sim.note("%s died of %s at %d" % [n.name,end,age(n)])
	sim.society.witness("death",int(n.id),int(n.id))
	var offspring:=living(children(n))
	bequeath(n)
	for pair in [[living([int(n.partner)]),"partner"],[offspring,"parent"],[living(n.parents),"child"],[living(siblings(n)),"sibling"]]:
		for id in pair[0]: sim.remember(sim.npcs[id],"Lost my %s %s to %s." % [pair[1],n.name,end])
	for id in offspring: hand_down(n,sim.npcs[id])
	if n.partner>=0: sim.npcs[n.partner].partner=NOBODY
	n.partner=NOBODY
	# A long line of ancestors must not fill the save.
	for key in ["facts","past"]: n[key]=[]
	for key in ["bonds","ties","relations","goal"]: n[key]={}

func heirs(n: Dictionary) -> Array:
	for group in [[int(n.partner)],children(n),n.parents,siblings(n)]:
		if not living(group).is_empty(): return living(group)
	# Without family, a true friend.
	var friend:=NOBODY
	for other in sim.npcs:
		if other.alive and Society.friendship(n,other.id)>=10 and (friend==NOBODY or Society.friendship(n,other.id)>Society.friendship(n,friend)): friend=int(other.id)
	return [] if friend==NOBODY else [friend]

func bequeath(n: Dictionary) -> void:
	var to:=heirs(n)
	var left:=0
	for item in ["gold","food","goods","wheat","flour"]:
		left+=int(n[item])
		if to.is_empty(): Society.transfer(n,sim.markets[n.village],item,int(n[item]))
		for i in to.size(): Society.transfer(n,sim.npcs[to[i]],item,ceili(float(n[item])/(to.size()-i)))
	if left==0: return
	var names: Array=to.map(func(id): return sim.npcs[id].name)
	sim.record("What %s owned went to %s." % [n.name,"the village" if to.is_empty() else listed(names)])
	sim.note("%s left everything to %s" % [n.name,"the village" if to.is_empty() else listed(names)])

# Children grow up with their parents' stories: half of a strong grudge or debt of thanks lives on.
func hand_down(n: Dictionary,child: Dictionary) -> void:
	for key in n.bonds:
		var who:=int(key)
		if who==child.id or (who>=0 and not sim.npcs[who].alive): continue
		for kind in ["grudge","gratitude"]:
			var strength:=Society.feel(n,who,kind)
			if strength<4.0: continue
			Society.adjust(child,who,kind,strength*0.5)
			sim.remember(child,"%s never forgot what %s did %s us." % [n.name,sim.society.name_of(who),"to" if kind=="grudge" else "for"])
			sim.note("%s inherited %s's %s %s %s" % [child.name,n.name,kind,"against" if kind=="grudge" else "toward",sim.society.name_of(who)])

# --- Once a day
func new_day() -> void:
	for n in sim.npcs.duplicate():
		if n.alive and age(n)>=n.span: pass_away(n,"old age")
	for n in sim.npcs:
		if n.alive and is_child(n) and age(n)>=ADULT: come_of_age(n)
	for n in sim.npcs.duplicate():
		if not n.alive or n.partner<n.id: continue # Each couple once.
		var other: Dictionary=sim.npcs[n.partner]
		if minf(Society.opinion(n,other.id),Society.opinion(other,n.id))<=-3.0: part(n)
		elif ready_for_child(n,other) and sim.rng.randf()<0.6: birth(n,other)
	take_over()
	welcome()
	share()

# Nobody else grows the bread: an empty farm or oven is taken over by a neighbor.
func take_over() -> void:
	for home in Realm.VILLAGES.size():
		var residents: Array=sim.npcs.filter(func(n): return n.alive and not is_child(n) and n.home==home)
		for trade in ["farmer","baker"]:
			if residents.any(func(n): return n.role==trade): continue
			var able: Array=residents.filter(func(n): return n.role=="wanderer" or (trade=="farmer" and n.role=="baker"))
			if able.is_empty(): continue
			able[0].role=trade
			able[0].goal={}
			sim.remember(able[0],"Took over as the %s of %s." % [trade,Realm.VILLAGES[home].name])
			sim.record("%s took over as the %s of %s." % [able[0].name,trade,Realm.VILLAGES[home].name])
			sim.note("%s took over as %s" % [able[0].name,trade])

# A village purse that grows too heavy pays for common work, or the coins of the dead would never return.
func share() -> void:
	for home in sim.markets.size():
		var residents: Array=sim.npcs.filter(func(n): return n.alive and not is_child(n) and n.home==home and n.role!="bandit")
		while sim.markets[home].gold>PURSE and not residents.is_empty():
			residents.sort_custom(func(a,b): return a.gold<b.gold or (a.gold==b.gold and a.id<b.id))
			if not Society.transfer(sim.markets[home],residents[0],"gold",1): break

# When the villages empty, someone from beyond the mountains comes to stay. They bring nothing.
func welcome() -> void:
	var adults: Array=sim.npcs.filter(func(n): return n.alive and not is_child(n))
	var seat:=free_seat()
	if adults.size()>=FEW or seat<0 or sim.npcs.size()>=MAX_ROWS: return
	var count:=func(home: int) -> int: return adults.filter(func(n): return n.home==home).size()
	var home:=0
	for v in Realm.VILLAGES.size():
		if sim.markets[v].food>0 and (sim.markets[home].food==0 or count.call(v)<count.call(home)): home=v
	if sim.markets[home].food==0: return
	var n:=person(home,Realm.VILLAGES[home].pos+Vector2(0,60),sim.rng.randi_range(20,30))
	n.role="farmer" if not adults.any(func(other): return other.role=="farmer" and other.home==home) else ("baker" if not adults.any(func(other): return other.role=="baker" and other.home==home) else "wanderer")
	# Without these the roads would become empty, and safe, forever.
	if n.role=="wanderer":
		if not adults.any(func(other): return other.role=="guard"): n.role="guard"
		elif not adults.any(func(other): return other.role=="bandit"): n.role="bandit"
	if n.role=="bandit":
		n.pos=Justice.CAMP+Vector2(0,60)
		n.target=n.pos
		n.village=Realm.nearest_village(n.pos)
	n.social=sim.rng.randf()<0.5
	n.explore=n.role=="wanderer"
	n.color=sim.COLORS[int(n.id)%sim.COLORS.size()]
	settle(n,seat)
	sim.record("%s, a %s, came to live in %s." % [n.name,n.role,"the bandit camp" if n.role=="bandit" else Realm.VILLAGES[home].name])
	sim.note("%s settled in %s" % [n.name,Realm.VILLAGES[home].name])

# --- Words
static func listed(names: Array) -> String:
	return str(names[0]) if names.size()==1 else ", ".join(names.slice(0,-1))+" and "+str(names[-1])

func about(n: Dictionary) -> String:
	var parts: Array=["Age %d" % age(n)]
	if n.partner>=0: parts.append("married to "+sim.npcs[n.partner].name)
	var young:=living(children(n)).map(func(id): return sim.npcs[id].name)
	if not young.is_empty(): parts.append("parent of "+listed(young))
	if is_child(n): parts.append("child of "+listed(n.parents.map(func(id): return sim.npcs[id].name)))
	return ", ".join(parts)

# For the villager's own prompt, and only when it was asked about: Qwen3 answers unrelated questions
# with its age. Naming a relative counts as asking.
func told(n: Dictionary,mentioned: String) -> String:
	var kin:=household(n).any(func(id): return mentioned.containsn(sim.npcs[id].name))
	if not kin and RegEx.create_from_string("(?i)\\b(old|age|young|born|famil(y|ies)|marr(y|ied|iage)|wife|husband|spouse|partner|child|children|kids?|sons?|daughters?|parents?|mother|father|love)\\b").search(mentioned)==null: return ""
	var text: String="You are %d years old." % age(n)
	if n.partner>=0: text+=" You are married to %s." % sim.npcs[n.partner].name
	var young:=living(children(n)).slice(0,2).map(func(id): return sim.npcs[id].name)
	if not young.is_empty(): text+=" Your %s %s." % ["child is" if young.size()==1 else "children are",listed(young)]
	return text

# --- Saves
static func valid(n: Dictionary,count: int,day: int) -> bool:
	if n.born>day or n.span<1 or n.span>200 or n.partner<NOBODY or n.partner==-1 or n.partner>=count or n.partner==n.id: return false
	if n.parents.size()>2 or n.hard<0: return false
	for i in n.parents.size():
		if not Society.number(n.parents[i]) or n.parents[i]<0 or n.parents[i]>=n.id: return false
		n.parents[i]=int(n.parents[i])
	if n.parents.size()==2 and n.parents[0]==n.parents[1]: return false
	if n.role=="child" and n.parents.size()!=2: return false
	# Everyone comes of age on the day they turn 18.
	if n.alive and (n.role=="child")!=(day-n.born<ADULT): return false
	for key in n.traits:
		if not key in ["honesty","generosity","courage"] or not Society.number(n.traits[key]) or n.traits[key]<0 or n.traits[key]>=1: return false
	return true

# Families only as the rules could have formed them. Checked once every row of a save is known.
static func consistent(rows: Array) -> bool:
	for n in rows:
		if n.parents.any(func(id): return n.born-rows[id].born<ADULT): return false
		if n.partner<0: continue
		var other: Dictionary=rows[n.partner]
		if other.partner!=n.id or not n.alive or not other.alive or is_child(n) or is_child(other): return false
		if absi(n.born-other.born)>AGE_GAP or related(rows,n,other): return false
	return true

# Who acts in which seat. Rebuilt when a save has none, or a damaged one. Empty if too many are alive.
static func seating(rows: Array,data) -> Array[int]:
	var alive: Array=rows.filter(func(n): return n.alive).map(func(n): return int(n.id))
	var result: Array[int]=[]
	if data is Array and data.size()==SEATS and data.all(func(id): return Society.number(id) and id>=-1 and id<rows.size()):
		for id in data: result.append(int(id))
		if alive.all(func(id): return result.count(id)==1): return result
	result.clear()
	if alive.size()>SEATS: return result
	for i in SEATS: result.append(i if alive.has(i) else -1)
	for id in alive:
		if not result.has(id): result[result.find(-1)]=id
	return result

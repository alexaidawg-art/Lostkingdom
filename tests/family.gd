extends SceneTree
## Age, marriage, children, growing up, death, inheritance and older saves.
const Simulation=preload("res://scripts/simulation.gd")
const Society=preload("res://scripts/society.gd")
const Justice=preload("res://scripts/justice.gd")
const Family=preload("res://scripts/family.gd")
const LocalLLM=preload("res://scripts/local_llm.gd")
var passed:=0
var failed:=0
var game

func _initialize() -> void:
	call_deferred("run")

func check(value: bool,description: String) -> void:
	if value:
		passed+=1
		print("PASS: ",description)
	else:
		failed+=1
		push_error("FAIL: "+description)

# Noon in Briarwick with only these people nearby; everyone is 30 unless a test says otherwise.
func scene(ids: Array):
	var sim=Simulation.new()
	sim.speech_terrain=game.terrain
	sim.hour=12.0
	sim.day=100
	for n in sim.npcs:
		put(n,Vector2(2900,1900),5)
		n.merge({"born":70,"span":80,"action":"work"},true)
	for i in ids.size(): put(sim.npcs[ids[i]],Vector2(450,600)+Vector2(i*25,0),0)
	return sim

func put(n: Dictionary,p: Vector2,village: int) -> void:
	n.pos=p
	n.target=p
	n.village=village

func court(a: Dictionary,b: Dictionary) -> void:
	for pair in [[a,b],[b,a]]:
		pair[0].relations[str(pair[1].id)]=15
		Society.adjust(pair[0],pair[1].id,"trust",3.0)

func wed(sim,a: int,b: int) -> void:
	court(sim.npcs[a],sim.npcs[b])
	sim.family.propose(sim.npcs[a],sim.npcs[b])

func totals(sim) -> Array:
	return ["gold","food","goods","wheat","flour"].map(func(item): return sim.total(item))

func offers(sim,a: int) -> bool:
	return sim.society.candidates(sim.npcs[a]).any(func(option): return option.verb=="propose")

func run() -> void:
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	marriage()
	children()
	growing_up()
	death()
	turns()
	saves()
	screens()
	print("RESULT: %d passed / %d failed" % [passed,failed])
	game.queue_free()
	await process_frame
	quit(0 if failed==0 else 1)

func marriage() -> void:
	var sim=scene([0,1,2])
	var a: Dictionary=sim.npcs[0]
	var b: Dictionary=sim.npcs[1]
	check(not offers(sim,0),"strangers do not marry")
	court(a,b)
	check(offers(sim,0),"adults who trust each other may")
	for case in [["a child",{"role":"child"}],["someone of 17",{"born":83}],["someone married",{"partner":5}],["someone far older",{"born":70-Family.AGE_GAP-1}],["a prisoner",{"held":9999}],["a bandit",{"role":"bandit"}],["a sibling",{"parents":[7,8]}]]:
		var before: Dictionary=b.duplicate(true)
		a.parents=[7,9] if case[0]=="a sibling" else []
		b.merge(case[1],true)
		check(not sim.family.suits(a,b) and not sim.family.suits(b,a),"nobody proposes to "+case[0])
		b.merge(before,true)
		a.parents=[]
	b.relations={}
	sim.family.propose(a,b)
	check(a.partner==-2 and b.partner==-2 and not sim.family.suits(a,b),"feelings must be mutual, and a refusal is not asked again at once")
	sim.day+=Family.PRIDE
	court(b,a)
	check(offers(sim,0),"later they may try again")
	sim.family.propose(a,b)
	check(a.partner==1 and b.partner==0 and a.home==b.home and not Society.belief(sim.npcs[2],sim.deeds).is_empty(),"a marriage joins two people and the village hears of it")
	for i in 3: Society.adjust(a,1,"grudge",10.0)
	Society.adjust(a,1,"trust",-20.0)
	sim.family.new_day()
	check(a.partner==-2 and b.partner==-2,"a bitter couple parts")

func children() -> void:
	var sim=scene([0,1])
	wed(sim,0,1)
	var a: Dictionary=sim.npcs[0]
	var b: Dictionary=sim.npcs[1]
	a.merge({"food":3,"reserve":80.0},true)
	b.merge({"food":3,"reserve":80.0},true)
	check(sim.family.ready_for_child(a,b),"a fed couple in a fed village can have a child")
	sim.markets[0].food=0
	check(not sim.family.ready_for_child(a,b),"not when the village has no food")
	sim.markets[0].food=20
	a.food=0; b.food=0
	check(not sim.family.ready_for_child(a,b),"nor when they have none")
	a.food=3
	a.born=sim.day-46
	b.born=sim.day-46
	check(not sim.family.ready_for_child(a,b),"nor late in life")
	a.born=70
	b.born=70
	b.partner=-2
	check(not sim.family.ready_for_child(a,b),"nor unless both are married to each other")
	b.partner=0
	b.merge({"role":"child","born":90},true)
	check(not sim.family.ready_for_child(a,b),"and both are adults")
	b.merge({"role":"baker","born":70,"alive":false},true)
	check(not sim.family.ready_for_child(a,b),"and alive")
	b.alive=true
	var before:=totals(sim)
	var n: Dictionary=sim.family.birth(a,b)
	check(n.role=="child" and n.parents==[0,1] and sim.family.age(n)==0 and totals(sim)==before,"a child is born with empty pockets")
	var fair:=true
	for f in [Society.honesty,Society.generosity,Society.courage]:
		if f.call(n)<minf(f.call(a),f.call(b))-0.21 or f.call(n)>maxf(f.call(a),f.call(b))+0.21: fair=false
	check(fair,"with a mix of both parents' character")
	check(not sim.family.ready_for_child(a,b),"the next one takes some years")
	check(sim.npcs.map(func(o): return o.name).count(n.name)==1,"the name is new")
	n.reserve=20.0
	var had: int=a.food+b.food
	sim.family.raise(n,false)
	check(n.reserve>60 and a.food+b.food==had-1,"a hungry child eats from a parent's pocket")
	a.food=0; b.food=0; a.gold=5; n.reserve=20.0
	var stock: int=sim.markets[0].food
	sim.family.raise(n,false)
	check(n.reserve>60 and a.gold<5 and sim.markets[0].food==stock-1,"or from the market, and the parent pays")
	a.gold=0; b.gold=0; n.reserve=20.0
	var sum:=totals(sim)
	stock=sim.markets[0].food
	sim.family.raise(n,false)
	check(n.reserve>60 and sim.markets[0].food==stock-1 and totals(sim)[0]==sum[0] and totals(sim)[1]==sum[1]-1,"the village feeds a child whose parents cannot pay")
	n.reserve=20.0
	sim.markets[0].food=0
	sim.family.raise(n,false)
	check(n.reserve<=20 and n.hard>0,"with no food anywhere it goes hungry")
	var bandit: Dictionary=sim.npcs[21]
	put(bandit,n.pos+Vector2(20,0),0)
	n.food=1
	bandit.merge({"food":0,"gold":0,"reserve":30.0},true)
	var harmed: bool=sim.society.candidates(bandit).any(func(option): return option.who==n.id and option.verb!="give")
	check(not harmed and not sim.society.traveler_steals(n) and not sim.society.sells_to_traveler(n) and not sim.family.suits(a,n),"children are not robbed, accused, traded with or courted")
	check(not sim.propose_llm(n.id,"socialize") and not game.start_thought(n,{}),"the language model does not speak or choose for a child")
	while sim.family.free_seat()>=0: sim.family.birth(a,b)
	check(sim.npcs.filter(func(o): return o.alive).size()==Family.SEATS and sim.family.birth(a,b).is_empty(),"the kingdom has room for %d" % Family.SEATS)

func grown(setup: Callable) -> Dictionary:
	var sim=scene([0,1])
	wed(sim,0,1)
	var n: Dictionary=sim.family.birth(sim.npcs[0],sim.npcs[1])
	n.born=sim.day-18
	n.traits={"honesty":0.6,"generosity":0.5,"courage":0.6}
	n.explore=false
	setup.call(sim,n)
	sim.family.come_of_age(n)
	return n

func growing_up() -> void:
	check(grown(func(_sim,_n): pass).role in ["farmer","baker"],"a child usually learns a parent's trade")
	check(grown(func(_sim,n): Society.adjust(n,21,"grudge",5.0)).role=="guard","one wronged by bandits becomes a guard")
	check(grown(func(_sim,n):
		n.hard=8
		n.traits.honesty=0.2).role=="bandit","a starved and unscrupulous one turns to robbery")
	check(grown(func(_sim,n): n.hard=8).role!="bandit","an honest one does not")
	check(grown(func(sim,_n): sim.npcs[1].role="wanderer").role=="baker","a village without a baker gets one")

func death() -> void:
	var sim=scene([0,1,2])
	wed(sim,0,1)
	var a: Dictionary=sim.npcs[0]
	var n: Dictionary=sim.family.birth(a,sim.npcs[1])
	a.merge({"gold":9,"food":3,"goods":1,"wheat":2,"flour":1},true)
	Society.adjust(a,21,"grudge",10.0)
	Society.adjust(a,-1,"gratitude",12.0)
	var before:=totals(sim)
	var widow: int=sim.npcs[1].gold
	a.born=sim.day-a.span
	sim.family.new_day()
	check(not a.alive and a.end=="old age" and a.action=="deceased","old age ends a life")
	check(sim.npcs[1].gold>=widow+9 and a.gold+a.food+a.goods+a.wheat+a.flour==0 and totals(sim)==before,"the widow inherits everything, and nothing is lost")
	check(Society.feel(n,21,"grudge")==5.0 and Society.feel(n,-1,"gratitude")==6.0,"the child inherits half of a grudge and of a kindness")
	check(sim.npcs[1].partner==-2 and sim.npcs[1].memory.any(func(line): return line.begins_with("Lost my partner")),"the widow mourns and is free")
	check(not Society.belief(sim.npcs[2],sim.deeds).is_empty() or sim.npcs[2].facts.any(func(fact): return fact.kind=="death"),"neighbors know of the death")
	var second: Dictionary=sim.family.birth(sim.npcs[1],sim.npcs[2])
	sim.npcs[1].gold=5
	before=totals(sim)
	sim.family.pass_away(sim.npcs[1],"hunger")
	check(n.gold+second.gold==5 and absi(n.gold-second.gold)==1 and totals(sim)==before,"children share an estate")
	var alone=scene([4])
	alone.npcs[4].merge({"gold":7,"village":0},true)
	before=totals(alone)
	var purse: int=alone.markets[0].gold
	alone.family.pass_away(alone.npcs[4],"old age")
	check(alone.markets[0].gold==purse+7 and totals(alone)==before,"without family or friends it goes to the village")
	alone.markets[0].gold=Family.PURSE+3
	alone.family.share()
	check(alone.markets[0].gold==Family.PURSE and totals(alone)[0]==before[0]+Family.PURSE+3-purse-7,"which pays out what its purse cannot hold")
	var empty=scene([])
	for person in empty.npcs.slice(0,10): empty.family.pass_away(person,"old age")
	before=totals(empty)
	empty.family.take_over()
	empty.family.welcome()
	check(empty.npcs.size()==25 and empty.npcs[24].gold==0 and totals(empty)==before,"settlers come to an emptying kingdom and bring nothing")
	check(empty.npcs.filter(func(o): return o.alive and o.role=="farmer").size()>=1,"and somebody still farms")

func turns() -> void:
	var sim=Simulation.new()
	sim.day=100
	for n in sim.npcs: n.merge({"born":70,"span":80},true)
	for i in 6: sim.family.birth(sim.npcs[0],sim.npcs[1])
	var order: Array=[]
	for i in Family.SEATS*2:
		order.append(sim.cursor)
		sim.cursor=Simulation.next_seat(sim.cursor)
	var even: Array=range(0,72,2).map(func(i): return order[i])
	check(even==range(18)+range(18) and range(36).all(func(seat): return order.count(seat)==2),"births do not change the villagers' pace")
	var seat: int=sim.seats.find(24)
	sim.family.pass_away(sim.npcs[24],"hunger")
	var next: Dictionary=sim.family.birth(sim.npcs[0],sim.npcs[1])
	check(sim.seats[seat]==next.id and sim.seats.count(24)==0,"a newborn takes a seat that death left empty")

func saves() -> void:
	var sim=scene([0,1])
	wed(sim,0,1)
	sim.family.birth(sim.npcs[0],sim.npcs[1])
	sim.family.pass_away(sim.npcs[5],"old age")
	for n in sim.npcs: n.fatigue=0.25 # Text rounds the last digit of an arbitrary fraction.
	var text:=JSON.stringify(sim.serialize())
	var copy=Simulation.new()
	check(copy.restore(JSON.parse_string(text)) and JSON.stringify(copy.serialize())==text,"families survive saving and loading")
	for rows in [18,24]:
		var old: Dictionary=JSON.parse_string(JSON.stringify(Simulation.new().serialize()))
		old.erase("seats")
		old.day=57
		old.npcs=old.npcs.slice(0,rows)
		for n in old.npcs:
			for key in ["born","span","partner","parents","traits","hard","last_birth","died","end"]: n.erase(key)
		var loaded=Simulation.new()
		var ages: Array=[]
		if loaded.restore(old): ages=loaded.npcs.map(func(n): return loaded.family.age(n))
		check(ages.size()==24 and ages.min()>=20 and ages.max()<=50,"a world of %d from before v0.10 loads, with everyone between 20 and 50" % rows)
	for damage in [["partner",0],["partner",99],["parents",[99]],["parents","x"],["born",9999],["span",0],["traits",{"courage":7}],["traits",{"evil":0.5}]]:
		var bad: Dictionary=JSON.parse_string(text)
		bad.npcs[2][damage[0]]=damage[1]
		check(not Simulation.new().restore(bad),"a damaged %s is refused: %s" % damage)
	# Families that could never have formed. Row 24 is the child of 0 and 1, who are married; 5 is dead.
	var pair:=func(rows: Array,x: int,y: int) -> void:
		for id in [0,1]: rows[id].partner=-2
		rows[x].partner=y
		rows[y].partner=x
	for case in [
		["a marriage with a child",func(rows): pair.call(rows,2,24)],
		["a marriage with someone of 17",func(rows):
			rows[3].born=83
			pair.call(rows,2,3)],
		["a marriage with the dead",func(rows): pair.call(rows,2,5)],
		["a marriage only one of them knows of",func(rows): rows[1].partner=-2],
		["a marriage between siblings",func(rows):
			for id in [10,11]: rows[id].parents=[2,3]
			for id in [2,3]: rows[id].born=40
			pair.call(rows,10,11)],
		["a marriage far apart in age",func(rows):
			rows[3].born=70-Family.AGE_GAP-1
			pair.call(rows,2,3)],
		["the same parent twice",func(rows): rows[24].parents=[1,1]],
		["a child without parents",func(rows): rows[24].parents=[]],
		["a child with one parent",func(rows): rows[24].parents=[1]],
		["a child with a trade",func(rows): rows[24].role="farmer"],
		["an adult still called a child",func(rows): rows[2].role="child"],
		["a parent who was a child at the birth",func(rows): rows[1].born=90]]:
		var broken: Dictionary=JSON.parse_string(text)
		case[1].call(broken.npcs)
		var world=Simulation.new()
		world.npcs[0].gold=77
		check(not world.restore(broken) and world.npcs[0].gold==77 and world.npcs.size()==24,"a save with %s is refused, and the world stays as it was" % case[0])
	var odd: Dictionary=JSON.parse_string(text)
	odd.seats=[3,3,3]
	var mended=Simulation.new()
	check(mended.restore(odd) and mended.npcs.all(func(n): return mended.seats.count(int(n.id))==(1 if n.alive else 0) or (not n.alive and mended.seats.count(int(n.id))<=1)),"damaged seats are laid out again")

func screens() -> void:
	var sim=game.sim
	wed(sim,0,1)
	var n: Dictionary=sim.family.birth(sim.npcs[0],sim.npcs[1])
	check(game.npc_details(sim.npcs[0],"Hi").contains("married to Bram, parent of "+n.name) and game.npc_details(n,"Hi").contains("child of Elara and Bram"),"the panel shows the family")
	check(sim.family.told(sim.npcs[0],"Are you married?").contains("married to Bram") and sim.family.told(sim.npcs[0],"Where is Bram?")!="","a villager asked about their family can answer")
	check(sim.family.told(sim.npcs[0],"Are you hungry?")=="" and sim.society.inner_state(sim.npcs[0]).family=="","and is not told about it otherwise")
	check(sim.player_visit(n) in Family.CHILD_LINES,"a child answers simply")
	check(LocalLLM.ACTIONS.has("propose"),"the model may choose a proposal the rules allow")

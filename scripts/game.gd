extends Node2D
const Realm=preload("res://scripts/realm.gd")
const Terrain=preload("res://scripts/terrain.gd")
const Simulation=preload("res://scripts/simulation.gd")
const LocalLLM=preload("res://scripts/local_llm.gd")
const Speech=preload("res://scripts/speech.gd")
const MapView=preload("res://scripts/map_view.gd")
const SAVE_PATH="user://lost_kingdom_v1.json"
const MAX_HP=100
var terrain
var sim=Simulation.new()
var llm
var llm_cursor := 0
var speech_volume: String="talk"
var speech_volume_button: Button
# Player questions waiting for the shared model, oldest first.
const MAX_PLAYER_REQUESTS:=4
var player_requests: Array[Dictionary]=[]
var active_speech: Dictionary={}
var thought_targets: Dictionary={} # Who each option concerned when the model was asked.
var player:=Realm.SPAWN
var camera: Camera2D
var hp:=100
# The Traveler's pockets live in the simulation, so exchanges follow the same rules as everyone's.
var gold: int:
	get: return sim.traveler.gold
	set(value): sim.traveler.gold=value
var provisions: int:
	get: return sim.traveler.food
	set(value): sim.traveler.food=value
var wheat: int:
	get: return sim.traveler.wheat
	set(value): sim.traveler.wheat=value
var flour: int:
	get: return sim.traveler.flour
	set(value): sim.traveler.flour=value
var tools: int:
	get: return sim.traveler.goods
	set(value): sim.traveler.goods=value
var potions:=2
var relics: Array=[]
var enemies: Array[Dictionary]=[]
var victory:=false
var sword_timer:=0.0
var hurt_timer:=0.0
var face:=Vector2.DOWN
var anim:=0.0
var autosave:=0.0
var online_timer:=0.0
var notice_timer:=0.0
var selected_npc:=-1
var modal:=""
var hud: Control
var status: Label
var hint: Label
var notice: Label
var location: Label
var time_label: Label
var quest: Label
var info_panel: Panel
var info_title: Label
var info_text: RichTextLabel
var day_tint: CanvasModulate
var map_view: Control
var chat_input: LineEdit
var ask_button: Button
var llm_button: Button
var give_button: Button
var buy_food_button: Button
var buy_draught_button: Button
var market_buttons: Dictionary={} # Other market deals, by kind.
var deal_buttons: Dictionary={} # Dealings with the selected villager, by name.
var demand_buttons: Dictionary={} # Answers to a robber or a guard.
const MOURNING:=20 # Days a grave is shown.
var blows: Dictionary={} # Seconds until each attacking bandit can strike again, by id.
var steal_armed:=-1 # Stealing takes two taps, so nobody does it by accident.
var health_bar: ProgressBar
var touch_vector:=Vector2.ZERO
var joystick_id:=-1
var joystick_center:=Vector2(104,536)
var joystick_visual: Control
var rng:=RandomNumberGenerator.new()
var font: Font=ThemeDB.fallback_font
var debug_no_save:=false
var save_path:=SAVE_PATH
var save_blocked:=false
var load_notice:=""

func _ready() -> void:
	# A test script replaces the scene tree, so it never touches a real save, even without --test.
	debug_no_save=OS.get_cmdline_user_args().has("--test") or get_tree().get_script()!=null
	rng.seed=56214
	terrain=Terrain.new()
	add_child(terrain)
	terrain.z_index=-2
	sim.speech_terrain=terrain
	day_tint=CanvasModulate.new()
	add_child(day_tint)
	camera=Camera2D.new()
	add_child(camera)
	camera.position=player
	camera.zoom=Vector2(1.22,1.22)
	camera.position_smoothing_enabled=true
	camera.position_smoothing_speed=9
	# Follow in step with movement, which also runs on physics frames.
	camera.process_callback=Camera2D.CAMERA2D_PROCESS_PHYSICS
	camera.limit_left=0; camera.limit_top=0
	camera.limit_right=int(Realm.SIZE.x); camera.limit_bottom=int(Realm.SIZE.y)
	llm=LocalLLM.new()
	add_child(llm)
	llm.answered.connect(llm_answer)
	llm.price_now=func(id: int) -> int: return sim.society.price_for_traveler(sim.npcs[id]) if sim.society.sells_to_traveler(sim.npcs[id]) else 0
	llm.failed.connect(llm_fail)
	make_enemies()
	build_hud()
	if not debug_no_save: load_game()
	camera.position=player
	camera.reset_smoothing()
	flash("Find the three Crown Shards. Speak to villagers, then challenge Blackspire." if load_notice.is_empty() else load_notice)
	update_hud()

func make_enemies() -> void:
	enemies.clear()
	var sites:=[Vector2(650,1120),Vector2(2280,760),Vector2(1300,1800)]
	for i in sites.size():
		for j in 3:
			var p: Vector2=sites[i]+Vector2.from_angle(float(j)*TAU/3)*70
			enemies.append({"id":enemies.size(),"name":["Wraith","Stoneguard","Fen ghoul"][i],"pos":p,"home":p,"hp":48 if j==0 else 24,"max_hp":48 if j==0 else 24,"site":i,"relic":j==0,"boss":false,"cool":0.0})
	for p in [Vector2(860,740),Vector2(1970,820),Vector2(2300,1730),Vector2(1740,1920),Vector2(2870,1370)]:
		enemies.append({"id":enemies.size(),"name":"Hollow scout","pos":p,"home":p,"hp":24,"max_hp":24,"site":-1,"relic":false,"boss":false,"cool":0.0})
	var p:=Realm.ENEMY_CASTLE+Vector2(0,90)
	enemies.append({"id":enemies.size(),"name":"Lord Veyr","pos":p,"home":p,"hp":150,"max_hp":150,"site":-1,"relic":false,"boss":true,"cool":0.0})

func _physics_process(delta: float) -> void:
	if llm_button and llm_button.visible: update_llm_button()
	anim+=delta
	notice_timer=maxf(0,notice_timer-delta)
	sword_timer=maxf(0,sword_timer-delta)
	hurt_timer=maxf(0,hurt_timer-delta)
	if modal=="":
		var movement:=touch_vector
		movement.x+=float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))-float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
		movement.y+=float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))-float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))
		movement=movement.limit_length()
		if movement.length()>.1:
			face=movement.normalized()
			var speed:=180.0 if not Input.is_physical_key_pressed(KEY_SHIFT) else 240.0
			var next:=player+movement*delta*speed
			if terrain.passable(Vector2(next.x,player.y)): player.x=next.x
			if terrain.passable(Vector2(player.x,next.y)): player.y=next.y
		if Input.is_physical_key_pressed(KEY_SPACE): attack()
		camera.position=player
		update_enemies(delta)
		sim.place_traveler(player)
		sim.advance(delta,enemies,terrain)
		update_bandits(delta)
		if not sim.justice.demand.is_empty() and in_combat(): sim.justice.demand={} # Not in the middle of a fight.
		if not sim.justice.demand.is_empty(): show_demand()
		elif sim.accuser>=0:
			var who: Dictionary=sim.npcs[sim.accuser]
			sim.accuser=-1
			flash(who.name+" accuses you of stealing food!"+(" Talk to them to give it back." if not sim.society.owed_by_traveler(who).is_empty() else ""))
		online_timer+=delta
		dispatch_player_request()
		# Idle thoughts wait until a fight is over: the model needs the same processor as the game.
		if player_requests.is_empty() and llm.enabled and online_timer>18 and not llm.busy and not llm.cooling_down() and not in_combat():
			online_timer=0
			background_thought()
		autosave+=delta
		if autosave>30:
			autosave=0
			save_game(false)
	if notice_timer==0: notice.visible=false
	var daylight:=clampf(sin((sim.hour-6.0)*PI/12.0),0.0,1.0)
	day_tint.color=Color("#8397ae").lerp(Color.WHITE,daylight)
	update_hud()
	queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and not chat_input.has_focus():
		match event.physical_keycode:
			KEY_E: interact()
			KEY_T: open_speech()
			KEY_R: heal()
			KEY_M: show_map()
			KEY_J: show_journal()
			KEY_F5: save_game()
			KEY_ESCAPE: close_modal()
	if event is InputEventScreenTouch:
		if event.pressed and modal=="" and OS.has_feature("mobile"):
			if Rect2(899,484,225,57).has_point(event.position):
				attack()
				get_viewport().set_input_as_handled()
				return
			if Rect2(899,551,108,68).has_point(event.position):
				interact()
				get_viewport().set_input_as_handled()
				return
			if Rect2(1015,551,109,68).has_point(event.position):
				heal()
				get_viewport().set_input_as_handled()
				return
		if event.pressed and modal=="" and event.position.distance_to(joystick_center)<95:
			joystick_id=event.index
			touch_vector=((event.position-joystick_center)/55).limit_length()
		elif not event.pressed and event.index==joystick_id:
			joystick_id=-1
			touch_vector=Vector2.ZERO
	if event is InputEventScreenDrag and event.index==joystick_id:
		touch_vector=((event.position-joystick_center)/55).limit_length()
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not OS.has_feature("mobile"):
		if event.pressed and modal=="" and event.position.distance_to(joystick_center)<95:
			joystick_id=-2
			touch_vector=((event.position-joystick_center)/55).limit_length()
		elif not event.pressed and joystick_id==-2:
			joystick_id=-1
			touch_vector=Vector2.ZERO
	if event is InputEventMouseMotion and joystick_id==-2:
		touch_vector=((event.position-joystick_center)/55).limit_length()

func update_enemies(delta: float) -> void:
	for e in enemies:
		if e.hp<=0: continue
		e.cool=maxf(0.0,e.cool-delta)
		if e.boss and relics.size()<3: continue
		var range_to: float=e.pos.distance_to(player)
		# Once an enemy gives up it goes all the way home. Deciding afresh every frame made it shake at
		# the edge of its territory.
		if e.pos.distance_to(e.home)>=280: e.returning=true
		elif e.pos.distance_to(e.home)<5: e.returning=false
		if range_to<180 and not e.get("returning",false):
			# Stop at arm's length instead of standing inside the player.
			if range_to>20: e.pos=e.pos.move_toward(player,minf(range_to-20,delta*(76 if e.boss else 62)))
			if range_to<25 and e.cool<=0:
				e.cool=1.2
				damage(18 if e.boss else 9)
		else:
			e.pos=e.pos.move_toward(e.home,delta*45)

# Bandits the Traveler refused. The simulation moves them; the blows land here.
func update_bandits(delta: float) -> void:
	for id in sim.justice.hostile.keys():
		if not sim.npcs[id].alive or sim.npcs[id].held>0:
			sim.justice.hostile.erase(id)
			blows.erase(id)
			continue
		blows[id]=maxf(0.0,float(blows.get(id,0.6))-delta)
		if sim.npcs[id].pos.distance_to(player)<30 and blows[id]<=0:
			blows[id]=1.3
			damage(7,id)

func show_demand() -> void:
	var asker: Dictionary=sim.npcs[sim.justice.demand.who]
	if sim.justice.demand.kind=="rob":
		open_panel("demand",asker.name+" blocks your way","“Your food or your coins, Traveler!”\n\nYou carry %d food and %d gold. Giving in costs one ration, if you have two, and up to 3 gold. If you refuse, be ready to fight." % [provisions,gold])
		demand_buttons.yes.text="Give in"
		demand_buttons.yes.disabled=false
		demand_buttons.no.text="Refuse"
	else:
		var due: int=sim.justice.fine(asker)
		open_panel("demand",asker.name+" stops you","“Halt, Traveler. You are accused of theft.”\n\nThe fine is %d gold, and it clears your name with the people involved who are here. You have %d gold. If you refuse, %s will not forget it." % [due,gold,asker.name])
		demand_buttons.yes.text="Pay %d gold" % due
		demand_buttons.yes.disabled=gold<due
		demand_buttons.no.text="Refuse"
	for b in demand_buttons.values(): b.show()

func answer_demand(agree: bool) -> void:
	if modal!="demand" or sim.justice.demand.is_empty(): return
	var asked: Dictionary=sim.justice.demand
	sim.justice.demand={}
	close_modal()
	var asker: Dictionary=sim.npcs[asked.who]
	if asked.kind=="rob":
		if agree:
			sim.justice.traveler_gives_in(asked.who)
			flash(asker.name+" takes what they can carry and runs.")
		else:
			sim.justice.traveler_refuses(asked.who)
			blows[asked.who]=0.6
			flash(asker.name+" attacks! Defend yourself.")
	elif agree and sim.justice.traveler_pays(asked.who): flash("You paid the fine.")
	else:
		sim.justice.traveler_refuses(asked.who)
		flash("You refused. "+asker.name+" will ask again tomorrow.")

func in_combat() -> bool:
	if not sim.justice.hostile.is_empty(): return true
	for e in enemies:
		if e.hp>0 and e.pos.distance_to(player)<260 and not (e.boss and relics.size()<3): return true
	return false

func damage(amount: int,bandit: int=-1) -> void:
	if hurt_timer>0: return
	hp=maxi(0,hp-amount)
	hurt_timer=.55
	if hp<=0:
		hp=MAX_HP
		var lost: int=mini(5,gold)
		if bandit>=0: sim.justice.traveler_falls_to(bandit)
		else: sim.loot(-5)
		for id in sim.justice.hostile.keys(): sim.justice.flee(sim.npcs[id])
		sim.justice.hostile.clear()
		player=Realm.SPAWN
		camera.position=player
		camera.reset_smoothing()
		flash("You fell. Aurel's healers restored you; %d gold lost." % lost)

func attack() -> void:
	if modal!="" or sword_timer>0 or hp<=0: return
	sword_timer=.47
	var hit:=false
	for e in enemies:
		if e.hp<=0 or player.distance_to(e.pos)>72: continue
		if e.boss and relics.size()<3:
			flash("The Crown Seal protects Lord Veyr. Recover all three shards.")
			continue
		hit=true
		e.hp=maxi(0,e.hp-24)
		if e.hp==0:
			sim.loot(5 if not e.boss else 30)
			sim.record("The traveler defeated "+e.name+".")
			if e.relic and not relics.has(e.site):
				relics.append(e.site)
				flash("Crown Shard recovered! %d / 3" % relics.size())
			elif e.boss:
				victory=true
				flash("BLACKSPIRE HAS FALLEN. The six villages are free!")
				sim.record("Lord Veyr fell. The kingdom is free.")
				save_game(false)
				show_victory()
			else: flash(e.name+" defeated. +5 gold")
	for id in sim.justice.hostile.keys():
		if player.distance_to(sim.npcs[id].pos)>72: continue
		hit=true
		if sim.justice.traveler_strikes(id,24): flash(sim.npcs[id].name+" yields and gives back what they took from you.")
	if not hit and notice_timer<=0: flash("Sword drawn.")

func heal() -> void:
	if modal!="": return
	if hp>=MAX_HP:
		flash("Health is already full.")
		return
	if potions>0:
		potions-=1
		hp=mini(MAX_HP,hp+48)
		flash("Drank a healing draught.")
	elif player.distance_to(Realm.SPAWN)<190 or Realm.location_name(player) in village_names():
		sim.place_traveler(player)
		if sim.market_deal("inn"):
			hp=MAX_HP
			flash("Rested at the inn for 3 gold.")
		else: flash("The inn costs 3 gold.")
	else: flash("No draughts. Find a village inn.")

func village_names() -> Array:
	var names: Array=[]
	for v in Realm.VILLAGES: names.append(v.name)
	return names

func nearest_npc() -> int:
	var nearest:=-1
	var dist:=92.0
	for n in sim.npcs:
		if not n.alive: continue
		var d: float=player.distance_to(n.pos)
		if d<dist and sim.speech.hearable(player,n.pos,"talk",terrain):
			nearest=int(n.id)
			dist=d
	return nearest

func interact() -> void:
	if modal!="":
		close_modal()
		return
	for v in Realm.VILLAGES:
		if player.distance_to(v.pos)<25:
			open_market()
			return
	var id:=nearest_npc()
	if id>=0:
		selected_npc=id
		sim.place_traveler(player)
		var n: Dictionary=sim.npcs[id]
		var line: String=sim.player_visit(n)
		open_panel("dialogue",n.name+"  •  "+n.role.capitalize(),npc_details(n,line))
		chat_input.show()
		ask_button.show()
		speech_volume_button.show()
		llm_button.show()
		give_button.show()
		update_deals()
		update_llm_button()
		return
	if player.distance_to(Realm.SPAWN)<175:
		open_panel("guide","Aurel Crown","Three shards bind the gate of Blackspire.\n\nWraithwood • Hollowstone Ruins • Gravefen\n\nDefeat the guardian at each shrine, then follow the southern road to Lord Veyr. Talk to villagers, inspect their memories, and purchase supplies at village markets.")
		return
	for v in Realm.VILLAGES:
		if player.distance_to(v.pos)<125:
			open_market()
			return
	flash("Approach a villager, castle gate, or village market.")

func open_market() -> void:
	sim.place_traveler(player)
	var idx:=Realm.nearest_village(player)
	var market: Dictionary=sim.markets[idx]
	open_panel("market",Realm.VILLAGES[idx].name+" market",
		"Rations: %d    Wheat: %d    Flour: %d    Tools: %d    Coins: %d
You have: gold %d, food %d, wheat %d, flour %d, tools %d.

Farmers grow the wheat, wanderers mill it and bakers make the bread. You can work too, and a tool gives you a bigger batch." % [market.food,market.wheat,market.flour,market.goods,market.gold,gold,provisions,wheat,flour,tools])
	info_text.size.y=176
	market_buttons["sell food"].text="Sell ration  •  %dg" % sim.deal_price("sell food")
	market_buttons["mill"].text="Mill (%d)" % wheat
	market_buttons["bake"].text="Bake (%d)" % flour
	buy_food_button.text="Buy ration  •  %dg" % sim.food_price(idx)
	buy_food_button.show()
	buy_draught_button.show()
	for kind in market_buttons: market_buttons[kind].show()

func buy_food() -> void:
	if modal!="market": return
	sim.place_traveler(player)
	flash("Purchased one ration." if sim.market_deal("buy food") else "Not enough gold or no food in stock.")
	open_market()

func market_deal(kind: String) -> void:
	if modal!="market": return
	sim.place_traveler(player)
	if sim.market_deal(kind): flash({"buy tool":"Purchased a tool.","sell food":"Sold one ration.","sell tool":"Sold a tool.","buy wheat":"Bought a sack of wheat.","sell wheat":"Sold a sack of wheat.","buy flour":"Bought a sack of flour.","sell flour":"Sold a sack of flour."}[kind])
	elif kind.begins_with("buy"): flash("Not enough gold or none in stock.")
	else: flash("You have none to sell." if {"sell food":provisions,"sell tool":tools,"sell wheat":wheat,"sell flour":flour}[kind]<=0 else "The market has no room or no coins for that.")
	open_market()

func work_here(job: String) -> void:
	if modal!="market": return
	var before: int=provisions
	if (wheat if job=="mill" else flour)<=0: flash("You need a sack of %s first." % ("wheat" if job=="mill" else "flour"))
	elif not sim.traveler_work(job): flash("You are tired from the last batch. Close the market and let some time pass.")
	else: flash("Milled a sack of flour." if job=="mill" else "Baked %d ration%s." % [provisions-before,"" if provisions-before==1 else "s"])
	open_market()

func buy_draught() -> void:
	if modal!="market": return
	sim.place_traveler(player)
	if sim.market_deal("draught"):
		potions+=1
		flash("Purchased a healing draught.")
	else: flash("A draught costs 4 gold.")
	open_market()

func give_food() -> void:
	if modal!="dialogue" or selected_npc<0: return
	if provisions<=0:
		flash("No rations. Buy food at a village market.")
		return
	var n: Dictionary=sim.npcs[selected_npc]
	if sim.donate(n):
		update_deals()
		info_text.text=npc_details(n,"Thank you, traveler. I will remember your kindness.")
		flash("Gave a ration to "+n.name+".")

func npc_details(n: Dictionary,line: String) -> String:
	var inner: Dictionary=sim.society.inner_state(n)
	var lines: Array=inner.people+inner.facts+n.memory.slice(0,4)
	var memory: String="No memories yet." if lines.is_empty() else "\n".join(lines)
	return "“"+line+"”\n\n"+sim.family.about(n)+"\nGoal: "+Simulation.Society.capital(inner.goal)+"\nNow: "+n.action.capitalize()+"    Food: "+str(n.food)+"    Gold: "+str(n.gold)+"    Bond: "+str(n.affinity)+"\nEnergy: "+str(int(n.reserve))+"/100    Vitality: "+str(int(n.vitality))+"/100\n\nRecent memories\n"+memory

func open_speech() -> void:
	if modal!="": return
	selected_npc=-1
	open_panel("speech","Speak nearby","Your words become a bubble for three seconds. Only people close enough can hear and reply. Change the volume to whisper, talk or shout.")
	chat_input.show()
	ask_button.show()
	speech_volume_button.show()
	llm_button.show()
	update_llm_button()

func cycle_volume() -> void:
	var modes:=["whisper","talk","shout"]
	speech_volume=modes[(modes.find(speech_volume)+1)%modes.size()]
	speech_volume_button.text=speech_volume.capitalize()

func ask_npc() -> void:
	if modal not in ["dialogue","speech"]: return
	var msg: String=Speech.clean(chat_input.text)
	if msg.is_empty(): return
	var preferred:=selected_npc
	chat_input.clear()
	chat_input.release_focus()
	var event: Dictionary=sim.speak(-1,"Traveler",player,msg,speech_volume)
	close_modal()
	if event.is_empty() or event.listeners.is_empty():
		flash("Nobody nearby heard you.")
		return
	# Choose one actual listener, not a global target. Hungry NPCs may ignore the message.
	var listener:=-1
	var distance:=INF
	for id in event.listeners:
		var n: Dictionary=sim.npcs[id]
		if n.reserve<24 or n.action=="shelter": continue
		var d: float=player.distance_squared_to(n.pos)
		if id==preferred: d=-1
		if d<distance:
			listener=id
			distance=d
	if listener<0:
		flash("They heard you, but are attending to urgent needs.")
		return
	sim.acquaint(sim.npcs[listener])
	player_requests.append({"id":listener,"event":event})
	# On a slow phone, answer the oldest question simply rather than dropping it.
	if player_requests.size()>MAX_PLAYER_REQUESTS:
		var oldest: Dictionary=player_requests.pop_front()
		simple_reply(sim.npcs[oldest.id],oldest.event)
	dispatch_player_request()

func perception(n: Dictionary,event: Dictionary) -> Dictionary:
	var nearby: Array=[]
	for other in sim.npcs:
		if other.alive and other.id!=n.id and sim.speech.hearable(n.pos,other.pos,"talk",terrain):
			nearby.append(str(other.name)+" ("+str(other.role)+")")
			if nearby.size()>=3: break
	var state: Dictionary=sim.society.inner_state(n,event.get("text",""))
	state.speaker=event.get("name","")
	state.nearby=nearby
	return state

func start_thought(n: Dictionary,event: Dictionary,urgent: bool=false) -> bool:
	active_speech={}
	if n.role=="child": return false # Children answer only with fixed phrases.
	if not event.is_empty() and event.depth>=Speech.MAX_DEPTH: return false
	var heard: String=event.get("text","")
	var known:=perception(n,event)
	if not llm.ask(n,known.options.keys(),Realm.location_name(n.pos),heard,urgent,known): return false
	active_speech=event.duplicate()
	thought_targets=known.targets
	if not event.is_empty(): sim.speech.consume(int(n.id),int(event.id))
	return true

func dispatch_player_request() -> void:
	if player_requests.is_empty() or llm.busy: return
	var item: Dictionary=player_requests.pop_front()
	var n: Dictionary=sim.npcs[item.id]
	var event: Dictionary=item.event
	if unable_to_reply(n): return
	if llm.enabled and start_thought(n,event,true):
		flash(n.name+" is thinking…")
		return
	simple_reply(n,event)

# Says why, so the player is not left waiting for an answer that will never come.
func unable_to_reply(n: Dictionary) -> bool:
	if n.alive and n.reserve>=24 and n.action!="shelter": return false
	flash(n.name+(" has more urgent needs right now." if n.alive else " can no longer answer."))
	return true

# Stock reply for when the model is off or fails. Uses the same local speech system.
func simple_reply(n: Dictionary,event: Dictionary) -> void:
	sim.speech.consume(int(n.id),int(event.id))
	if unable_to_reply(n): return
	announce(n,sim.npc_speak(n,sim.family.child_line(n) if n.role=="child" else sim.mind.speak(sim.context(n),n.action),"talk",int(event.depth)+1,true,true),true," with a stock phrase")

func announce(n: Dictionary,spoken: Dictionary,to_player: bool,source: String="") -> void:
	if spoken.is_empty(): return
	if sim.speech.hearable(n.pos,player,"talk",terrain):
		if selected_npc==int(n.id) and modal=="dialogue": info_text.text=npc_details(n,spoken.text)
		flash(n.name+" replied nearby"+source+".")
	elif to_player: flash(n.name+" answered, but is out of earshot.")

func background_thought() -> void:
	# Heard speech has priority over idle thoughts; a rotating scan gives villagers fair access.
	for prefer_heard in [true,false]:
		for offset in sim.npcs.size():
			var idx: int=(llm_cursor+offset)%sim.npcs.size()
			var n: Dictionary=sim.npcs[idx]
			if not n.alive or n.role=="child": continue
			var event: Dictionary=sim.speech.peek(int(n.id))
			if not event.is_empty() and event.depth>=Speech.MAX_DEPTH:
				sim.speech.consume(int(n.id),int(event.id))
				event={}
			if prefer_heard and (event.is_empty() or n.reserve<24 or n.action=="shelter"): continue
			if not prefer_heard: event={}
			if start_thought(n,event):
				llm_cursor=(idx+1)%sim.npcs.size()
			return

func llm_answer(id: int,a: String,line: String) -> void:
	var event:=active_speech
	active_speech={}
	if id<0 or id>=sim.npcs.size(): return
	var n: Dictionary=sim.npcs[id]
	if not n.alive: return
	var danger:=false
	for e in enemies:
		if e.hp>0 and n.pos.distance_to(e.pos)<145: danger=true
	var to_player: bool=event.get("speaker",0)==-1
	# Villagers drop stale small talk, along with whatever it made them want to do. The player gets an
	# answer however slow the phone is.
	if not event.is_empty() and not to_player and float(event.heard_until)<=sim.speech.time: return
	if not danger: sim.propose_llm(id,a,thought_targets.get(a,Simulation.Society.UNKNOWN))
	# A delayed answer is spoken where the NPC actually is; never inject it into a distant player panel.
	if danger or n.reserve<24:
		if to_player: flash(n.name+" has more urgent needs right now.")
		return
	var depth: int=0 if event.is_empty() else int(event.depth)+1
	announce(n,sim.npc_speak(n,line,"talk",depth,false,to_player),to_player," with a stock phrase" if llm.replaced else "")

func llm_fail(reason: String) -> void:
	update_llm_button()
	if not llm.enabled or llm.failure_streak<=1 or modal=="dialogue": flash(reason)
	answer_pending_player()

# The model will not answer the question in progress, so give the simple reply instead.
func answer_pending_player() -> void:
	var event:=active_speech
	active_speech={}
	if event.get("speaker",0)==-1 and llm.pending_id>=0 and llm.pending_id<sim.npcs.size(): simple_reply(sim.npcs[llm.pending_id],event)

func toggle_llm() -> void:
	llm.set_enabled(not llm.enabled)
	if not llm.enabled: answer_pending_player()
	update_llm_button()
	flash(("On-device native LLM enabled." if llm.native_supported else "Local endpoint 127.0.0.1:8080 enabled.") if llm.enabled else "Embedded model active.")

func update_llm_button() -> void:
	if llm_button: llm_button.text="GGUF: "+llm.status()

func flash(message: String) -> void:
	if notice:
		notice.text=message
		notice.visible=true
		notice_timer=5

func show_map() -> void:
	if modal=="map":
		close_modal()
		return
	open_panel("map","The six settlements","")
	map_view.player=player
	map_view.relics=relics
	map_view.show()
	map_view.queue_redraw()

# What the player can do with the selected villager right now.
func update_deals() -> void:
	steal_armed=-1
	info_text.size.y=228
	var n: Dictionary=sim.npcs[selected_npc]
	var sells: bool=sim.society.sells_to_traveler(n)
	deal_buttons.buy.text="Buy ration  •  %dg" % sim.society.price_for_traveler(n) if sells else "Won't sell"
	deal_buttons.buy.disabled=not sells or gold<sim.society.price_for_traveler(n)
	deal_buttons.tool.text="Give tool  •  %d" % tools
	deal_buttons.tool.disabled=tools<=0
	deal_buttons.steal.text="Steal ration"
	deal_buttons.steal.disabled=n.food<=0 or n.role=="child"
	for key in deal_buttons: deal_buttons[key].show()
	deal_buttons.back.visible=not sim.society.owed_by_traveler(n).is_empty()
	deal_buttons.back.disabled=provisions<=0

func deal(kind: String) -> void:
	if modal!="dialogue" or selected_npc<0: return
	var n: Dictionary=sim.npcs[selected_npc]
	sim.place_traveler(player)
	var line:=""
	match kind:
		"buy":
			if not sim.society.traveler_buys(n): return
			line="A fair trade. Eat well."
			flash("Bought a ration from "+n.name+".")
		"tool":
			if not sim.society.traveler_gives_tool(n): return
			line="A good tool! Thank you, traveler."
			flash("Gave a tool to "+n.name+".")
		"steal":
			if steal_armed!=selected_npc:
				steal_armed=selected_npc
				deal_buttons.steal.text="Really steal?"
				return
			if not sim.society.traveler_steals(n): return
			var fact: Dictionary=sim.society.belief(n,sim.deeds)
			var seen: bool=not fact.is_empty() and fact.actor==Simulation.Society.TRAVELER and fact.certainty>=1.0
			var others: int=sim.npcs.filter(func(other): return other.id!=n.id and not sim.society.belief(other,sim.deeds).is_empty()).size()
			line="Thief! That was my food!" if seen else "Hm? Is someone there?"
			flash("You stole a ration. "+(n.name+" saw you" if seen else n.name+" did not see you")+(", and so did %d other%s." % [others,"" if others==1 else "s"] if others>0 and seen else (", but %d other%s did." % [others,"" if others==1 else "s"] if others>0 else ".")))
		"back":
			if not sim.society.traveler_returns(n): return
			line="You gave it back. I will not forget that either."
			flash("Returned a ration to "+n.name+".")
	info_text.text=npc_details(n,line)
	update_deals()

func show_journal() -> void:
	if modal=="journal":
		close_modal()
		return
	var brain: String="Embedded neural model" if sim.mind.ready else "Rule fallback"
	if llm.enabled and llm.native_supported:
		brain="%s | %d replies | %d actions | %.1fs last" % [LocalLLM.MODEL_LABEL,llm.generated,sim.llm_actions,llm.last_ms/1000.0]
		var t: Dictionary=llm.last_timing
		if not t.is_empty(): brain+=" (read %.1fs, write %.1fs)" % [t.get("prompt_ms",0)/1000.0,(t.get("decode_ms",0)+t.get("sample_ms",0))/1000.0]
	elif llm.enabled:
		brain="Loopback GGUF | %d replies" % llm.generated
	var living:=0
	for n in sim.npcs:
		if n.alive: living+=1
	brain+=" • %d local utterances" % sim.speech.transmissions
	var average:=float(sim.mind.elapsed_usec)/maxi(1,sim.mind.decisions)/1000.0
	open_panel("journal","Living world journal","%s • %d alive / %d • %d decisions • %.2f ms\n\n%s" % [brain,living,sim.npcs.size(),sim.total_actions,average,"\n".join(sim.journal.slice(0,9))])
	llm_button.show()
	update_llm_button()

func show_victory() -> void:
	open_panel("victory","The Lost Kingdom is restored","You broke the Crown Seal and defeated Lord Veyr.\n\nThe world remains alive. Return to the villages, meet old friends, and watch their stories unfold.\n\nYour journey is saved.")

func open_panel(kind: String,title_text: String,body: String) -> void:
	modal=kind
	touch_vector=Vector2.ZERO
	joystick_id=-1
	info_panel.show()
	info_title.text=title_text
	info_text.text=body
	map_view.hide()
	chat_input.hide()
	ask_button.hide()
	llm_button.hide()
	speech_volume_button.hide()
	give_button.hide()
	buy_food_button.hide()
	buy_draught_button.hide()
	for b in market_buttons.values()+deal_buttons.values()+demand_buttons.values(): b.hide()
	info_text.size.y=274

func close_modal() -> void:
	if not info_panel: return
	# Walking away from a demand is a refusal.
	if modal=="demand" and not sim.justice.demand.is_empty():
		answer_demand(false)
		return
	modal=""
	selected_npc=-1
	info_panel.hide()
	chat_input.release_focus()
	touch_vector=Vector2.ZERO

func save_game(show_message: bool=true) -> bool:
	if debug_no_save: return false
	var dead: Array=[]
	for e in enemies:
		if e.hp<=0: dead.append(e.id)
	var state={"version":1,"player":[player.x,player.y],"hp":hp,"gold":gold,"potions":potions,"provisions":provisions,"tools":tools,"wheat":wheat,"flour":flour,"relics":relics,"dead":dead,"victory":victory,"sim":sim.serialize()}
	if save_blocked:
		if show_message: flash("Not saved: an unreadable older save could not be moved aside.")
		return false
	var file:=FileAccess.open(save_path+".tmp",FileAccess.WRITE)
	if not file:
		if show_message: flash("Could not save.")
		return false
	file.store_string(JSON.stringify(state))
	file.flush()
	var write_error:=file.get_error()
	file.close()
	if write_error!=OK:
		DirAccess.remove_absolute(save_path+".tmp")
		if show_message: flash("Could not save; check free storage.")
		return false
	if not replace_save(save_path+".tmp",save_path):
		# Shown for autosaves too: progress is not being kept.
		flash("Could not save. Your previous save was kept.")
		return false
	if show_message: flash("Journey saved.")
	return true

# Swaps in a new save and keeps the old one as .bak. If either step fails, the old save stays in place.
# load_game() falls back to .bak, so stopping between the renames is safe too.
func replace_save(new_path: String,path: String) -> bool:
	var had_save:=FileAccess.file_exists(path)
	if had_save and DirAccess.rename_absolute(path,path+".bak")!=OK:
		DirAccess.remove_absolute(new_path)
		return false
	if DirAccess.rename_absolute(new_path,path)==OK: return true
	if had_save: DirAccess.rename_absolute(path+".bak",path)
	DirAccess.remove_absolute(new_path)
	return false

# Loads the save, or the backup if the save is damaged or missing.
# Damaged files are moved aside, never overwritten.
func load_game() -> bool:
	load_notice=""
	for path in [save_path,save_path+".bak"]:
		if not FileAccess.file_exists(path): continue
		if apply_save(read_save(path)):
			if path!=save_path: load_notice="Your last save was damaged or missing. Restored the backup."
			return true
		if not set_aside(path): save_blocked=true
		load_notice="Your save could not be read. A copy was kept; this is a new journey."
	return false

func read_save(path: String) -> Dictionary:
	var json:=JSON.new()
	if json.parse(FileAccess.get_file_as_string(path))!=OK or not json.data is Dictionary: return {}
	return json.data

func set_aside(path: String) -> bool:
	var index:=1
	while FileAccess.file_exists("%s.unreadable-%d" % [path,index]): index+=1
	return DirAccess.rename_absolute(path,"%s.unreadable-%d" % [path,index])==OK

# Validates everything before changing any state.
func apply_save(state: Dictionary) -> bool:
	for key in ["version","hp","gold","potions","provisions","tools","wheat","flour"]:
		if state.has(key) and not Simulation.is_number(state[key]): return false
	if int(state.get("version",0))!=1: return false
	if not state.get("player") is Array or state.player.size()!=2 or not state.get("sim") is Dictionary: return false
	if not state.get("relics",[]) is Array or not state.get("dead",[]) is Array or not state.get("victory",false) is bool: return false
	for value in state.player+state.get("relics",[])+state.get("dead",[]):
		if not Simulation.is_number(value): return false
	if not sim.restore(state.sim): return false
	var p:=Vector2(float(state.player[0]),float(state.player[1]))
	if terrain.passable(p): player=p
	hp=clampi(int(state.get("hp",100)),1,100)
	gold=maxi(0,int(state.get("gold",12)))
	potions=maxi(0,int(state.get("potions",2)))
	provisions=maxi(0,int(state.get("provisions",4)))
	tools=maxi(0,int(state.get("tools",0)))
	wheat=maxi(0,int(state.get("wheat",0)))
	flour=maxi(0,int(state.get("flour",0)))
	sim.place_traveler(player)
	relics=[]
	for r in state.get("relics",[]):
		if int(r) in [0,1,2] and not relics.has(int(r)): relics.append(int(r))
	for id in state.get("dead",[]):
		if int(id)>=0 and int(id)<enemies.size(): enemies[int(id)].hp=0
	victory=state.get("victory",false)
	return true

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_PAUSED or what==NOTIFICATION_WM_CLOSE_REQUEST:
		if is_node_ready() and not debug_no_save: save_game(false)

func box_style(bg: Color,border: Color,radius: int=9) -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=bg
	style.border_color=border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left=10
	style.content_margin_right=10
	style.content_margin_top=5
	style.content_margin_bottom=5
	return style

func panel(rect: Rect2,parent: Control,opaque: bool=false) -> Panel:
	var p:=Panel.new()
	p.position=rect.position
	p.size=rect.size
	p.mouse_filter=Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel",box_style(Color("#14282d") if opaque else Color(.06,.11,.14,.90),Color("#688078"),12))
	parent.add_child(p)
	return p

func label(rect: Rect2,parent: Control,txt: String,font_size: int=18,color: Color=Color("#e9dec3")) -> Label:
	var l:=Label.new()
	l.position=rect.position
	l.size=rect.size
	l.text=txt
	l.add_theme_font_size_override("font_size",font_size)
	l.add_theme_color_override("font_color",color)
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func button(rect: Rect2,parent: Control,txt: String,callback: Callable,accent: bool=false) -> Button:
	var b:=Button.new()
	b.position=rect.position
	b.size=rect.size
	b.text=txt
	b.focus_mode=Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size",17)
	b.add_theme_color_override("font_color",Color("#f6e9d2"))
	b.add_theme_stylebox_override("normal",box_style(Color("#42635e") if accent else Color("#223b40"),Color("#83958b") if accent else Color("#59706b"),10))
	b.add_theme_stylebox_override("hover",box_style(Color("#536b63"),Color("#e0c99b"),10))
	b.add_theme_stylebox_override("pressed",box_style(Color("#715c40"),Color("#ead1a1"),10))
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func build_hud() -> void:
	var layer:=CanvasLayer.new()
	add_child(layer)
	hud=Control.new()
	hud.size=Vector2(1152,648)
	hud.mouse_filter=Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)
	var top:=panel(Rect2(16,14,350,112),hud)
	label(Rect2(13,6,300,28),top,"LOST KINGDOM",22,Color("#f3d9a4"))
	location=label(Rect2(15,34,305,23),top,"Aurel Crown",17,Color("#a6c9bf"))
	health_bar=ProgressBar.new()
	health_bar.show_percentage=false
	health_bar.position=Vector2(15,62)
	health_bar.size=Vector2(320,11)
	health_bar.max_value=100
	health_bar.add_theme_stylebox_override("background",box_style(Color("#273e3e"),Color("#47635d"),4))
	health_bar.add_theme_stylebox_override("fill",box_style(Color("#c67167"),Color("#ce8c71"),4))
	top.add_child(health_bar)
	status=label(Rect2(15,79,320,26),top,"",14)
	var clock_panel:=panel(Rect2(802,14,334,112),hud)
	time_label=label(Rect2(12,6,308,23),clock_panel,"Day 1  08:00",18)
	button(Rect2(12,41,95,51),clock_panel,"Map",show_map)
	button(Rect2(118,41,104,51),clock_panel,"Journal",show_journal)
	button(Rect2(233,41,88,51),clock_panel,"Save",save_game)
	var objective:=panel(Rect2(384,15,385,79),hud)
	label(Rect2(15,5,350,24),objective,"THE CROWN SEAL",15,Color("#d4b986"))
	quest=label(Rect2(15,30,355,42),objective,"",17)
	quest.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	button(Rect2(384,98,124,39),hud,"Speak / T" if not OS.has_feature("mobile") else "Speak",open_speech)
	var toast:=panel(Rect2(235,495,628,52),hud)
	notice=label(Rect2(10,7,612,38),toast,"",16,Color("#f6deb4"))
	notice.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	notice.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	# Hide the whole toast together with its label.
	notice.visibility_changed.connect(func(): toast.visible=notice.visible)
	var action_pad:=panel(Rect2(887,473,249,160),hud)
	var attack_button:=button(Rect2(12,11,225,57),action_pad,"ATTACK  /  SPACE",attack,true)
	attack_button.add_theme_font_size_override("font_size",18)
	var talk_button:=button(Rect2(12,78,108,68),action_pad,"Talk  /  E",interact)
	var heal_button:=button(Rect2(128,78,109,68),action_pad,"Heal  /  R",heal)
	if OS.has_feature("mobile"):
		attack_button.text="ATTACK"
		talk_button.text="Talk"
		heal_button.text="Heal"
		for b in [attack_button,talk_button,heal_button]:
			b.mouse_filter=Control.MOUSE_FILTER_IGNORE
			b.focus_mode=Control.FOCUS_NONE
	var bottom:=panel(Rect2(235,553,628,79),hud)
	hint=label(Rect2(12,9,604,60),bottom,"",17)
	hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	hint.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	# Draw an actual touch joystick, independently of UI button input.
	joystick_visual=Control.new()
	joystick_visual.position=joystick_center-Vector2(90,90)
	joystick_visual.size=Vector2(180,180)
	joystick_visual.mouse_filter=Control.MOUSE_FILTER_IGNORE
	hud.add_child(joystick_visual)
	joystick_visual.draw.connect(draw_joystick)
	info_panel=panel(Rect2(210,115,732,410),hud,true)
	info_panel.mouse_filter=Control.MOUSE_FILTER_STOP
	info_title=label(Rect2(22,12,478,36),info_panel,"",26,Color("#f3d9a4"))
	speech_volume_button=button(Rect2(503,12,130,43),info_panel,"Talk",cycle_volume)
	button(Rect2(642,12,70,43),info_panel,"Close",close_modal)
	info_text=RichTextLabel.new()
	info_text.position=Vector2(23,64)
	info_text.size=Vector2(686,274)
	info_text.add_theme_font_size_override("normal_font_size",18)
	info_text.add_theme_color_override("default_color",Color("#e7ddc9"))
	info_text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	info_text.bbcode_enabled=false
	info_text.scroll_active=true
	info_panel.add_child(info_text)
	map_view=MapView.new()
	map_view.position=Vector2(20,60)
	map_view.size=Vector2(692,331)
	info_panel.add_child(map_view)
	chat_input=LineEdit.new()
	chat_input.position=Vector2(20,352)
	chat_input.size=Vector2(327,45)
	chat_input.placeholder_text="Say up to 12 words…"
	chat_input.max_length=120
	chat_input.add_theme_font_size_override("font_size",16)
	chat_input.text_submitted.connect(func(_msg): ask_npc())
	info_panel.add_child(chat_input)
	ask_button=button(Rect2(353,352,68,45),info_panel,"Say",ask_npc,true)
	give_button=button(Rect2(429,352,146,45),info_panel,"Give ration",give_food,true)
	llm_button=button(Rect2(583,352,129,45),info_panel,"GGUF: OFF",toggle_llm)
	llm_button.add_theme_font_size_override("font_size",14)
	buy_food_button=button(Rect2(20,352,210,45),info_panel,"Buy ration  •  2g",buy_food,true)
	buy_draught_button=button(Rect2(242,352,230,45),info_panel,"Buy draught  •  4g",buy_draught,true)
	market_buttons["buy tool"]=button(Rect2(484,352,228,45),info_panel,"Buy tool  •  %dg" % Simulation.TOOL_PRICE,market_deal.bind("buy tool"),true)
	market_buttons["sell food"]=button(Rect2(20,300,210,45),info_panel,"Sell ration  •  1g",market_deal.bind("sell food"))
	market_buttons["sell tool"]=button(Rect2(242,300,230,45),info_panel,"Sell tool  •  1g",market_deal.bind("sell tool"))
	for i in 4:
		var kind: String=["buy wheat","sell wheat","buy flour","sell flour"][i]
		market_buttons[kind]=button(Rect2(20+i*175,248,167,45),info_panel,"%s  •  %dg" % [Simulation.Society.capital(kind),Simulation.PRICE[kind.get_slice(" ",1)]],market_deal.bind(kind),kind.begins_with("buy"))
	market_buttons["mill"]=button(Rect2(484,300,110,45),info_panel,"Mill",work_here.bind("mill"),true)
	market_buttons["bake"]=button(Rect2(602,300,110,45),info_panel,"Bake",work_here.bind("bake"),true)
	deal_buttons["buy"]=button(Rect2(20,300,167,45),info_panel,"",deal.bind("buy"),true)
	deal_buttons["tool"]=button(Rect2(195,300,167,45),info_panel,"",deal.bind("tool"),true)
	deal_buttons["steal"]=button(Rect2(370,300,167,45),info_panel,"",deal.bind("steal"))
	deal_buttons["back"]=button(Rect2(545,300,167,45),info_panel,"Give back ration",deal.bind("back"),true)
	demand_buttons["yes"]=button(Rect2(20,352,340,45),info_panel,"",answer_demand.bind(true),true)
	demand_buttons["no"]=button(Rect2(372,352,340,45),info_panel,"Refuse",answer_demand.bind(false))
	for b in market_buttons.values()+deal_buttons.values()+demand_buttons.values():
		b.add_theme_font_size_override("font_size",15)
		b.hide()
	give_button.hide()
	buy_food_button.hide()
	buy_draught_button.hide()
	info_panel.hide()
	map_view.hide()
	chat_input.hide()
	ask_button.hide()
	llm_button.hide()
	speech_volume_button.hide()

func draw_joystick() -> void:
	var c:=Vector2(90,90)
	joystick_visual.draw_circle(c,79,Color(.06,.10,.13,.79))
	joystick_visual.draw_arc(c,79,0,TAU,48,Color("#78918b"),2,true)
	joystick_visual.draw_circle(c,49,Color("#293d40"))
	for i in 4:
		var d:=Vector2.from_angle(i*PI/2)
		var tip:=c+d*69
		joystick_visual.draw_colored_polygon(PackedVector2Array([tip,tip-d*12+d.orthogonal()*8,tip-d*12-d.orthogonal()*8]),Color("#c4cbb0"))
	var p:=c+touch_vector*45
	joystick_visual.draw_circle(p,26,Color("#75968c"))
	joystick_visual.draw_arc(p,26,0,TAU,32,Color("#d8d7af"),2,true)

func update_hud() -> void:
	if not status: return
	# An open panel covers the usual place for messages, so they take the place of the hint.
	notice.get_parent().position.y=553 if modal!="" else 495
	hint.get_parent().visible=modal=="" or not notice.visible
	location.text=Realm.location_name(player)
	status.text="HP %d  Gold %d  Draughts %d  Food %d  Tools %d" % [hp,gold,potions,provisions,tools]
	health_bar.value=hp
	time_label.text="DAY %d   %02d:%02d    %s" % [sim.day,int(sim.hour),int(fmod(sim.hour,1.0)*60),"Night" if sim.hour<6 or sim.hour>=21 else "Daylight"]
	quest.text="Kingdom restored. Explore freely." if victory else ("Defeat Lord Veyr at Blackspire." if relics.size()==3 else "Recover the Crown Shards  •  %d / 3" % relics.size())
	var v_idx:=Realm.nearest_village(player)
	var id:=nearest_npc()
	if player.distance_to(Realm.VILLAGES[v_idx].pos)<25:
		hint.text=Realm.VILLAGES[v_idx].name+" market  •  Talk to purchase provisions"
	elif id>=0:
		var n: Dictionary=sim.npcs[id]
		hint.text="Talk to "+n.name+"  •  "+n.action.capitalize()+"  •  "+n.role.capitalize()
	elif player.distance_to(Realm.SPAWN)<175:
		hint.text="Aurel Crown gate  •  Talk for your quest"
	else:
		var village:=Realm.nearest_village(player)
		if player.distance_to(Realm.VILLAGES[village].pos)<125:
			hint.text=Realm.VILLAGES[village].name+" market  •  Talk to buy provisions"
		else:
			hint.text="Explore the roads  •  Open Map for relic sites"
	joystick_visual.queue_redraw()

func _draw() -> void:
	var order: Array[Dictionary]=[]
	var closest:=nearest_npc()
	for n in sim.npcs:
		order.append({"pos":n.pos,"kind":"npc","data":n})
	for e in enemies:
		if e.hp>0: order.append({"pos":e.pos,"kind":"enemy","data":e})
	order.append({"pos":player,"kind":"player","data":{}})
	order.append({"pos":Simulation.Justice.CAMP,"kind":"camp","data":{}})
	order.sort_custom(func(a,b): return a.pos.y<b.pos.y)
	for item in order:
		var p: Vector2=item.pos
		match item.kind:
			"camp": camp(p)
			"player":
				character(p,Color("#83c8ca"),Color("#efddaf"),true,face)
				if hurt_timer>0: draw_arc(p+Vector2(0,-8),17,0,TAU,24,Color("#e17e70"),2,true)
			"npc":
				var n: Dictionary=item.data
				if not n.alive:
					if sim.day-n.died>MOURNING: continue
					draw_rect(Rect2(p-Vector2(8,11),Vector2(16,18)),Color("#92958a"))
					draw_line(p+Vector2(-6,-4),p+Vector2(6,-4),Color("#515850"),2)
					if player.distance_to(p)<95: nameplate(p+Vector2(0,-20),n.name+" · deceased",Color("#d5c7b1"),13)
					continue
				var years: int=sim.family.age(n)
				if n.role=="child":
					var size:=0.5+0.4*years/18.0
					draw_set_transform(p,0,Vector2(size,size))
					character(Vector2.ZERO,Color(n.color),Color("#d8ba93"),false,Vector2.DOWN)
					draw_set_transform(Vector2.ZERO)
				else:
					character(p,Color(n.color),Color("#d8ba93"),false,Vector2.DOWN,Color("#c9c5bb") if years>=sim.family.ELDER else Color("#4b3d35"))
					outfit(p,n)
				# Where villagers stand together, name only the one you would talk to.
				var important: bool=player.distance_to(p)<95 and (closest<0 or closest==int(n.id) or p.distance_to(sim.npcs[closest].pos)>70)
				if important:
					nameplate(p+Vector2(0,-40),n.name+" · "+("under arrest" if n.held>0 else n.action),Color("#edd9af"),13)
				else:
					draw_circle(p+Vector2(0,-33),3,Color("#dfc485"))
			"enemy":
				var e: Dictionary=item.data
				monster(p,e)
	if sword_timer>.23:
		var a:=face.angle()
		draw_arc(player,45,a-1.45,a+1.45,18,Color("#fff0ba"),8,true)
		draw_arc(player,56,a-1.2,a+1.2,16,Color(.98,.75,.38,.42),3,true)

	# Speech bubbles last three game seconds and fade; nameplates remain below them.
	for speaker in sim.speech.bubbles:
		var event: Dictionary=sim.speech.bubbles[speaker]
		var p: Vector2=player if speaker==-1 else sim.npcs[speaker].pos
		if speaker!=-1 and not sim.speech.hearable(event.origin,player,event.volume,terrain): continue
		draw_speech(p,event)

func draw_speech(p: Vector2,event: Dictionary) -> void:
	var lines: Array[String]=[]
	var current:=""
	for word in str(event.text).split(" ",false):
		var next: String=word if current.is_empty() else current+" "+word
		if font.get_string_size(next,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x>195 and not current.is_empty():
			lines.append(current)
			current=word
		else: current=next
	if not current.is_empty(): lines.append(current)
	var width:=60.0
	for line in lines: width=maxf(width,font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+18)
	var height:=float(lines.size()*17+14)
	var alpha:=clampf((float(event.expires)-sim.speech.time)/0.55,0,1)
	var rect:=Rect2(p+Vector2(-width/2,-55-height),Vector2(width,height))
	draw_rect(rect,Color(0.07,0.12,0.14,0.94*alpha))
	draw_rect(rect,Color(0.79,0.73,0.57,alpha),false,1.3)
	draw_colored_polygon(PackedVector2Array([p+Vector2(-6,-55),p+Vector2(6,-55),p+Vector2(0,-47)]),Color(0.79,0.73,0.57,alpha))
	for i in lines.size():
		draw_string(font,rect.position+Vector2(9,19+i*17),lines[i],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color(0.96,0.91,0.79,alpha))

func nameplate(p: Vector2,txt: String,color: Color,fs: int=14) -> void:
	var w:=font.get_string_size(txt,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x
	draw_rect(Rect2(p-Vector2(w/2+4,fs),Vector2(w+8,fs+4)),Color(.06,.1,.12,.88))
	draw_string(font,p-Vector2(w/2,0),txt,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,color)

func character(p: Vector2,c: Color,skin: Color,hero: bool,dir: Vector2,hair: Color=Color("#4b3d35")) -> void:
	var foot:=sin(anim*7.0+p.x*.05)*1.5
	draw_circle(p+Vector2(0,3),13,Color(.06,.09,.10,.42))
	draw_rect(Rect2(p+Vector2(-7,-6+foot),Vector2(5,12)),Color("#263331"))
	draw_rect(Rect2(p+Vector2(2,-6-foot),Vector2(5,12)),Color("#263331"))
	draw_rect(Rect2(p+Vector2(-10,-22),Vector2(20,18)),c.darkened(.28))
	draw_rect(Rect2(p+Vector2(-8,-22),Vector2(13,16)),c)
	draw_rect(Rect2(p+Vector2(-11,-20),Vector2(4,13)),skin)
	draw_rect(Rect2(p+Vector2(7,-20),Vector2(4,13)),skin)
	draw_rect(Rect2(p+Vector2(-8,-34),Vector2(16,14)),skin)
	draw_rect(Rect2(p+Vector2(-9,-35),Vector2(18,6)),hair)
	draw_rect(Rect2(p+Vector2(-4,-28),Vector2(2,3)),Color("#253236"))
	draw_rect(Rect2(p+Vector2(3,-28),Vector2(2,3)),Color("#253236"))
	draw_rect(Rect2(p+Vector2(-8,-9),Vector2(16,3)),Color("#524338"))
	if hero:
		draw_colored_polygon(PackedVector2Array([p+Vector2(-12,-24),p+Vector2(-17,0),p+Vector2(-7,-3),p+Vector2(-5,-22)]),Color("#b7c7b4"))
		draw_line(p+Vector2(10,-11),p+Vector2(10,-11)+dir*22,Color("#dde0d2"),5,true)
		draw_line(p+Vector2(10,-11)-dir.orthogonal()*5,p+Vector2(10,-11)+dir.orthogonal()*5,Color("#d6ae63"),3,true)
		draw_arc(p,19,0,TAU,24,Color(.65,.85,.78,.8),1.5,true)

# What tells guards, bandits and prisoners apart from other villagers.
func outfit(p: Vector2,n: Dictionary) -> void:
	if n.role=="guard":
		draw_rect(Rect2(p+Vector2(-10,-37),Vector2(20,8)),Color("#aab6c2"))
		draw_line(p+Vector2(15,4),p+Vector2(15,-42),Color("#6f5b45"),3)
		draw_colored_polygon(PackedVector2Array([p+Vector2(11,-41),p+Vector2(19,-41),p+Vector2(15,-52)]),Color("#d5dde4"))
	elif n.role=="bandit":
		draw_rect(Rect2(p+Vector2(-9,-36),Vector2(18,8)),Color("#3b2f33"))
		draw_rect(Rect2(p+Vector2(-8,-25),Vector2(16,5)),Color("#8e3f3f"))
	if n.held>0:
		draw_line(p+Vector2(-16,6),p+Vector2(-16,-34),Color("#6f5b45"),5)
		draw_line(p+Vector2(-16,-14),p+Vector2(10,-14),Color("#d8c39a"),3)
	if sim.justice.hostile.has(int(n.id)):
		draw_rect(Rect2(p+Vector2(-15,-48),Vector2(30,4)),Color("#25312e"))
		draw_rect(Rect2(p+Vector2(-15,-48),Vector2(30.0*n.vitality/100.0,4)),Color("#c56c62"))

func camp(p: Vector2) -> void:
	for x in [-46,46]:
		var t:=p+Vector2(x,-16)
		draw_colored_polygon(PackedVector2Array([t+Vector2(-28,14),t+Vector2(0,-30),t+Vector2(28,14)]),Color("#6d5b47"))
		draw_colored_polygon(PackedVector2Array([t+Vector2(-8,14),t+Vector2(0,-12),t+Vector2(8,14)]),Color("#2c2723"))
	draw_circle(p,9,Color("#3a322b"))
	draw_circle(p+Vector2(0,-3),5+sin(anim*9.0),Color("#e8944a"))

func monster(p: Vector2,e: Dictionary) -> void:
	var s:=1.45 if e.boss else 1.0
	var c:=Color("#b66267") if e.boss else Color("#809681")
	draw_circle(p+Vector2(0,3),15*s,Color(.08,.10,.10,.5))
	draw_colored_polygon(PackedVector2Array([p+Vector2(-13,2)*s,p+Vector2(-12,-23)*s,p+Vector2(0,-40)*s,p+Vector2(12,-23)*s,p+Vector2(13,2)*s,p+Vector2(0,-5)*s]),c.darkened(.32))
	draw_rect(Rect2(p+Vector2(-9,-27)*s,Vector2(18,20)*s),c)
	draw_rect(Rect2(p+Vector2(-6,-24)*s,Vector2(12,10)*s),Color("#27342f"))
	draw_rect(Rect2(p+Vector2(-5,-21)*s,Vector2(3,3)*s),Color("#f7a56b"))
	draw_rect(Rect2(p+Vector2(2,-21)*s,Vector2(3,3)*s),Color("#f7a56b"))
	draw_rect(Rect2(p+Vector2(-15,-4)*s,Vector2(30,4)*s),Color("#25312e"))
	draw_rect(Rect2(p+Vector2(-15,-4)*s,Vector2(30.0*float(e.hp)/float(e.max_hp),4)*s),Color("#c56c62"))
	if e.relic or e.boss:
		nameplate(p+Vector2(0,-45)*s,e.name,Color("#ffd7a8"),15)

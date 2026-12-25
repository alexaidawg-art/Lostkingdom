extends Node2D
const Realm = preload("res://scripts/realm.gd")
var grass: Array[Vector2] = []
var trees: Array[Vector2] = []
var rocks: Array[Vector2] = []
var houses: Array[Dictionary] = []
var obstacles: Array[Rect2] = []
var font: Font = ThemeDB.fallback_font

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 804155
	for i in 3600:
		grass.append(Vector2(rng.randf_range(10,3180),rng.randf_range(10,2180)))
	for i in 800:
		var p := Vector2(rng.randf_range(50,3150),rng.randf_range(50,2150))
		var blocked := Realm.near_road(p,57.0)
		for v in Realm.VILLAGES:
			if p.distance_to(v.pos) < 175: blocked = true
		for l in Realm.LANDMARKS:
			if p.distance_to(l.pos) < 155: blocked = true
		if not blocked: trees.append(p)
	for i in 120:
		rocks.append(Vector2(rng.randf_range(40,3160),rng.randf_range(40,2160)))
	for v in Realm.VILLAGES:
		for off in [Vector2(-105,-90),Vector2(98,-85),Vector2(-110,75),Vector2(110,75),Vector2(0,-125)]:
			var p: Vector2 = v.pos + off
			houses.append({"pos":p,"roof":Color(v.color)})
			obstacles.append(Rect2(p-Vector2(31,23),Vector2(62,47)))
	for p in [Realm.CAPITAL,Realm.ENEMY_CASTLE]:
		obstacles.append(Rect2(p-Vector2(75,65),Vector2(150,102)))
	queue_redraw()

func passable(p: Vector2) -> bool:
	if not Rect2(Vector2(24,24),Realm.SIZE-Vector2(48,48)).has_point(p): return false
	for rect in obstacles:
		if rect.grow(8).has_point(p): return false
	return true

# Sound is attenuated by walls and dense foliage, not magically transmitted.
func speech_factor(origin: Vector2, listener: Vector2) -> float:
	var factor:=1.0
	for rect in obstacles:
		if crosses(origin,listener,rect): factor*=0.55
	var d:=listener-origin
	if d.length_squared()>0:
		var foliage:=0
		for tree in trees:
			var t:=clampf((tree-origin).dot(d)/d.length_squared(),0.0,1.0)
			if tree.distance_squared_to(origin+d*t)<14.0*14.0:
				foliage+=1
				if foliage>=3: break
		factor*=pow(0.86,foliage)
	return maxf(0.12,factor)

# Nearest walkable point, for targets that land inside a building.
func nearest_open(p: Vector2) -> Vector2:
	var q:=p.clamp(Vector2(26,26),Realm.SIZE-Vector2(26,26))
	for rect in obstacles:
		if not rect.grow(8).has_point(q): continue
		var edge:=rect.grow(10)
		var exits:=[Vector2(edge.position.x,q.y),Vector2(edge.end.x,q.y),Vector2(q.x,edge.position.y),Vector2(q.x,edge.end.y)]
		exits.sort_custom(func(a,b): return q.distance_squared_to(a)<q.distance_squared_to(b))
		for candidate in exits:
			if passable(candidate): return candidate
	return q

# Next corner to walk to when a building blocks the straight line. Returns `from` if there is no way round.
func detour(from: Vector2, to: Vector2) -> Vector2:
	var blocker:=Rect2()
	var nearest:=INF
	for rect in obstacles:
		if not crosses(from,to,rect.grow(8)): continue
		var d:=from.distance_squared_to(from.clamp(rect.position,rect.end))
		if d<nearest:
			nearest=d
			blocker=rect
	if nearest==INF: return from
	var ring:=blocker.grow(12)
	var corners: Array[Vector2]=[]
	for c in [ring.position,Vector2(ring.end.x,ring.position.y),ring.end,Vector2(ring.position.x,ring.end.y)]:
		if passable(c): corners.append(c)
	var best:=INF
	var selected:=from
	for c in corners:
		if from.distance_to(c)<1 or crosses(from,c,blocker.grow(8)): continue
		var cost:=from.distance_to(c)+route_length(c,to,blocker.grow(8),corners,[c])
		if cost<best:
			best=cost
			selected=c
	return selected

func route_length(from: Vector2, to: Vector2, wall: Rect2, corners: Array[Vector2], used: Array) -> float:
	if not crosses(from,to,wall): return from.distance_to(to)
	var best:=INF
	for c in corners:
		if used.has(c) or crosses(from,c,wall): continue
		best=minf(best,from.distance_to(c)+route_length(c,to,wall,corners,used+[c]))
	return best

# Whether the segment a-b passes through the interior of a rectangle.
static func crosses(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var enter:=0.0
	var leave:=1.0
	var d:=b-a
	for axis in 2:
		if absf(d[axis])<0.0001:
			if a[axis]<=rect.position[axis] or a[axis]>=rect.end[axis]: return false
			continue
		var t1: float=(rect.position[axis]-a[axis])/d[axis]
		var t2: float=(rect.end[axis]-a[axis])/d[axis]
		enter=maxf(enter,minf(t1,t2))
		leave=minf(leave,maxf(t1,t2))
	return enter<leave

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,Realm.SIZE),Color("#354e3e"))
	draw_circle(Vector2(590,1130),410,Color("#293d37"))
	draw_circle(Vector2(1320,1860),350,Color("#3d4e43"))
	draw_circle(Vector2(2820,1820),420,Color("#4e3b39"))
	draw_circle(Vector2(2430,340),330,Color("#55594b"))
	# Decorative water and broken marsh pools. Travel corridors are passable.
	draw_polyline(PackedVector2Array([Vector2(30,300),Vector2(200,350),Vector2(370,280),Vector2(610,320),Vector2(830,160),Vector2(920,0)]),Color("#254d56"),68,true)
	draw_polyline(PackedVector2Array([Vector2(30,300),Vector2(200,350),Vector2(370,280),Vector2(610,320),Vector2(830,160),Vector2(920,0)]),Color("#3d7880"),48,true)
	draw_circle(Vector2(1020,1250),95,Color("#304b50"))
	draw_circle(Vector2(1020,1250),77,Color("#477078"))
	for i in grass.size():
		var p := grass[i]
		var c := Color("#48634a") if i % 3 == 0 else Color("#2c4537")
		draw_line(p,p+Vector2(-3,-6),c,2)
		draw_line(p,p+Vector2(4,-3),c,2)
		if i % 19 == 0: draw_rect(Rect2(p+Vector2(2,-6),Vector2(3,3)),Color("#d3ba76"))
	for road in Realm.ROADS:
		var points := PackedVector2Array(road)
		draw_polyline(points,Color("#283b32"),44,true)
		draw_polyline(points,Color("#8d8060"),35,true)
		draw_polyline(points,Color("#aa9670"),24,true)
		for i in range(points.size()-1):
			var a := points[i]
			var b := points[i+1]
			for j in range(1,maxi(1,int(a.distance_to(b)/38))):
				var q: Vector2 = a.move_toward(b,j*38.0)
				draw_rect(Rect2(q+Vector2(4,2),Vector2(4,2)),Color("#c4b083"))
	for v in Realm.VILLAGES:
		var p: Vector2 = v.pos
		draw_circle(p,150,Color("#786d53"))
		draw_circle(p,140,Color("#8b7b58"))
		draw_circle(p,32,Color("#564c41"))
		draw_circle(p,25,Color("#c4b38a"))
		draw_circle(p,19,Color("#526b67"))
		draw_circle(p,14,Color("#83a9a2"))
		var garden := Rect2(p+Vector2(32,36),Vector2(48,58))
		draw_rect(garden,Color("#4c4735"))
		for j in 5:
			draw_line(garden.position+Vector2(7,j*11+6),garden.position+Vector2(42,j*11+6),Color("#a4ac67"),4)
	for p in rocks:
		draw_colored_polygon(PackedVector2Array([p+Vector2(-7,6),p+Vector2(-9,-2),p+Vector2(-3,-9),p+Vector2(7,-6),p+Vector2(9,5)]),Color("#758076"))
		draw_line(p+Vector2(-6,-3),p+Vector2(0,-7),Color("#b2b8a0"),2)
	for i in trees.size():
		var p := trees[i]
		var dark := p.distance_to(Vector2(650,1120)) < 390 or p.distance_to(Realm.ENEMY_CASTLE) < 420
		tree_sprite(p,i,dark)
	for h in houses: house(h.pos,h.roof)
	castle(Realm.CAPITAL,false)
	castle(Realm.ENEMY_CASTLE,true)
	for l in Realm.LANDMARKS:
		if l.kind == "shard":
			var p: Vector2 = l.pos
			draw_circle(p,55,Color("#4b4944"))
			draw_arc(p,46,0,TAU,24,Color("#9b9b81"),4)
			for i in 6:
				var q := p+Vector2.from_angle(i*TAU/6)*44
				draw_rect(Rect2(q-Vector2(7,15),Vector2(14,24)),Color("#6d7772"))
				draw_rect(Rect2(q-Vector2(7,15),Vector2(14,4)),Color("#a9aca0"))
			draw_colored_polygon(PackedVector2Array([p+Vector2(0,-25),p+Vector2(12,0),p+Vector2(0,23),p+Vector2(-12,0)]),Color("#b3d6d1"))
	for v in Realm.VILLAGES: draw_sign(v.pos+Vector2(0,-163),v.name,Color("#efe2b8"))
	for l in Realm.LANDMARKS: draw_sign(l.pos+Vector2(0,-174 if l.kind != "shard" else -76),l.name,Color("#f0d7b4"))

func draw_sign(p: Vector2, word: String, c: Color) -> void:
	var w := font.get_string_size(word,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x
	draw_rect(Rect2(p-Vector2(w/2+9,20),Vector2(w+18,28)),Color("#1d302d"))
	draw_string(font,p-Vector2(w/2,0),word,HORIZONTAL_ALIGNMENT_LEFT,-1,20,c)

func tree_sprite(p: Vector2, i: int, dark: bool) -> void:
	var s := 0.75 + float(i%6)*0.10
	draw_circle(p+Vector2(6,7)*s,18*s,Color(0.10,0.16,0.13,0.45))
	draw_rect(Rect2(p-Vector2(4,14)*s,Vector2(8,19)*s),Color("#664d39"))
	var c := Color("#203c36") if dark else Color("#285443")
	var light := Color("#39534c") if dark else Color("#44765a")
	for j in 3:
		var h := float(j)*12*s
		draw_colored_polygon(PackedVector2Array([p+Vector2(0,-48)*s+Vector2(0,h),p+Vector2(-23,-15)*s+Vector2(0,h),p+Vector2(23,-15)*s+Vector2(0,h)]),c)
	draw_colored_polygon(PackedVector2Array([p+Vector2(0,-48)*s,p+Vector2(-17,-14)*s,p+Vector2(1,-20)*s]),light)

func house(p: Vector2, roof: Color) -> void:
	draw_rect(Rect2(p+Vector2(-28,-15),Vector2(65,46)),Color(0.1,0.12,0.1,0.45))
	draw_rect(Rect2(p-Vector2(31,23),Vector2(62,47)),Color("#d1b98c"))
	draw_rect(Rect2(p-Vector2(31,23),Vector2(62,6)),Color("#6d6354"))
	draw_rect(Rect2(p+Vector2(-29,19),Vector2(58,5)),Color("#66503c"))
	for x in [-17,17]:
		draw_rect(Rect2(p+Vector2(x-7,-5),Vector2(14,15)),Color("#533f32"))
		draw_rect(Rect2(p+Vector2(x-4,-2),Vector2(8,8)),Color("#f2d695"))
	draw_rect(Rect2(p+Vector2(-6,2),Vector2(12,22)),Color("#524235"))
	draw_colored_polygon(PackedVector2Array([p+Vector2(-41,-18),p+Vector2(-29,-49),p+Vector2(29,-49),p+Vector2(41,-18)]),roof.darkened(0.28))
	draw_colored_polygon(PackedVector2Array([p+Vector2(-41,-18),p+Vector2(-29,-49),p+Vector2(0,-49),p+Vector2(0,-18)]),roof)
	for j in 3: draw_line(p+Vector2(-34,-23-j*8),p+Vector2(34,-23-j*8),roof.darkened(.22),2)

func castle(p: Vector2, evil: bool) -> void:
	var c := Color("#55545d") if evil else Color("#b2b6a8")
	var accent := Color("#b2555b") if evil else Color("#72c3bd")
	draw_rect(Rect2(p-Vector2(82,75),Vector2(164,116)),Color("#26322f"))
	draw_rect(Rect2(p-Vector2(75,77),Vector2(150,113)),c)
	for y in range(-64,30,13):
		draw_line(p+Vector2(-70,y),p+Vector2(70,y),c.darkened(.25),2)
	for x in [-75,0,75]:
		draw_rect(Rect2(p+Vector2(x-21,-114),Vector2(42,151)),c.darkened(0.12))
		for k in 3:
			draw_rect(Rect2(p+Vector2(x-20+k*15,-124),Vector2(12,14)),c.lightened(0.12))
		draw_rect(Rect2(p+Vector2(x-5,-92),Vector2(10,24)),Color("#293231"))
		draw_line(p+Vector2(x,-124),p+Vector2(x,-154),Color("#d0c6a8"),3)
		draw_colored_polygon(PackedVector2Array([p+Vector2(x,-153),p+Vector2(x+28,-143),p+Vector2(x,-133)]),accent)
	draw_rect(Rect2(p+Vector2(-18,-12),Vector2(36,48)),Color("#362d2d"))
	draw_arc(p+Vector2(0,-11),18,PI,TAU,20,Color("#362d2d"),16)

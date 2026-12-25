extends RefCounted

const SIZE := Vector2(3200, 2200)
const CAPITAL := Vector2(1480, 370)
const ENEMY_CASTLE := Vector2(2830, 1800)
const SPAWN := Vector2(1480, 555)
const VILLAGES := [
	{"name":"Briarwick", "pos":Vector2(450,550), "trade":"grain", "color":"d5a76b"},
	{"name":"Moonford", "pos":Vector2(1050,1050), "trade":"fish", "color":"85b9c1"},
	{"name":"Ironhollow", "pos":Vector2(2420,440), "trade":"iron", "color":"b2a19a"},
	{"name":"Ashmere", "pos":Vector2(510,1650), "trade":"herbs", "color":"a1bd7d"},
	{"name":"Raven's Rest", "pos":Vector2(1900,1370), "trade":"timber", "color":"d3a47b"},
	{"name":"Duskvale", "pos":Vector2(2690,1080), "trade":"ore", "color":"bc9dbd"}
]
const LANDMARKS := [
	{"name":"Aurel Crown", "pos":CAPITAL,"kind":"castle"},
	{"name":"The Wraithwood", "pos":Vector2(650,1120),"kind":"shard"},
	{"name":"Hollowstone Ruins", "pos":Vector2(2280,760),"kind":"shard"},
	{"name":"Gravefen", "pos":Vector2(1300,1800),"kind":"shard"},
	{"name":"Blackspire", "pos":ENEMY_CASTLE,"kind":"boss"}
]
const ROADS := [
	[CAPITAL, Vector2(1480,610),Vector2(1000,610),Vector2(450,550)],
	[CAPITAL,Vector2(1780,450),Vector2(2420,440)],
	[Vector2(1480,610),Vector2(1350,890),Vector2(1050,1050)],
	[Vector2(450,550),Vector2(420,970),Vector2(510,1650)],
	[Vector2(1050,1050),Vector2(1500,1150),Vector2(1900,1370)],
	[Vector2(510,1650),Vector2(890,1560),Vector2(1300,1800),Vector2(1900,1370)],
	[Vector2(2420,440),Vector2(2510,680),Vector2(2690,1080)],
	[Vector2(1900,1370),Vector2(2320,1240),Vector2(2690,1080)],
	[Vector2(2690,1080),Vector2(2780,1450),ENEMY_CASTLE],
	[Vector2(1900,1370),Vector2(2360,1640),ENEMY_CASTLE]
]

static func near_road(p: Vector2, distance: float) -> bool:
	for road in ROADS:
		for i in range(road.size()-1):
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p,road[i],road[i+1])) < distance:
				return true
	return false

static func location_name(p: Vector2) -> String:
	for v in VILLAGES:
		if p.distance_to(v.pos) < 260:
			return v.name
	for l in LANDMARKS:
		if p.distance_to(l.pos) < 260:
			return l.name
	return "The wilds"

static func nearest_village(p: Vector2) -> int:
	var index := 0
	var best := INF
	for i in VILLAGES.size():
		var d: float = p.distance_squared_to(VILLAGES[i].pos)
		if d < best:
			best = d
			index = i
	return index

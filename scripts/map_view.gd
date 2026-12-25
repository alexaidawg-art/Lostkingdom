extends Control
const Realm=preload("res://scripts/realm.gd")
var player:=Realm.SPAWN
var relics: Array=[]
var village_npcs: Array=[]
var font: Font=ThemeDB.fallback_font

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var area:=Rect2(Vector2(8,8),size-Vector2(16,16))
	draw_rect(area,Color("#344b3e"))
	var scale_factor:=minf(area.size.x/Realm.SIZE.x,area.size.y/Realm.SIZE.y)
	var origin:=area.position+(area.size-Realm.SIZE*scale_factor)/2
	draw_rect(Rect2(origin,Realm.SIZE*scale_factor),Color("#485c48"))
	draw_circle(origin+Vector2(650,1120)*scale_factor,380*scale_factor,Color("#31463e"))
	draw_circle(origin+Realm.ENEMY_CASTLE*scale_factor,390*scale_factor,Color("#634846"))
	for road in Realm.ROADS:
		var line:=PackedVector2Array()
		for p in road: line.append(origin+p*scale_factor)
		draw_polyline(line,Color("#a38c65"),3,true)
	for v in Realm.VILLAGES:
		var p: Vector2=origin+v.pos*scale_factor
		draw_rect(Rect2(p-Vector2(4,4),Vector2(8,8)),Color("#e4bd78"))
		draw_string(font,p+Vector2(7,-7),v.name,HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("#f1e5c8"))
	var k:=0
	for l in Realm.LANDMARKS:
		var p: Vector2=origin+l.pos*scale_factor
		var c:=Color("#7fc2ca")
		if l.kind=="boss": c=Color("#e07f78")
		elif l.kind=="shard":
			c=Color("#edd08b") if not relics.has(k) else Color("#7fb392")
			k+=1
		draw_circle(p,5,c)
		var w:=font.get_string_size(l.name,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
		draw_string(font,p+Vector2(-w/2,17),l.name,HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("#f5dfc2"))
	var pos:=origin+player*scale_factor
	draw_circle(pos,8,Color("#182d32"))
	draw_circle(pos,5,Color("#fff7d5"))
	draw_arc(pos,12,0,TAU,24,Color("#f3e4bd"),1.5,true)

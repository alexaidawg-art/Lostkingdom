extends RefCounted
## Collects flat-coloured shapes into one mesh per map cell. Each mesh is a single draw call, and cells
## outside the screen are skipped. Method names match CanvasItem, so drawing code reads the same.
const CELL:=400.0
const CIRCLE_STEPS:=32
var cells: Dictionary={}
var cell:=Vector2i.ZERO

# Everything drawn until the next call belongs to the cell containing `p`.
func at(p: Vector2) -> void:
	cell=Vector2i((p/CELL).floor())
	if not cells.has(cell): cells[cell]=[PackedVector2Array(),PackedColorArray(),PackedInt32Array()]

func draw_colored_polygon(points: PackedVector2Array,color: Color) -> void:
	var data: Array=cells[cell]
	var base: int=data[0].size()
	for index in Geometry2D.triangulate_polygon(points): data[2].append(base+index)
	for p in points:
		data[0].append(p)
		data[1].append(color)

func draw_rect(rect: Rect2,color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]),color)

func draw_line(a: Vector2,b: Vector2,color: Color,width: float) -> void:
	var side:=(b-a).orthogonal().normalized()*width/2
	draw_colored_polygon(PackedVector2Array([a+side,b+side,b-side,a-side]),color)

func draw_circle(p: Vector2,radius: float,color: Color) -> void:
	var points:=PackedVector2Array()
	for i in CIRCLE_STEPS: points.append(p+Vector2.from_angle(i*TAU/CIRCLE_STEPS)*radius)
	draw_colored_polygon(points,color)

func draw_arc(p: Vector2,radius: float,from: float,to: float,count: int,color: Color,width: float) -> void:
	for i in count-1:
		var a:=Vector2.from_angle(lerpf(from,to,float(i)/(count-1)))
		var b:=Vector2.from_angle(lerpf(from,to,float(i+1)/(count-1)))
		draw_colored_polygon(PackedVector2Array([p+a*(radius+width/2),p+b*(radius+width/2),p+b*(radius-width/2),p+a*(radius-width/2)]),color)

func build(parent: Node2D) -> void:
	var order:=cells.keys()
	order.sort_custom(func(a,b): return a.y<b.y or (a.y==b.y and a.x<b.x))
	for key in order:
		if cells[key][0].is_empty(): continue
		var arrays: Array=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=cells[key][0]
		arrays[Mesh.ARRAY_COLOR]=cells[key][1]
		arrays[Mesh.ARRAY_INDEX]=cells[key][2]
		var mesh:=ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		var node:=MeshInstance2D.new()
		node.mesh=mesh
		parent.add_child(node)
	cells.clear()

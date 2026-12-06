extends "res://common/scene_kit.gd"
## The town gate on a bright summer day: a red sandstone gatehouse over the street, a wide arch
## for carts and a narrow one for people on foot, stepped buttresses, the guard's notice board.
## A pale blue shop on the right. The gate guard has set out a round table on the pavement in
## front of the gate and waits there over a board.
## Space: the street runs toward -Z; the gate's face is at z = GATE_FRONT, x across it.
##
## Built only as far as the camera ever sees (docs/PERFORMANCE.md, section 1): the shots are
## the seat, looking at the guard and the gate behind him, and the play view down over the
## board. The gatehouse's upper storey, its windows, parapet and banners, the brick house on the
## left and the roofs are never in frame, so they aren't built.
##
## Surfaces (docs/PERFORMANCE.md, section 2): the road, pavements and props come from the asset
## pipelines (the menu alley's Poly Haven cobbles and brick, the inn's Poly Haven GLBs). The red
## sandstone reuses the sewer's ashlar shader, the scene's one shader of its own, until the
## Poly Haven pipeline supplies a sandstone texture.
##
## Lights (one rig, section 3): the sun is the key and the only shadowed light; a soft lamp over
## the board is the one fill.

const ROUND_TABLE := preload("res://inn/props/round_table.glb")
const STOOL := preload("res://inn/props/stool.glb")
const BARREL := preload("res://inn/props/wine_barrel.glb")
const CRATE := preload("res://inn/props/crate.glb")
const ASHLAR := preload("res://sewer/ashlar.gdshader")
const COBBLES := preload("res://menu/props/cobbles.jpg")
const COBBLES_NORMAL := preload("res://menu/props/cobbles_normal.jpg")
const BRICK := preload("res://menu/props/brick.jpg")

const GATE_FRONT := -14.0
const GATE_BACK := -19.0
const GATE_LEFT := -2.0
const GATE_RIGHT := 6.4
## Built up to here: the string course is the highest thing the seat sees.
const GATE_BUILT_TO := 6.2
## The arches: centre x, half width, height their curve springs from.
const CART_ARCH := Vector3(1.4, 1.75, 3.1)
const FOOT_ARCH := Vector3(-3.9, 0.95, 2.2)
const COURSE := 0.12
const TABLE_AT := Vector2(4.6, -10.6)
const TABLE_HEIGHT := 0.74
const GROUND := 0.06
const SEAT_HEIGHT := 0.46
const SHOP_FACE := 7.0

var _sandstone := _ashlar({"stone_color": Color("9a4c36"), "stone_color_b": Color("7a3826"),
	"mortar_color": Color("6a4a3e"), "block_size": Vector2(0.62, 0.3), "streaks": 0.5})
var _sandstone_dressed := _ashlar({"stone_color": Color("a85a40"), "stone_color_b": Color("8a4430"),
	"mortar_color": Color("6a4a3e"), "block_size": Vector2(0.9, 0.3), "streaks": 0.3})
var _kerb := _ashlar({"stone_color": Color("8a8580"), "stone_color_b": Color("77726c"),
	"mortar_color": Color("4a4644"), "block_size": Vector2(0.9, 0.3), "streaks": 0.0})
var _setts := _textured(COBBLES, COBBLES_NORMAL, null, Color("b8b0a6"), 0.35, 0.85)
var _pavers := _textured(BRICK, null, null, Color("d8b8a4"), 0.9, 0.95)
var _plaster_blue := _paint(Color("9cb8c2"), 0.95)
var _plaster_cream := _paint(Color("cdbf9e"), 0.95)
var _plaster_ochre := _paint(Color("bc8c50"), 0.95)
var _white_wood := _paint(Color("e8e4da"), 0.6)
var _dark_wood := _paint(Color("3a2a1e"), 0.8)
var _black := _paint(Color("1a1816"), 0.7)
var _shadow := _paint(Color("0c0a09"), 1.0)
var _iron := _paint(Color("2a2826"), 0.5, 0.6)


## Where the board sits: on the round table.
static func board_at() -> Vector3:
	return Vector3(TABLE_AT.x, GROUND + TABLE_HEIGHT, TABLE_AT.y)


## The ground under the guard's stool.
static func guard_seat() -> Vector3:
	return Vector3(TABLE_AT.x, GROUND, TABLE_AT.y - 0.68)


## Your eyes, on the stool across the board from him.
static func seat_eye() -> Vector3:
	return Vector3(TABLE_AT.x, GROUND + 1.18, TABLE_AT.y + 0.7)


func build() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, 28.0, 0)
	sun.light_color = Color("fff2dc")
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	# One split: everything that throws a shadow onto the board is within a few metres of it.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 12.0
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.0
	add_child(sun)
	var lamp := _omni(board_at() + Vector3(0, 0.9, 0.1), Color("fff0d8"), 0.25, 1.1)
	lamp.omni_attenuation = 1.4
	_build_street()
	_build_gatehouse()
	_build_beyond()
	_build_shop()
	_build_table()
	_flush_boxes()
	_shade_only_the_play_set()
	_animate()


## A prop whose shadow falls on the pavement, never on the board or the table.
static func _no_shadow(prop: Node3D) -> void:
	for mesh: GeometryInstance3D in prop.find_children("*", "GeometryInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Only what can throw a shadow onto the board or the table casts one (docs/PERFORMANCE.md,
## section 3): the ground, the street beyond the arch and the shop front don't.
func _shade_only_the_play_set() -> void:
	var quiet: Array[Material] = [_setts, _pavers, _kerb, _plaster_blue, _plaster_cream, _plaster_ochre, _shadow, _black]
	for batch in get_children():
		if batch is MultiMeshInstance3D and batch.multimesh.mesh.material in quiet:
			batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ashlar(params: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = ASHLAR
	for key: String in params:
		material.set_shader_parameter(key, params[key])
	return material


## A pipeline texture laid in world space (triplanar), `scale` tiles per metre.
static func _textured(albedo: Texture2D, normal: Texture2D, rough: Texture2D, tint: Color, scale: float,
		roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = albedo
	material.albedo_color = tint
	if normal:
		material.normal_enabled = true
		material.normal_texture = normal
	if rough:
		material.roughness_texture = rough
	material.roughness = roughness
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * scale
	return material


func _build_street() -> void:
	# The road through the cart arch, kerbs, and pavements either side, from the arch to just
	# behind your stool.
	var road_left := CART_ARCH.x - CART_ARCH.y - 0.1
	var road_right := CART_ARCH.x + CART_ARCH.y + 0.1
	var near := -6.0
	var length := near - GATE_FRONT
	var mid := (near + GATE_FRONT) * 0.5
	_box(_setts, Vector3((road_left + road_right) * 0.5, -0.06, mid), Vector3(road_right - road_left, 0.12, length))
	for edge: float in [road_left, road_right]:
		_box(_kerb, Vector3(edge, 0.0, mid), Vector3(0.16, 0.14, length))
	_box(_pavers, Vector3((GATE_LEFT - 1.0 + road_left) * 0.5, 0.0, mid), Vector3(road_left - GATE_LEFT + 1.0, 0.12, length))
	_box(_pavers, Vector3((road_right + SHOP_FACE) * 0.5, 0.0, mid), Vector3(SHOP_FACE - road_right, 0.12, length))
	_box(_iron, Vector3(road_right - 0.35, 0.002, -8.0), Vector3(0.3, 0.01, 0.5))


## The gatehouse front, laid up in courses so the arches step round in stone.
func _build_gatehouse() -> void:
	var depth := GATE_FRONT - GATE_BACK
	var mid_z := (GATE_FRONT + GATE_BACK) * 0.5
	var rows := int(ceil(5.2 / COURSE))
	for row in rows:
		var y := row * COURSE + COURSE * 0.5
		var from := GATE_LEFT
		var half := _arch_half_width(CART_ARCH, y)
		if half > 0.0:
			_box(_sandstone, Vector3((from + CART_ARCH.x - half) * 0.5, y, mid_z), Vector3(CART_ARCH.x - half - from, COURSE, depth))
			from = CART_ARCH.x + half
		_box(_sandstone, Vector3((from + GATE_RIGHT) * 0.5, y, mid_z), Vector3(GATE_RIGHT - from, COURSE, depth))
	var solid_from := rows * COURSE
	_box(_sandstone, Vector3((GATE_LEFT + GATE_RIGHT) * 0.5, (solid_from + GATE_BUILT_TO) * 0.5, mid_z),
		Vector3(GATE_RIGHT - GATE_LEFT, GATE_BUILT_TO - solid_from, depth))
	# Voussoirs round the cart arch: wedges mirrored about the keystone, in one mesh.
	var stones := 13
	var share := PI / stones
	var inner := CART_ARCH.y + 0.02
	var ring := SurfaceTool.new()
	ring.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in stones:
		var keystone := k == stones / 2
		var gap := 0.012 / inner
		_wedge(ring, inner, inner + (0.42 if keystone else 0.34), share * k + gap, share * (k + 1) - gap,
			0.12 if keystone else 0.1, 0.02 if keystone else 0.0)
	var arch := MeshInstance3D.new()
	arch.mesh = ring.commit()
	arch.material_override = _sandstone_dressed
	arch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arch.position = Vector3(CART_ARCH.x, CART_ARCH.z, GATE_FRONT + 0.05)
	add_child(arch)
	# Shadow deep inside the passage.
	_box(_shadow, Vector3(CART_ARCH.x, 0.02, mid_z), Vector3(CART_ARCH.y * 2.0, 0.02, depth - 0.6))
	# Stepped buttresses beside the arch, with sloping weatherings.
	for x: float in [3.75, 5.75]:
		_buttress(x)
	# A string course over the arch, and a carved panel over its crown.
	_box(_sandstone_dressed, Vector3((GATE_LEFT + GATE_RIGHT) * 0.5, 5.05, GATE_FRONT + 0.08), Vector3(GATE_RIGHT - GATE_LEFT, 0.18, 0.2))
	_box(_sandstone_dressed, Vector3(CART_ARCH.x + 0.6, 5.42, GATE_FRONT + 0.06), Vector3(1.2, 0.5, 0.06))
	# A sign beside the passage and the guard's notice board.
	_box(_white_wood, Vector3(CART_ARCH.x, 3.9, GATE_FRONT + 0.12), Vector3(0.5, 0.42, 0.04))
	_box(_paint(Color("b0201a"), 0.6), Vector3(CART_ARCH.x, 3.9, GATE_FRONT + 0.145), Vector3(0.36, 0.3, 0.01))
	_box(_dark_wood, Vector3(5.2, 1.5, GATE_FRONT + 0.06), Vector3(0.7, 0.9, 0.06))
	var paper := _paint(Color("e0d6bc"), 0.9)
	for note in 4:
		_box(paper, Vector3(4.98 + (note % 2) * 0.3, 1.32 + (note / 2) * 0.38, GATE_FRONT + 0.095),
			Vector3(0.2, 0.26, 0.01), Vector3(0, 0, (note - 1.5) * 0.06))


## Half the width of `arch` (x, half width, spring height) at height `y`, or 0 above it.
static func _arch_half_width(arch: Vector3, y: float) -> float:
	if y < arch.z:
		return arch.y
	var rise := y - arch.z
	if rise >= arch.y:
		return 0.0
	return sqrt(arch.y * arch.y - rise * rise)


func _buttress(x: float) -> void:
	_box(_sandstone, Vector3(x, 1.8, GATE_FRONT + 0.4), Vector3(0.75, 3.6, 0.8))
	_box(_sandstone_dressed, Vector3(x, 3.75, GATE_FRONT + 0.3), Vector3(0.8, 0.22, 0.72), Vector3(0.55, 0, 0))
	_box(_sandstone, Vector3(x, 4.3, GATE_FRONT + 0.15), Vector3(0.6, 1.2, 0.3))
	_box(_sandstone_dressed, Vector3(x, 4.85, GATE_FRONT + 0.15), Vector3(0.66, 0.16, 0.42), Vector3(0.6, 0, 0))


## Adds a flat-faced arch stone to `tool` (as in sewer_world.gd): the ring between radii `inner`
## and `outer` from angle `from` to `to` (0 on the left, PI on the right), `depth` thick, its face
## `proud` in front of the others.
static func _wedge(tool: SurfaceTool, inner: float, outer: float, from: float, to: float, depth: float, proud: float) -> void:
	var at := func(radius: float, angle: float, z: float) -> Vector3:
		return Vector3(-cos(angle) * radius, sin(angle) * radius, z + proud)
	var f := depth * 0.5
	var corners := [at.call(inner, from, f), at.call(inner, to, f), at.call(outer, to, f), at.call(outer, from, f),
		at.call(inner, from, -f), at.call(inner, to, -f), at.call(outer, to, -f), at.call(outer, from, -f)]
	var centre: Vector3 = at.call((inner + outer) * 0.5, (from + to) * 0.5, 0.0)
	for quad: Array in [[0, 1, 2, 3], [4, 7, 6, 5], [0, 4, 5, 1], [3, 2, 6, 7], [0, 3, 7, 4], [1, 5, 6, 2]]:
		var q: Array[Vector3] = [corners[quad[0]], corners[quad[1]], corners[quad[2]], corners[quad[3]]]
		var middle := (q[0] + q[1] + q[2] + q[3]) * 0.25
		var normal := (q[1] - q[0]).cross(q[2] - q[0]).normalized()
		if normal.dot(middle - centre) < 0.0:
			normal = -normal
			q.reverse()
		# Godot's front faces wind clockwise seen from outside.
		for i: int in [0, 2, 1, 0, 3, 2]:
			tool.set_normal(normal)
			tool.add_vertex(q[i])


## Through the cart arch: the street going on beyond the gate, sunlit. Only what the arch frames.
func _build_beyond() -> void:
	_box(_setts, Vector3(CART_ARCH.x, -0.06, -24.0), Vector3(3.8, 0.12, 10.0))
	var fronts: Array[Material] = [_plaster_cream, _plaster_ochre, _plaster_blue]
	var z := -21.0
	var k := 0
	while z > -29.0:
		var width := 4.0 + (k % 3) * 1.1
		for side: int in [-1, 1]:
			var x := CART_ARCH.x + side * 4.0
			var height := 6.0 + ((k + side) % 3) * 1.3
			_box(fronts[(k + side + 3) % 3], Vector3(x + side * 2.0, height * 0.5, z - width * 0.5), Vector3(4.0, height, width - 0.1))
			for row in 2:
				_box(_shadow, Vector3(x - side * 0.02, 1.6 + row * 2.4, z - width * 0.5), Vector3(0.04, 1.1, 0.8))
		z -= width
		k += 1
	# The far end of the street closing the view.
	_box(_plaster_cream, Vector3(CART_ARCH.x, 4.0, -30.0), Vector3(8.0, 8.0, 0.4))


## The pale blue shop on the right: its ground floor and the first-floor windows.
func _build_shop() -> void:
	var face := SHOP_FACE
	_box(_plaster_blue, Vector3(face + 1.0, 2.8, -9.0), Vector3(2.0, 5.6, 12.0))
	# Shop front: a black fascia with a gilt line, a big window and a door.
	_box(_black, Vector3(face - 0.08, 2.75, -9.0), Vector3(0.16, 0.45, 7.0))
	_box(_paint(Color("e8c060"), 0.4, 0.4), Vector3(face - 0.17, 2.75, -9.0), Vector3(0.01, 0.12, 3.0))
	var pane := _paint(Color("2a3438"), 0.15, 0.2)
	for z: float in [-11.0, -7.0]:
		_box(_white_wood, Vector3(face - 0.05, 1.35, z), Vector3(0.12, 2.3, 2.6))
		_box(pane, Vector3(face - 0.12, 1.45, z), Vector3(0.02, 1.9, 2.3))
		_box(_white_wood, Vector3(face - 0.13, 1.45, z), Vector3(0.03, 1.9, 0.05))
	_box(_paint(Color("2a4058"), 0.6), Vector3(face - 0.05, 1.1, -9.0), Vector3(0.1, 2.2, 1.0))
	for z: float in [-12.0, -9.0, -6.0]:
		_box(_white_wood, Vector3(face - 0.03, 4.2, z), Vector3(0.08, 1.1, 0.9))
		_box(_shadow, Vector3(face - 0.08, 4.2, z), Vector3(0.02, 0.95, 0.75))
		_box(_white_wood, Vector3(face - 0.1, 4.2, z), Vector3(0.02, 0.95, 0.04))
		_box(_white_wood, Vector3(face - 0.1, 4.2, z), Vector3(0.02, 0.04, 0.75))
	_no_shadow(_place_prop(BARREL, Vector3(face - 0.5, GROUND, -12.6), 0.8, 0.4))


## The guard's table: the round table on the pavement before the gate, two stools, his halberd
## leaning on the buttress, a pitcher and cups, and a crate.
func _build_table() -> void:
	_place_prop(ROUND_TABLE, Vector3(TABLE_AT.x, GROUND, TABLE_AT.y), TABLE_HEIGHT, 0.3)
	_no_shadow(_place_prop(STOOL, guard_seat(), SEAT_HEIGHT, 0.2))
	_no_shadow(_place_prop(STOOL, Vector3(TABLE_AT.x, GROUND, TABLE_AT.y + 0.68), SEAT_HEIGHT, 1.1))
	var pole_at := Vector3(5.6, GROUND, GATE_FRONT + 0.85)
	var lean := Vector3(0, 0, 0.12)
	_box(_dark_wood, pole_at + Vector3(0, 1.2, 0), Vector3(0.05, 2.4, 0.05), lean)
	var head := pole_at + Vector3(0, 2.4, 0.29)
	_box(_iron, head + Vector3(0, 0.15, 0), Vector3(0.03, 0.4, 0.04), lean)
	_box(_iron, head + Vector3(0.14, 0.0, 0), Vector3(0.24, 0.22, 0.02), lean)
	_box(_iron, head + Vector3(-0.1, 0.02, 0), Vector3(0.14, 0.05, 0.02), lean)
	var pewter := _paint(Color("7a7874"), 0.35, 0.7)
	var surface := board_at()
	_cylinder(self, surface + Vector3(-0.3, 0.06, -0.3), 0.035, 0.028, 0.12, pewter)
	_cylinder(self, surface + Vector3(0.31, 0.03, -0.3), 0.022, 0.022, 0.06, pewter)
	_no_shadow(_place_prop(CRATE, Vector3(TABLE_AT.x + 1.1, GROUND, TABLE_AT.y + 0.1), 0.45, 0.4))

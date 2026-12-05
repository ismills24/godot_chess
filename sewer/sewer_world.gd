extends "res://common/scene_kit.gd"
## An old sewer outfall in a wooded park, high summer: a sunken cobbled lane runs down between
## mossy retaining walls to a stone portal set into the hillside, its round-arched doorway barred
## by an iron lattice gate. The banks either side are smothered in nettles and ivy, trees close
## overhead and the sun comes through the leaves. A shady guard sits on a crate before the gate,
## his sword beside him, a lantern hung up by the door and a board on another crate.
## Space: you face -Z, downhill, toward the portal's face at z = PORTAL.
##
## Built only as far as the camera ever sees (docs/PERFORMANCE.md, section 1): the shots are
## the seat, looking at the guard and the gate behind him, and the play view down over the board.
## Nothing behind you or past the banks' first rise is built.
##
## Lights (one rig, section 3): the sun is the key and the only shadowed light; the lantern by
## the door and a warm lamp over the board are unshadowed fills.

const CRATE := preload("res://inn/props/crate.glb")
const ASHLAR := preload("res://sewer/ashlar.gdshader")
const PLANK := preload("res://sewer/weathered_plank.gdshader")

const PORTAL := -13.2
const LANE_HALF := 1.45
const WALLS_FROM := -7.6
const TABLE_AT := Vector2(0.25, -10.95)
## Where the near edge of the built set is: you sit at z -10.32 facing -Z.
const NEAR_Z := -9.6
const SEAT_HEIGHT := 0.46
const ARCH_HALF := 0.62
## The lane's surface as y = x + y * z (ground_at below the brow at z 6), for the stone's shade.
const GROUND_PLANE := Vector2(-0.27, 0.045)
const SPRING := 1.55

var _stone := _ashlar({"stone_color": Color("8a8676"), "stone_color_b": Color("6e6c60"),
	"mortar_color": Color("4a4a40"), "moss_color": Color("4a5a24"), "moss": 0.66, "damp_line": 0.0,
	"block_size": Vector2(0.7, 0.36), "streaks": 1.0, "grime": 0.9, "cracks": 0.6, "lichen": 0.5, "floor_shade": 0.72, "shade_height": 2.6, "ground_plane": GROUND_PLANE})
var _dressed := _ashlar({"stone_color": Color("9a9686"), "stone_color_b": Color("807e70"),
	"mortar_color": Color("55554a"), "moss_color": Color("566a2a"), "moss": 0.55, "damp_line": -0.2,
	"block_size": Vector2(1.0, 0.5), "streaks": 0.9, "grime": 0.9, "cracks": 0.6, "lichen": 0.5, "floor_shade": 0.72, "shade_height": 2.6, "ground_plane": GROUND_PLANE})
## The arch's stones: the dressed stone's look, but too big a block for joints to cross them.
var _voussoir := _ashlar({"stone_color": Color("9a9686"), "stone_color_b": Color("8a8676"),
	"mortar_color": Color("55554a"), "moss_color": Color("566a2a"), "moss": 0.45, "damp_line": -1.0,
	"block_size": Vector2(9.0, 9.0), "streaks": 0.9, "grime": 0.9, "lichen": 0.5, "floor_shade": 0.72, "shade_height": 2.6, "ground_plane": GROUND_PLANE})
var _cobbles := _ashlar({"stone_color": Color("7a7468"), "stone_color_b": Color("5a564c"),
	"mortar_color": Color("3a382e"), "moss_color": Color("4a5a24"), "moss": 0.35,
	"block_size": Vector2(0.22, 0.17), "joint": 0.025, "streaks": 0.0, "floor_shade": 0.72, "shade_height": 2.6, "ground_plane": GROUND_PLANE})
var _leafy := _leaf_texture()
var _bank := _greenery(Color("3a4a22"), 0.45)
var _leaves := _greenery(Color("4a7a26"), 1.0)
var _nettles := _greenery(Color("3e6a22"), 1.0)
var _canopy := _greenery(Color("4a7e2a"), 1.0)
var _bark := _paint(Color("4a3e32"), 0.95)
var _iron := _paint(Color("1e1c1a"), 0.55, 0.6)
var _rust := _paint(Color("5a3420"), 0.8, 0.3)
var _dark := _paint(Color("060706"), 1.0)
var _lantern_light: OmniLight3D


## Where the board sits: on the table crate.
static func board_at() -> Vector3:
	return Vector3(TABLE_AT.x, ground_at(0, TABLE_AT.y) + 0.54, TABLE_AT.y)


## The ground under the guard's seat.
static func guard_seat() -> Vector3:
	return Vector3(TABLE_AT.x, ground_at(0, TABLE_AT.y - 0.66), TABLE_AT.y - 0.66)


## Your eyes, sitting across the board from him.
static func seat_eye() -> Vector3:
	return Vector3(TABLE_AT.x, ground_at(TABLE_AT.x, -10.32) + 1.0, -10.32)


static func ground_at(_x: float, z: float) -> float:
	return -0.045 * maxf(0.0, 6.0 - z) if z < 6.0 else 0.0


func build() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, -20.0, 0)
	sun.light_color = Color("fff2d0")
	sun.light_energy = 0.6
	sun.shadow_enabled = true
	# One split: everything that throws a shadow is within a few metres of the board.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 12.0
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.2
	add_child(sun)
	var lamp := _omni(board_at() + Vector3(0, 0.9, 0.1), Color("ffd8a0"), 0.3, 1.1)
	lamp.omni_attenuation = 1.4
	_build_lane()
	_build_walls()
	_build_portal()
	_build_banks()
	_build_trees()
	_build_camp()
	_flush_boxes()
	_animate()


func _animate() -> void:
	super()
	if _lantern_light:
		_lantern_light.light_energy = 0.7 + 0.06 * sin(_elapsed * 9.0) + 0.04 * sin(_elapsed * 21.0)


func _ashlar(params: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = ASHLAR
	for key: String in params:
		material.set_shader_parameter(key, params[key])
	return material


## Light and dark leaf clusters, one small tiling texture shared by every green surface.
static func _leaf_texture() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.frequency = 0.06
	noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 2
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.22, 0.32, 0.16))
	ramp.set_color(1, Color(1.0, 1.0, 0.86))
	var texture := NoiseTexture2D.new()
	texture.width = 256
	texture.height = 256
	texture.seamless = true
	texture.noise = noise
	texture.color_ramp = ramp
	return texture


## A green surface tinted `tint`: the shared leaf texture, projected in world space.
func _greenery(tint: Color, leafiness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.albedo_texture = _leafy
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * lerpf(0.4, 2.6, leafiness)
	material.roughness = 0.85
	return material


## How high the retaining walls stand over the lane at `z`: rising toward the portal.
static func _wall_height(z: float) -> float:
	return lerpf(0.95, 1.45, smoothstep(WALLS_FROM, PORTAL, z))


func _build_lane() -> void:
	var z := NEAR_Z + 0.5
	while z > PORTAL - 0.2:
		var y := ground_at(0, z - 0.5)
		_box(_cobbles, Vector3(0, y - 0.06, z - 0.5), Vector3(LANE_HALF * 2.0 + 0.4, 0.12, 1.02), Vector3(-0.045, 0, 0))
		z -= 1.0
	# A shallow wet gutter down the middle.
	var wet := _paint(Color("2a2c22"), 0.15)
	z = NEAR_Z + 0.5
	while z > PORTAL:
		var y := ground_at(0, z - 0.5)
		_box(wet, Vector3(0.05, y + 0.002, z - 0.5), Vector3(0.18, 0.01, 1.0), Vector3(-0.045, 0, 0))
		z -= 1.0


func _build_walls() -> void:
	for side: int in [-1, 1]:
		var x := side * (LANE_HALF + 0.22)
		var z := NEAR_Z
		while z > PORTAL:
			var foot := ground_at(0, z - 0.25)
			var height := _wall_height(z - 0.25)
			_box(_stone, Vector3(x, foot + height * 0.5 - 0.1, z - 0.25), Vector3(0.44, height + 0.2, 0.52))
			_box(_dressed, Vector3(x, foot + height + 0.06, z - 0.25), Vector3(0.56, 0.12, 0.52))
			z -= 0.5


## The portal: a stone face set into the hill with a round-arched doorway and an iron gate.
func _build_portal() -> void:
	var foot := ground_at(0, PORTAL)
	var width := 4.6
	var height := 3.2
	var rows := int(ceil((SPRING + ARCH_HALF) / 0.1))
	for row in rows:
		var y := row * 0.1 + 0.05
		var half := ARCH_HALF
		if y > SPRING:
			var rise := y - SPRING
			half = sqrt(maxf(ARCH_HALF * ARCH_HALF - rise * rise, 0.0))
		for side: int in [-1, 1]:
			_box(_stone, Vector3(side * (half + width * 0.5) * 0.5, foot + y, PORTAL - 0.4), Vector3(width * 0.5 - half, 0.1, 0.8))
	var solid := rows * 0.1
	_box(_stone, Vector3(0, foot + (solid + height) * 0.5, PORTAL - 0.4), Vector3(width, height - solid, 0.8))
	# A heavy lintel course and a coping on top, stepping back into the bank.
	_box(_dressed, Vector3(0, foot + height + 0.12, PORTAL - 0.35), Vector3(width + 0.3, 0.24, 0.95))
	_box(_dressed, Vector3(0, foot + height + 0.34, PORTAL - 0.6), Vector3(width + 0.2, 0.2, 0.9))
	# Voussoirs round the arch: wedges mirrored about the keystone, a thin gap between each, all
	# in one mesh.
	var stones := 11
	var share := PI / stones
	var inner := ARCH_HALF + 0.02
	var ring := SurfaceTool.new()
	ring.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in stones:
		var keystone := k == stones / 2
		var gap := 0.012 / inner
		var outer := inner + (0.38 if keystone else 0.3)
		_wedge(ring, inner, outer, share * k + gap, share * (k + 1) - gap, 0.1 if keystone else 0.07,
			0.015 if keystone else 0.0)
	var arch := MeshInstance3D.new()
	arch.mesh = ring.commit()
	arch.material_override = _voussoir
	arch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arch.position = Vector3(0, foot + SPRING, PORTAL + 0.035)
	add_child(arch)
	# Pilasters either side of the doorway.
	for side: int in [-1, 1]:
		_box(_dressed, Vector3(side * 1.25, foot + 1.3, PORTAL + 0.05), Vector3(0.36, 2.6, 0.14))
	# Darkness behind the gate.
	_box(_dark, Vector3(0, foot + 1.0, PORTAL - 1.0), Vector3(ARCH_HALF * 2.0, 2.4, 0.4))
	# The lattice gate: diagonal iron bars in a square frame under the arch, batched with the rest;
	# the stone either side of the opening covers the bars' overhang.
	var gate_at := Vector3(0, foot, PORTAL - 0.12)
	var bar_h := SPRING + ARCH_HALF - 0.05
	for side: int in [-1, 1]:
		_box(_iron, gate_at + Vector3(side * (ARCH_HALF - 0.03), bar_h * 0.5, 0), Vector3(0.05, bar_h, 0.05))
	for y: float in [0.05, SPRING, bar_h * 0.5]:
		_box(_iron, gate_at + Vector3(0, y, 0), Vector3(ARCH_HALF * 2.0, 0.04, 0.04))
	for k in range(-6, 7):
		for slope: int in [-1, 1]:
			_box(_iron if k % 3 else _rust, gate_at + Vector3(k * 0.16, bar_h * 0.5, 0.01 * slope),
				Vector3(0.018, bar_h * 1.5, 0.018), Vector3(0, 0, slope * PI * 0.25))
	# Water stains under the threshold.
	_box(_paint(Color("1e2418"), 0.3), Vector3(0, foot + 0.005, PORTAL + 0.3), Vector3(1.4, 0.01, 0.6))


## Adds a flat-faced arch stone to `tool`: the ring between radii `inner` and `outer` from angle
## `from` to `to` (0 on the left, PI on the right, round over the top), `depth` thick, its face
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


## Height of the banks over the lane: smothered slopes up from the wall tops to the woods.
static func _bank_height(x: float, z: float) -> float:
	var lane := ground_at(0, z)
	var y := lane - 0.3
	var out := absf(x) - LANE_HALF
	if out > 0.0:
		y = lane + _wall_height(z) + out * 0.55 + 0.2 * sin(x * 1.3 + z * 0.7)
	if z < PORTAL - 0.6:
		y = maxf(y, ground_at(0, PORTAL) + 3.6 + (PORTAL - 0.6 - z) * 0.35)
	return y


func _build_banks() -> void:
	var ground := _heightfield(Vector2(-9, -24), Vector2(18, 14.6), 0.6, _bank_height, _bank)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	# Nettles, ivy and ferns heaped over the banks ahead and spilling over the wall tops.
	var growth: Array = []
	for k in 170:
		var x := rng.randf_range(-8.5, 8.5)
		var z := rng.randf_range(-23.0, NEAR_Z)
		if absf(x) < LANE_HALF + 0.3:
			continue
		var size := rng.randf_range(0.4, 0.95)
		growth.append(_blob_at(Vector3(x, _bank_height(x, z) + size * 0.25, z), Vector3(size * 1.3, size * 0.75, size * 1.3), rng.randf() * TAU))
	# Over the portal's coping and hanging down its face.
	for k in 26:
		var x := rng.randf_range(-2.6, 2.6)
		var size := rng.randf_range(0.3, 0.6)
		growth.append(_blob_at(Vector3(x, ground_at(0, PORTAL) + 3.6 + rng.randf_range(0.0, 0.4), PORTAL - rng.randf_range(0.3, 1.4)),
			Vector3(size * 1.2, size * 0.8, size), rng.randf() * TAU))
	_scatter(_lump_mesh(13, 0.5, 7, 5), _nettles, growth, false)
	# Ivy along the wall faces, and ferns at their foot.
	var ivy: Array = []
	for side: int in [-1, 1]:
		for k in 14:
			var z := rng.randf_range(PORTAL + 0.3, NEAR_Z)
			var y := ground_at(0, z) + rng.randf_range(0.5, _wall_height(z) + 0.1)
			var size := rng.randf_range(0.15, 0.35)
			ivy.append(_blob_at(Vector3(side * (LANE_HALF - 0.02), y, z), Vector3(size * 0.4, size, size * 1.4), 0.0))
	for k in 10:
		var side := -1 if k % 2 == 0 else 1
		var z := rng.randf_range(PORTAL + 0.5, NEAR_Z)
		var size := rng.randf_range(0.15, 0.3)
		ivy.append(_blob_at(Vector3(side * (LANE_HALF - 0.1), ground_at(0, z) + 0.05, z), Vector3(size * 1.4, size * 0.6, size * 1.4), rng.randf()))
	_scatter(_lump_mesh(15, 0.6, 8, 5), _leaves, ivy, false)


## The trees ahead on the banks, their crowns closing over the lane: they throw the sun's
## dappling over the camp, so they're the only scenery that casts a shadow.
func _build_trees() -> void:
	var crowns: Array = []
	var trunks: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var spots: Array[Vector2] = [Vector2(5.0, -9.0), Vector2(-6.0, -14.0), Vector2(3.5, -17.0),
		Vector2(-5.0, -10.0), Vector2(8.5, -14.0), Vector2(0.5, -20.0)]
	for spot in spots:
		var foot := Vector3(spot.x, _bank_height(spot.x, spot.y) - 0.2, spot.y)
		var height := rng.randf_range(8.0, 11.0)
		var lean := Vector3(-signf(spot.x) * rng.randf_range(0.6, 1.6), height, rng.randf_range(-0.5, 0.5))
		trunks.append(Transform3D(Basis(Quaternion(Vector3.UP, lean.normalized())).scaled(Vector3(1, lean.length(), 1)), foot + lean * 0.5))
		for k in 5:
			var up := rng.randf_range(0.6, 1.0)
			var centre := foot + lean * up + Vector3(rng.randf_range(-1.8, 1.8), rng.randf_range(-0.4, 0.6), rng.randf_range(-1.8, 1.8))
			var size := rng.randf_range(1.4, 2.4)
			crowns.append(_blob_at(centre, Vector3(size * 1.2, size * 0.7, size * 1.2), rng.randf() * TAU))
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.12
	trunk.bottom_radius = 0.3
	trunk.height = 1.0
	trunk.radial_segments = 7
	trunk.rings = 1
	_scatter(trunk, _bark, trunks, false)
	_scatter(_lump_mesh(21, 0.55, 7, 5), _canopy, crowns)


## The guard's spot before the gate: his crate, the table crate and its board, his things.
func _build_camp() -> void:
	var foot := ground_at(0, TABLE_AT.y)
	_hd_crate(Vector3(TABLE_AT.x, foot - 0.02, TABLE_AT.y), 0.56, 0.1, 5)
	_place_prop(CRATE, guard_seat() - Vector3(0, 0.02, 0), SEAT_HEIGHT + 0.04, 0.5)
	# His long-handled pole against the wall, a sack, and a lantern on a hook by the door.
	_box(_bark, Vector3(-LANE_HALF + 0.1, ground_at(0, -11.4) + 1.0, -11.4), Vector3(0.04, 2.0, 0.04), Vector3(0, 0, 0.12))
	_scatter(_lump_mesh(37, 0.35, 8, 5, true), _paint(Color("8a7a5a"), 1.0),
		[_blob_at(Vector3(-0.8, ground_at(0, -12.0) + 0.22, -12.0), Vector3(0.3, 0.32, 0.25), 0.0)])
	var lamp_at := Vector3(-0.95, ground_at(0, PORTAL) + 2.1, PORTAL + 0.18)
	_box(_iron, lamp_at + Vector3(0, 0.2, -0.08), Vector3(0.02, 0.02, 0.2))
	_box(_iron, lamp_at + Vector3(0, 0.12, 0), Vector3(0.14, 0.03, 0.14))
	# The glass is lit by its own flame (the light just in front of it), so it needs no glowing
	# shader of its own (docs/PERFORMANCE.md, scene budgets: 8 shaders).
	_box(_paint(Color("ffe2a8"), 0.3), lamp_at, Vector3(0.1, 0.16, 0.1))
	_box(_iron, lamp_at + Vector3(0, -0.1, 0), Vector3(0.14, 0.03, 0.14))
	_lantern_light = _omni(lamp_at + Vector3(0, 0, 0.12), Color("ffb060"), 0.7, 3.5)


## A grid of ground from `corner` (x, z) across `size`, `step` apart, its height at each point
## given by `height` (x, z) -> y, with smooth normals from the grid.
func _heightfield(corner: Vector2, size: Vector2, step: float, height: Callable, material: Material) -> MeshInstance3D:
	var columns := int(ceil(size.x / step))
	var rows := int(ceil(size.y / step))
	var at := func(i: int, j: int) -> Vector3:
		var x := corner.x + size.x * i / columns
		var z := corner.y + size.y * j / rows
		return Vector3(x, height.call(x, z), z)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rows + 1:
		for i in columns + 1:
			var left: Vector3 = at.call(maxi(i - 1, 0), j)
			var right: Vector3 = at.call(mini(i + 1, columns), j)
			var back: Vector3 = at.call(i, maxi(j - 1, 0))
			var front: Vector3 = at.call(i, mini(j + 1, rows))
			tool.set_normal((front - back).cross(right - left).normalized())
			tool.add_vertex(at.call(i, j))
	for j in rows:
		for i in columns:
			var k := j * (columns + 1) + i
			for index: int in [k, k + 1, k + columns + 1, k + columns + 1, k + 1, k + columns + 2]:
				tool.add_index(index)
	return _mesh(self, tool.commit(), material, Vector3.ZERO)


## A lumpy blob of unit radius (bushes, crowns, a sack): a sphere pushed about by noise.
static func _lump_mesh(seed: int, roughness: float, segments: int, rings: int, faceted := false) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = segments * 2
	sphere.rings = rings * 2
	var arrays := sphere.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.9
	noise.fractal_octaves = 3
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1 if faceted else 0)
	for index in indices:
		var v := vertices[index]
		tool.add_vertex(v * (1.0 + roughness * noise.get_noise_3dv(v * 1.7)))
	tool.generate_normals()
	return tool.commit()


## Many copies of `mesh` in one draw: `transforms` places each.
func _scatter(mesh: Mesh, material: Material, transforms: Array, shadows := true) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = transforms.size()
	for index in transforms.size():
		batch.set_instance_transform(index, transforms[index])
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = material
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


static func _blob_at(at: Vector3, size: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled(size), at)


## A crate whose lid is rebuilt as real bevelled planks in a procedural wood: the prop's 1k
## texture smears across the screen in the play view, where the table crate fills the frame.
func _hd_crate(at: Vector3, height: float, yaw: float, planks: int) -> void:
	var crate := _place_prop(CRATE, at, height, yaw)
	var lid: MeshInstance3D
	for mesh: MeshInstance3D in crate.find_children("*", "MeshInstance3D", true, false):
		if "lid" in mesh.name.to_lower():
			lid = mesh
	if not lid:
		return
	# The lid's box in the crate's own (unscaled, unrotated) frame.
	var to_crate := crate.global_transform.affine_inverse() * lid.global_transform
	var box := to_crate * lid.get_aabb()
	lid.visible = false
	var factor := crate.basis.get_scale().x
	var size := box.size * factor
	var top := crate.global_transform * Vector3(box.get_center().x, box.end.y, box.get_center().z)
	var frame := Node3D.new()
	frame.position = top
	frame.rotation.y = yaw
	add_child(frame)
	# Planks run along the crate's longer side.
	var along := size.x >= size.z
	var length := size.x if along else size.z
	var span := size.z if along else size.x
	var thick := clampf(size.y, 0.018, 0.03)
	var gap := 0.013
	var width := (span - gap * (planks - 1)) / planks
	var rng := RandomNumberGenerator.new()
	rng.seed = planks * 31 + int(at.z * 100.0)
	var wood := ShaderMaterial.new()
	wood.shader = PLANK
	wood.set_shader_parameter("plank_half", Vector2(length * 0.5, width * 0.5))
	# A dark, damp underside showing through the gaps instead of the crate's own lid texture.
	var under := BoxMesh.new()
	under.size = Vector3(length, 0.004, span) if along else Vector3(span, 0.004, length)
	_mesh(frame, under, _dark, Vector3(0, -thick - 0.005, 0))
	var nails: Array = []
	for k in planks:
		var offset := -span * 0.5 + width * (k + 0.5) + gap * k
		# Old, swollen and dried too often: uneven lengths, some planks sunk or lifted, a little twisted.
		var plank_len := length - rng.randf_range(0.0, 0.03)
		var lift := rng.randf_range(-0.004, 0.003)
		var mesh := _bevel_box(Vector3(plank_len, thick, width - rng.randf_range(0.0, 0.008)), 0.006)
		var node := _mesh(frame, mesh, wood, Vector3(rng.randf_range(-0.01, 0.01), -thick * 0.5 + lift, offset))
		node.rotation = Vector3(rng.randf_range(-0.012, 0.012), rng.randf_range(-0.012, 0.012), rng.randf_range(-0.006, 0.006))
		if not along:
			node.position = Vector3(offset, -thick * 0.5 + lift, node.position.x)
			node.rotation.y += PI * 0.5
		# Two nails into the battens at each end.
		for end: float in [-1.0, 1.0]:
			for side: float in [-0.25, 0.25]:
				var p := Vector3(end * (plank_len * 0.5 - 0.035), lift + 0.0015, side * width)
				nails.append(Transform3D(Basis(), node.basis * p + node.position))
	var nail_mesh := CylinderMesh.new()
	nail_mesh.top_radius = 0.0055
	nail_mesh.bottom_radius = 0.0065
	nail_mesh.height = 0.004
	nail_mesh.radial_segments = 16
	nail_mesh.rings = 0
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = nail_mesh
	batch.instance_count = nails.size()
	for index in nails.size():
		batch.set_instance_transform(index, nails[index])
	var nail_node := MultiMeshInstance3D.new()
	nail_node.multimesh = batch
	nail_node.material_override = _paint(Color("2a2420"), 0.5, 0.7)
	nail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	frame.add_child(nail_node)


## A box of `size` with its edges chamfered by `bevel`, flat-shaded so the chamfers catch light.
static func _bevel_box(size: Vector3, bevel: float) -> ArrayMesh:
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.9)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	# corner(s, a): the corner with signs s, on the face whose normal is axis a.
	var corner := func(s: Vector3, a: int) -> Vector3:
		var v := Vector3(s.x * (h.x - b), s.y * (h.y - b), s.z * (h.z - b))
		v[a] = s[a] * h[a]
		return v
	var add := func(points: Array) -> void:
		var centre := Vector3.ZERO
		for p: Vector3 in points:
			centre += p
		centre /= points.size()
		for k in range(1, points.size() - 1):
			var a: Vector3 = points[0]
			var c1: Vector3 = points[k]
			var c2: Vector3 = points[k + 1]
			# Godot's front faces wind clockwise: the cross product points inward.
			if (c1 - a).cross(c2 - a).dot(centre) > 0.0:
				var t := c1
				c1 = c2
				c2 = t
			for v: Vector3 in [a, c1, c2]:
				tool.set_uv(Vector2(v.x, v.z))
				tool.add_vertex(v)
	var signs := [-1.0, 1.0]
	# The six faces.
	for a in 3:
		for sa: float in signs:
			var quad: Array = []
			for pair: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var s := Vector3.ZERO
				s[a] = sa
				s[(a + 1) % 3] = pair.x
				s[(a + 2) % 3] = pair.y
				quad.append(corner.call(s, a))
			add.call(quad)
	# The twelve chamfers, along axis k between faces a and c.
	for k in 3:
		var a := (k + 1) % 3
		var c := (k + 2) % 3
		for sa: float in signs:
			for sc: float in signs:
				var s0 := Vector3.ZERO
				s0[a] = sa
				s0[c] = sc
				s0[k] = -1.0
				var s1 := s0
				s1[k] = 1.0
				add.call([corner.call(s0, a), corner.call(s1, a), corner.call(s1, c), corner.call(s0, c)])
	# The eight corner facets.
	for sx: float in signs:
		for sy: float in signs:
			for sz: float in signs:
				var s := Vector3(sx, sy, sz)
				add.call([corner.call(s, 0), corner.call(s, 1), corner.call(s, 2)])
	tool.generate_normals()
	return tool.commit()

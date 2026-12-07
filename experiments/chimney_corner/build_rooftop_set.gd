extends SceneTree
## Bake the play-set masonry and the city below it; generated hero props stay intact.
## Run with the actual renderer (not headless), after paint_city_atlas.gd and an import:
##   <godot> --path . --script res://experiments/chimney_corner/build_rooftop_set.gd
##
## Scale: the board is a real 47 cm board, so everything past the parapet is built in real
## metres. The city falls away from our roof toward the river and bridge in the plate: near
## neighbours' eaves sit ~6 m below us, the farthest rows ~25 m below, so the roofs recede up
## the frame toward the horizon and the fog between rows gives the depth layering.
## All city geometry is two merged surfaces (one shaded atlas, one animated lit-window surface),
## low-poly with point-sampled 64 px tiles: PS1 technique, two draw calls.

## The seated camera (rooftop.gd SEAT): faces are wound toward it and unseen sides skipped.
const CAMERA := Vector3(0, 0.98, 0.80)
const LOOK_AT := Vector3(0, 0.19, -0.22)
## The play set stands this much nearer the seat than authored (rooftop.gd LIP).
const LIP_Z := 0.08
## Where the city was laid out from: the hero roofs in ChimneyCorner.tscn were pushed out along
## view rays from here, and the rows' eaves angles are measured from here.
const LAYOUT := Vector3(0, 0.50, 0.88)
## Hero roofs are pushed out along their view rays by this factor (see ChimneyCorner.tscn).
const HERO_SCALE := 8.0
## The street below the near rows. From the raised seat you see down past the ledge to it, so
## the near houses stand on it rather than ending in mid-air over the fog.
const GROUND_Y := -24.0
const ATLAS := "res://experiments/chimney_corner/textures/city_atlas.png"

# Atlas tiles, (column, row) of 64 px in a 256 px texture.
const FACADES := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]
const LIT := {Vector2i(0, 0): Vector2i(0, 2), Vector2i(1, 0): Vector2i(0, 2), Vector2i(2, 0): Vector2i(1, 2), Vector2i(3, 0): Vector2i(0, 2)}
const SLATES := [Vector2i(0, 1), Vector2i(1, 1), Vector2i(3, 3)]
const CHIMNEY := Vector2i(2, 1)
const POT := Vector2i(3, 1)
const STONE := Vector2i(2, 2)
const LEAD := Vector2i(3, 2)
const SIDE := Vector2i(2, 3)
const ARCH := Vector2i(0, 3)
const ARCH_LIT := Vector2i(1, 3)
# Window opening inside a facade tile, in tile pixels (see paint_city_atlas.gd).
const WINDOW := Rect2(22, 12, 20, 38)

var rng := RandomNumberGenerator.new()
var shell := SurfaceTool.new()
var glow := SurfaceTool.new()
## Window seeds come from their own stream so the city layout (rng) never shifts with them.
var seeds := RandomNumberGenerator.new()
var _window_seed := 0.0
## Beyond ~70 m the fog and the pixel grid swallow small parts: simpler pots, no dormers.
var _far := false
var stats := {"houses": 0, "lit": 0, "dormers": 0, "pitched": 0}

func _init() -> void:
	call_deferred("_bake")

func _bake() -> void:
	var kit = load("res://common/scene_kit.gd").new()
	kit.name = "RoofStructure"
	root.add_child(kit)
	var stone := material(Color(0.30, 0.28, 0.26))
	var coping := material(Color(0.56, 0.53, 0.49))
	for masonry in [stone, coping]:
		masonry.albedo_texture = load("res://experiments/chimney_corner/textures/coping.png")
		masonry.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		masonry.uv1_world_triplanar = true
		masonry.uv1_scale = Vector3(2.2, 2.2, 2.2)
	# A broad, supported coping shelf carries the board and lantern. Its right return
	# belongs to the same orthogonal parapet, rather than intersecting at an arbitrary angle.
	# It runs on past the left frame edge, under the chimney breast, so the chimney frames the left.
	kit._box(stone, Vector3(-0.47, -0.28, 0 + LIP_Z), Vector3(2.12, 0.48, 0.55))
	for x in range(-3, 6):
		for row in 2:
			kit._box(coping, Vector3(-0.71 + x * 0.238, -0.035, -0.15 + row * 0.30 + LIP_Z), Vector3(0.226, 0.07, 0.288))
	kit._box(stone, Vector3(0.64, -0.30, 0.17 + LIP_Z), Vector3(0.20, 0.52, 1.08))
	for z in 4:
		kit._box(coping, Vector3(0.64, -0.035, -0.245 + z * 0.275 + LIP_Z), Vector3(0.24, 0.07, 0.263))
	# The player's terrace is behind the parapet, below the coping.
	kit._box(stone, Vector3(0, -0.55, 0.85 + LIP_Z), Vector3(2.4, 0.12, 1.7))
	kit._flush_boxes()
	seeds.seed = 4242
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_city()
	var city := ArrayMesh.new()
	shell.generate_tangents()
	shell.commit(city)
	glow.commit(city)
	var atlas: Texture2D = load(ATLAS)
	var opaque := StandardMaterial3D.new()
	opaque.albedo_texture = atlas
	opaque.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	opaque.roughness = 1.0
	opaque.metallic_specular = 0.15
	# Each lit window lives on its own (city_windows.gdshader reads its seed from COLOR.r).
	var lit := ShaderMaterial.new()
	lit.shader = load("res://experiments/chimney_corner/city_windows.gdshader")
	lit.set_shader_parameter("atlas", atlas)
	city.surface_set_material(0, opaque)
	city.surface_set_material(1, lit)
	city.surface_set_name(0, "CityShell")
	city.surface_set_name(1, "CityWindows")
	var instance := MeshInstance3D.new()
	instance.name = "City"
	instance.mesh = city
	kit.add_child(instance)
	kit.add_child(_lamp_halos())
	for child in kit.get_children():
		child.owner = kit
		if child is GeometryInstance3D:
			child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	await process_frame
	await process_frame
	kit.set_script(null)
	var packed := PackedScene.new()
	packed.pack(kit)
	ResourceSaver.save(packed, "res://experiments/chimney_corner/RoofStructure.tscn")
	print("city: %s, %d triangles" % [stats, city.get_faces().size() / 3])
	quit()

func material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	m.albedo_texture = load("res://menu/props/cobbles.jpg")
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.65, 0.65, 0.65)
	return m

## Where a hero model's authored (miniature) position lands at real scale.
static func hero(point: Vector3) -> Vector3:
	return LAYOUT + (point - LAYOUT) * HERO_SCALE

func _build_city() -> void:
	rng.seed = 1888
	# Walls under the two generated hero roofs (their authored shells, at real scale).
	var left_top := hero(Vector3(-0.43, -0.30, -1.30))
	_walls(left_top.x - 4.16, left_top.x + 4.16, left_top.z + 3.04, 6.08, left_top.y, FACADES[1], 0.30, _storeys(left_top.y))
	var mid_top := hero(Vector3(0.92, -0.95, -2.45))
	_walls(mid_top.x - 3.28, mid_top.x + 3.28, mid_top.z + 2.40, 4.8, mid_top.y, FACADES[0], 0.30, _storeys(mid_top.y))
	# Lead flats close the shells' tops: without them the gap between the cornice and the hero
	# roof's eaves showed straight through the house to lit dormers on the row behind.
	for shell_top: Array in [[left_top, 4.16, 3.04, 6.08], [mid_top, 3.28, 2.40, 4.8]]:
		var top: Vector3 = shell_top[0]
		var half: float = shell_top[1]
		var front: float = top.z + shell_top[2]
		_quad(Vector3(top.x - half, top.y - 0.03, front), Vector3(top.x + half, top.y - 0.03, front),
			Vector3(top.x + half, top.y - 0.03, front - shell_top[3]), Vector3(top.x - half, top.y - 0.03, front - shell_top[3]), _tile(LEAD))
	# Terraced rows, nearest first. Each: distance from the camera to the row front, eaves angle
	# below the horizon, and gaps (x ranges) left for the hero roofs.
	# No terrace stands level with the hero roof: it would only be a dark mass beside the board.
	var rows := [
		[24.3, 24.5, [Vector2(mid_top.x - 3.7, mid_top.x + 3.7)]],
		[34.0, 21.0, []],
		[46.0, 18.6, []],
		[60.0, 17.2, []],
		[77.0, 17.0, []],
		[98.0, 16.6, []],
		[124.0, 16.3, []],
	]
	for spec in rows:
		var distance: float = spec[0]
		var front := LAYOUT.z - distance
		var eaves := LAYOUT.y - distance * tan(deg_to_rad(spec[1]))
		# Wide enough for a 21:9 window at the shared FOV framing.
		var reach := distance * 1.07 + 5.0
		var x := -reach + rng.randf_range(0.0, 4.0)
		while x < reach:
			var width := rng.randf_range(5.0, 8.5)
			var skip := false
			for gap: Vector2 in spec[2]:
				if x + width > gap.x and x < gap.y:
					skip = true
			if not skip and rng.randf() > 0.07:
				var jitter := rng.randf_range(-1.2, 1.2) * (1.0 + distance / 60.0)
				var depth := rng.randf_range(7.0, 10.0)
				var rise := rng.randf_range(-1.4, 1.4) * (1.0 + distance / 50.0)
				# Lower storeys are under the next row's roofs and the fog: draw only what shows.
				_far = distance > 70.0
				_house(x, x + width, front + jitter, depth, eaves + rise, maxi(_storeys(eaves + rise), 2 if _far else 3))
			x += width + (rng.randf_range(2.0, 5.0) if rng.randf() < 0.12 else 0.0)
	_tower()
	_neighbour()
	# The street under every row, from under our own building out to the last terrace: dark
	# wet setts (the lead tile) in 3 m tiles near, coarser where the fog takes them. Seen only
	# down the gaps between the houses, 24 m below.
	_quad_strip(Vector3(-36.0, GROUND_Y, 1.0), Vector3(36.0, GROUND_Y, 1.0),
		Vector3(36.0, GROUND_Y, -30.0), Vector3(-36.0, GROUND_Y, -30.0), LEAD, 3.0, 3.0)
	_quad_strip(Vector3(-140.0, GROUND_Y, -30.0), Vector3(140.0, GROUND_Y, -30.0),
		Vector3(140.0, GROUND_Y, -130.0), Vector3(-140.0, GROUND_Y, -130.0), LEAD, 10.0, 10.0)

## The next house along our terrace, four storeys lower: past the parapet's right end you look
## down onto its slates, not 24 m of open street. Built after the rows so their layout holds.
func _neighbour() -> void:
	var x0 := 0.8
	var x1 := 10.8
	var front := 1.0
	var back := -12.0
	var eaves := -15.0
	_walls(x0, x1, front, front - back, eaves, FACADES[2], 0.25, _storeys(eaves))
	# Ridge running away from us, so both slopes face up toward the seat.
	var mid := (x0 + x1) * 0.5
	var rise := (x1 - x0) * 0.5 * tan(deg_to_rad(22.0))
	_quad_strip(Vector3(x0 - 0.2, eaves, front), Vector3(x0 - 0.2, eaves, back),
		Vector3(mid, eaves + rise, back), Vector3(mid, eaves + rise, front), SLATES[0], 2.4, 2.4)
	_quad_strip(Vector3(x1 + 0.2, eaves, back), Vector3(x1 + 0.2, eaves, front),
		Vector3(mid, eaves + rise, front), Vector3(mid, eaves + rise, back), SLATES[0], 2.4, 2.4)
	_stacks(x0 + 0.8, x1 - 0.8, back + 2.5, eaves + rise * 0.5)

## Storeys of 3.1 m from these eaves down to the street (none for rows already below it).
static func _storeys(eaves: float) -> int:
	return maxi(0, ceili((eaves - GROUND_Y) / 3.1))

## A terraced house: facade of window bays facing the camera, cornice, roof, chimney stacks.
func _house(x0: float, x1: float, front: float, depth: float, eaves: float, floors: int) -> void:
	stats.houses += 1
	var facade: Vector2i = FACADES[rng.randi() % FACADES.size()]
	var lit_odds := rng.randf_range(0.10, 0.38)
	_walls(x0, x1, front, depth, eaves, facade, lit_odds, floors)
	var slate: Vector2i = SLATES[rng.randi() % SLATES.size()]
	var kind := rng.randf()
	var ridge_z := front - depth * 0.5
	if kind < 0.62:
		# Pitched roof, ridge along the terrace.
		stats.pitched += 1
		var rise := depth * 0.5 * tan(deg_to_rad(rng.randf_range(32.0, 45.0)))
		_quad_strip(Vector3(x0 - 0.15, eaves, front + 0.35), Vector3(x1 + 0.15, eaves, front + 0.35),
			Vector3(x1 + 0.15, eaves + rise, ridge_z), Vector3(x0 - 0.15, eaves + rise, ridge_z), slate, 2.4, 2.4)
		for side: float in _seen_sides(x0, x1):
			_tri(Vector3(side, eaves, front), Vector3(side, eaves, front - depth), Vector3(side, eaves + rise, ridge_z), SIDE)
		_stacks(x0, x1, ridge_z, eaves + rise)
		if rng.randf() < 0.7 and not _far:
			_dormer(lerpf(x0, x1, rng.randf_range(0.3, 0.7)), front, eaves, rise, ridge_z)
	elif kind < 0.80:
		# Mansard: steep slate face with dormers, flat lead top.
		var rise := rng.randf_range(2.4, 3.2)
		var inset := rise / tan(deg_to_rad(72.0))
		_quad_strip(Vector3(x0, eaves, front + 0.3), Vector3(x1, eaves, front + 0.3),
			Vector3(x1, eaves + rise, front - inset), Vector3(x0, eaves + rise, front - inset), slate, 2.4, 2.4)
		_quad(Vector3(x0, eaves + rise, front - inset), Vector3(x1, eaves + rise, front - inset),
			Vector3(x1, eaves + rise, front - depth), Vector3(x0, eaves + rise, front - depth), _tile(LEAD))
		for side: float in _seen_sides(x0, x1):
			_quad(Vector3(side, eaves, front), Vector3(side, eaves, front - depth),
				Vector3(side, eaves + rise, front - depth), Vector3(side, eaves + rise, front - inset), _tile(SIDE))
		var bays := maxi(1, roundi((x1 - x0) / 2.6))
		for bay in bays:
			if rng.randf() < 0.75:
				var at := lerpf(x0, x1, (bay + 0.5) / bays)
				_mansard_window(at, Vector3(at, eaves, front + 0.3), Vector3(at, eaves + rise, front - inset), 0.45)
		_stacks(x0, x1, front - depth * 0.6, eaves + rise)
	else:
		# Gable end toward us.
		var rise := (x1 - x0) * 0.5 * tan(deg_to_rad(rng.randf_range(35.0, 48.0)))
		var mid := (x0 + x1) * 0.5
		_tri(Vector3(x0, eaves, front), Vector3(x1, eaves, front), Vector3(mid, eaves + rise, front), FACADES[2])
		for side in [[x0 - 0.2, -1.0], [x1 + 0.2, 1.0]]:
			var edge: float = side[0]
			_quad_strip(Vector3(edge, eaves - 0.15, front + 0.3), Vector3(edge, eaves - 0.15, front - depth),
				Vector3(mid, eaves + rise, front - depth), Vector3(mid, eaves + rise, front + 0.3), slate, 2.4, 2.4)
		if rng.randf() < lit_odds * 1.6:
			_lit_window(Vector3(mid, eaves + rise * 0.35, front + 0.03), Vector2(0.8, 1.3))
		_stacks(x0, x0 + 1.2, front - depth * 0.5, eaves + rise * 0.6)

## Front facade (bays of the given tile), plain side walls, cornice. Lit windows overlay.
func _walls(x0: float, x1: float, front: float, depth: float, eaves: float, facade: Vector2i, lit_odds: float, floors: int) -> void:
	var bays := maxi(1, roundi((x1 - x0) / 2.3))
	var bay_w := (x1 - x0) / bays
	for floor_index in floors:
		var top := eaves - floor_index * 3.1
		for bay in bays:
			var a := x0 + bay * bay_w
			_quad(Vector3(a, top - 3.1, front), Vector3(a + bay_w, top - 3.1, front),
				Vector3(a + bay_w, top, front), Vector3(a, top, front), _tile(facade))
			if floor_index > 0 and rng.randf() < lit_odds:
				_overlay(a, bay_w, top, front, LIT[facade])
		for side: float in _seen_sides(x0, x1):
			_quad_strip(Vector3(side, top - 3.1, front), Vector3(side, top - 3.1, front - depth),
				Vector3(side, top, front - depth), Vector3(side, top, front), SIDE, 3.0, 3.1)
	# Cornice: a lit top edge and a shadowed underside give each eave line a crisp read.
	_box(Vector3(x0 - 0.12, eaves - 0.42, front), Vector3(x1 + 0.12, eaves, front + 0.32), STONE)

## A lit window on a facade bay: the same opening, taken from the lit tile, slightly proud.
func _overlay(a: float, bay_w: float, top: float, front: float, tile: Vector2i) -> void:
	stats.lit += 1
	_window_seed = seeds.randf()
	var u0 := WINDOW.position.x / 64.0
	var u1 := WINDOW.end.x / 64.0
	var v0 := WINDOW.position.y / 64.0
	var v1 := WINDOW.end.y / 64.0
	var x0 := a + bay_w * u0
	var x1 := a + bay_w * u1
	var y1 := top - 3.1 * v0
	var y0 := top - 3.1 * v1
	_quad_to(glow, Vector3(x0, y0, front + 0.02), Vector3(x1, y0, front + 0.02), Vector3(x1, y1, front + 0.02),
		Vector3(x0, y1, front + 0.02), _tile(tile, Rect2(u0, v0, u1 - u0, v1 - v0)))

func _lit_window(center: Vector3, size: Vector2, up := Vector3.UP) -> void:
	stats.lit += 1
	_window_seed = seeds.randf()
	_window_quad(glow, center, size, up, _tile(Vector2i(0, 2), Rect2(WINDOW.position / 64.0, WINDOW.size / 64.0)))

func _dark_window(center: Vector3, size: Vector2, up := Vector3.UP) -> void:
	_window_quad(shell, center, size, up, _tile(FACADES[1], Rect2(WINDOW.position / 64.0, WINDOW.size / 64.0)))

func _window_quad(tool: SurfaceTool, center: Vector3, size: Vector2, up: Vector3, uv: Rect2) -> void:
	var h := Vector3.RIGHT * size.x * 0.5
	var v := up.normalized() * size.y * 0.5
	_quad_to(tool, center - h - v, center + h - v, center + h + v, center - h + v, uv)

## A dormer standing proud of a pitched slope (eaves at `front` + 0.35, ridge at `ridge_z`).
func _dormer(x: float, front: float, eaves: float, rise: float, ridge_z: float) -> void:
	stats.dormers += 1
	var run := front + 0.35 - ridge_z
	var slope := rise / run
	var z := front - 0.3
	var base := eaves + (front + 0.35 - z) * slope - 0.1
	var top := base + 2.1
	var back := (top - base) / slope
	var w := 0.85
	_quad(Vector3(x - w, base, z), Vector3(x + w, base, z), Vector3(x + w, top, z), Vector3(x - w, top, z), _tile(SIDE))
	for side: float in _seen_sides(x - w, x + w):
		_tri(Vector3(side, base, z), Vector3(side, top, z - back), Vector3(side, top, z), SIDE)
	_quad(Vector3(x - w - 0.12, top, z + 0.18), Vector3(x + w + 0.12, top, z + 0.18),
		Vector3(x + w + 0.12, top + 0.12, z - back), Vector3(x - w - 0.12, top + 0.12, z - back), _tile(LEAD))
	if rng.randf() < 0.55:
		_lit_window(Vector3(x, base + 1.0, z + 0.02), Vector2(0.95, 1.35))
	else:
		_dark_window(Vector3(x, base + 1.0, z + 0.02), Vector2(0.95, 1.35))

## A window set into the steep mansard face, lying in its plane.
func _mansard_window(_x: float, foot: Vector3, head: Vector3, t: float) -> void:
	var up := head - foot
	var normal := Vector3(0, -up.z, up.y).normalized()
	var center := foot + up * t + normal * 0.05
	if rng.randf() < 0.5:
		_lit_window(center, Vector2(0.8, 1.3), up)
	else:
		_dark_window(center, Vector2(0.8, 1.3), up)

## Party-wall chimney stacks with terracotta pots: the skyline rhythm of the reference.
func _stacks(x0: float, x1: float, z: float, ridge: float) -> void:
	for edge: float in [x0, x1]:
		if rng.randf() < 0.3:
			continue
		var w := rng.randf_range(1.1, 2.0)
		var h := rng.randf_range(1.4, 2.6)
		var d := 0.75
		_box(Vector3(edge - w * 0.5, ridge - 1.2, z - d * 0.5), Vector3(edge + w * 0.5, ridge + h, z + d * 0.5), CHIMNEY)
		_box(Vector3(edge - w * 0.5 - 0.08, ridge + h - 0.18, z - d * 0.5 - 0.08), Vector3(edge + w * 0.5 + 0.08, ridge + h, z + d * 0.5 + 0.08), STONE)
		var pots := clampi(roundi(w / 0.45), 2, 4)
		for p in pots:
			var px := edge - w * 0.5 + (p + 0.5) * w / pots
			_pot(Vector3(px, ridge + h, z), rng.randf_range(0.45, 0.8))

func _pot(base: Vector3, height: float) -> void:
	# Six-sided tapering pot; only the camera-facing half is drawn.
	var sides := 4 if _far else 6
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		if sin((a0 + a1) * 0.5) < -0.2:
			continue
		var r0 := 0.17
		var r1 := 0.12
		var p0 := base + Vector3(cos(a0) * r0, 0, sin(a0) * r0)
		var p1 := base + Vector3(cos(a1) * r0, 0, sin(a1) * r0)
		var q1 := base + Vector3(cos(a1) * r1, height, sin(a1) * r1)
		var q0 := base + Vector3(cos(a0) * r1, height, sin(a0) * r1)
		_quad(p0, p1, q1, q0, _tile(POT, Rect2(float(i) / sides, 0, 1.0 / sides, 1)))

## The tall ornate building framing the right edge, like the reference's: rises above our eye
## line, its flank toward us lined with arched windows that recede into the fog.
func _tower() -> void:
	var x := 11.5
	var near := -14.5
	var far := -21.0
	var top := 3.0
	var floor_h := 3.4
	var floors := 9
	var bays := 4
	for f in floors:
		var y1 := top - 1.2 - f * floor_h
		for bay in bays:
			var z0 := lerpf(near, far, float(bay) / bays)
			var z1 := lerpf(near, far, float(bay + 1) / bays)
			_quad(Vector3(x, y1 - floor_h, z0), Vector3(x, y1 - floor_h, z1), Vector3(x, y1, z1), Vector3(x, y1, z0), _tile(ARCH))
			if f > 0 and rng.randf() < 0.4:
				# The arched opening of the tile (x 16..48, y 6..58), lit, drawn unshaded over it.
				stats.lit += 1
				_window_seed = seeds.randf()
				var sub := Rect2(16.0 / 64.0, 6.0 / 64.0, 32.0 / 64.0, 52.0 / 64.0)
				var za := lerpf(z0, z1, sub.position.x)
				var zb := lerpf(z0, z1, sub.end.x)
				var ya := y1 - floor_h * sub.end.y
				var yb := y1 - floor_h * sub.position.y
				_quad_to(glow, Vector3(x - 0.02, ya, za), Vector3(x - 0.02, ya, zb), Vector3(x - 0.02, yb, zb),
					Vector3(x - 0.02, yb, za), _tile(ARCH_LIT, sub))
		# Front face toward the camera, mostly out of frame, and string courses.
		_quad_strip(Vector3(x, y1 - floor_h, near), Vector3(x + 9.0, y1 - floor_h, near),
			Vector3(x + 9.0, y1, near), Vector3(x, y1, near), ARCH, 1.6, floor_h)
		_box(Vector3(x - 0.18, y1 - 0.22, far), Vector3(x + 0.05, y1, near + 0.18), STONE)
	# Cornice and a balustrade against the sky.
	_box(Vector3(x - 0.45, top - 1.2, far - 0.3), Vector3(x + 9.0, top - 0.75, near + 0.45), STONE)
	_box(Vector3(x - 0.3, top - 0.75, far), Vector3(x + 9.0, top - 0.6, near + 0.3), STONE)
	var post := near + 0.1
	while post > far:
		_box(Vector3(x - 0.22, top - 0.6, post - 0.12), Vector3(x - 0.02, top + 0.05, post), STONE)
		post -= 0.45
	_box(Vector3(x - 0.3, top + 0.05, far), Vector3(x + 9.0, top + 0.22, near + 0.3), STONE)
	# A corner pier carries the cornice return.
	_box(Vector3(x - 0.5, top - 1.2, near - 0.4), Vector3(x + 0.3, top + 0.9, near + 0.4), STONE)

## Gas lamps down in the streets, seen only as glows through the fog between the rows. One
## mesh of camera-facing quads (the camera never moves) drawn with the rooftop atmosphere shader.
func _lamp_halos() -> MeshInstance3D:
	var halos := SurfaceTool.new()
	halos.begin(Mesh.PRIMITIVE_TRIANGLES)
	var view := Basis.looking_at(LOOK_AT - CAMERA)
	# Streets run between the rows; their lamps glow up through the gaps past the nearer roofs.
	var streets := [[30.0, 21.0], [41.0, 18.6], [54.0, 17.2], [70.0, 16.2], [90.0, 15.5]]
	for street in streets:
		var distance: float = street[0]
		var y := LAYOUT.y - distance * tan(deg_to_rad(street[1])) - 1.0
		var x := -distance * 1.1 + rng.randf_range(0.0, 8.0)
		while x < distance * 1.1:
			var size := 2.2 + distance * 0.025
			var at := Vector3(x, y, LAYOUT.z - distance)
			var right := view.x * size
			var up := view.y * size
			var corners := [at - right - up, at + right - up, at + right + up, at - right + up]
			var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
			for i in [0, 3, 2, 0, 2, 1]:
				halos.set_uv(uvs[i])
				halos.add_vertex(corners[i])
			x += rng.randf_range(9.0, 16.0)
	var halo := MeshInstance3D.new()
	halo.name = "LampHalos"
	halo.mesh = halos.commit()
	var glow_material := ShaderMaterial.new()
	glow_material.shader = load("res://experiments/chimney_corner/atmosphere.gdshader")
	glow_material.set_shader_parameter("halo", true)
	glow_material.set_shader_parameter("opacity", 0.55)
	glow_material.set_shader_parameter("mist_color", Color(1.0, 0.66, 0.32))
	halo.material_override = glow_material
	return halo

# --- geometry helpers -------------------------------------------------------------------

func _tile(cell: Vector2i, sub := Rect2(0, 0, 1, 1)) -> Rect2:
	# UV rect inside the atlas; half-texel inset keeps point sampling inside the tile.
	var inset := 0.5 / 256.0
	var origin := Vector2(cell) * 0.25 + sub.position * 0.25
	var size := sub.size * 0.25
	return Rect2(origin + Vector2(inset, inset), size - Vector2(inset, inset) * 2.0)

## Quad a-b-c-d: a bottom-left, b bottom-right, c top-right, d top-left, seen from its front.
func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv: Rect2) -> void:
	_quad_to(shell, a, b, c, d, uv)

func _quad_to(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv: Rect2) -> void:
	var normal := (b - a).cross(d - a).normalized()
	var ua := Vector2(uv.position.x, uv.end.y)
	var ub := uv.end
	var uc := Vector2(uv.end.x, uv.position.y)
	var ud := uv.position
	# Godot culls counter-clockwise; emit clockwise as seen from the side facing the fixed
	# camera, so every drawn face is a front face (callers skip faces it can never see).
	# Third entry: where the corner sits in the window opening (lit windows only).
	var order := [[a, ua, Vector2(0, 0)], [d, ud, Vector2(0, 1)], [c, uc, Vector2(1, 1)],
		[a, ua, Vector2(0, 0)], [c, uc, Vector2(1, 1)], [b, ub, Vector2(1, 0)]]
	if normal.dot(CAMERA - a) < 0.0:
		normal = -normal
		order = [order[0], order[2], order[1], order[3], order[5], order[4]]
	for corner in order:
		if tool == glow:
			tool.set_color(Color(_window_seed, corner[2].x, corner[2].y))
		tool.set_normal(normal)
		tool.set_uv(corner[1])
		tool.add_vertex(corner[0])

## A quad tiled with whole atlas tiles every `step_u` x `step_v` metres.
func _quad_strip(a: Vector3, b: Vector3, c: Vector3, d: Vector3, cell: Vector2i, step_u: float, step_v: float) -> void:
	var nu := maxi(1, roundi(a.distance_to(b) / step_u))
	var nv := maxi(1, roundi(a.distance_to(d) / step_v))
	for i in nu:
		for j in nv:
			var s0 := float(i) / nu
			var s1 := float(i + 1) / nu
			var t0 := float(j) / nv
			var t1 := float(j + 1) / nv
			_quad(_bilerp(a, b, c, d, s0, t0), _bilerp(a, b, c, d, s1, t0), _bilerp(a, b, c, d, s1, t1),
				_bilerp(a, b, c, d, s0, t1), _tile(cell))

static func _bilerp(a: Vector3, b: Vector3, c: Vector3, d: Vector3, s: float, t: float) -> Vector3:
	return a.lerp(b, s).lerp(d.lerp(c, s), t)

func _tri(a: Vector3, b: Vector3, apex: Vector3, cell: Vector2i) -> void:
	var uv := _tile(cell)
	var normal := (b - a).cross(apex - a).normalized()
	if normal.dot(CAMERA - a) < 0.0:
		normal = -normal
		var swap := a
		a = b
		b = swap
	for corner in [[a, Vector2(uv.position.x, uv.end.y)], [apex, Vector2(uv.get_center().x, uv.position.y)], [b, uv.end]]:
		shell.set_normal(normal)
		shell.set_uv(corner[1])
		shell.add_vertex(corner[0])

## The side walls (at x0 and x1) the fixed camera can see: those facing away from x = 0.
static func _seen_sides(x0: float, x1: float) -> Array:
	var seen := []
	if CAMERA.x < x0:
		seen.append(x0)
	if CAMERA.x > x1:
		seen.append(x1)
	return seen

## Axis-aligned box, faces toward +y, +z and both x sides (the camera never sees -z or -y).
func _box(lo: Vector3, hi: Vector3, cell: Vector2i) -> void:
	var uv := _tile(cell)
	_quad(Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z), uv)
	_quad(Vector3(lo.x, hi.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z), uv)
	if CAMERA.x < lo.x:
		_quad(Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, hi.y, lo.z), uv)
	if CAMERA.x > hi.x:
		_quad(Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), uv)
	# Underside, only where the camera looks up at it (the tall building's cornices).
	if CAMERA.y < lo.y:
		_quad(Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z), uv)

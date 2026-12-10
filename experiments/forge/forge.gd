extends "res://common/encounter.gd"
## The forge: the game is played on a board resting on the blacksmith's anvil.
## Presentation only; the shared encounter owns commands, undo, clock and inspection.
##
## A painted plate (references/forge_backdrop_plate.png, built by make_plate.py from
## forge_backdrop_grindstone.png) shows the courtyard, hearth, porches, grinding wheel and sky,
## fitted to the fixed seat. The close props are real 3D TRELLIS models (props/*.glb, reduced by
## reduce_props.py) standing where references/forge_composition.png painted them: each is placed
## on the view ray through its spot on the plate, so from the seat it lines up with the painting.
## Inspection rotates the board, never the camera, so the alignment holds.
##
## The smith keeps a bar of iron hot on the anvil's horn, his hammer resting on it. The red-hot
## anvil (the `forge-hammer` board effect): now and then your turn starts with the square under one
## of your pieces glowing red hot (a Red hot tile, shown by common/red_hot_square.gd via the chess
## set). When your turn ends he lifts the hammer off his work, raises it over that square and
## smashes it: sparks burst off the blow, whatever stands there is crushed, and the square cools.
## His reply waits for the blow (InnMatch.Busy).

## The opening: you on your stool, your eye this far above and in front of the board's centre,
## looking across the anvil at the smith with the painted courtyard behind him. The plate and the
## far props are fitted to this shot (it is the painting's low eye level), unzoomed.
const SEATED_EYE := Vector3(0, 0.2, 1.0)
## Where you look: the smith's face, lowered a little toward the board.
const SEATED_LOOK := Vector3(0, 0.24, -0.7)
## How long he looks at you before he nods, the nod, and the move to the board.
const INTRO_LOOK_SECONDS := 0.9
const INTRO_NOD_SECONDS := 0.9
const TO_BOARD_SECONDS := 1.4
## Seated at the anvil, looking at the board exactly as the inn's player does.
## These copy inn/inn.gd's PLAY_PITCH, PLAY_DISTANCE and LEAN_ZOOM (keep them in step): preloading
## inn.gd would load the inn's whole world and its textures with it.
const PLAY_PITCH := 65.0
const PLAY_DISTANCE := 0.9
const PLAY_ZOOM := 0.72
## How far out the plate stands along the seat's view.
const PLATE_DEPTH := 8.0
const PLATE_ASPECT := 1670.0 / 1052.0
## The painting's share of the plate's height; the mirrored cobbles fill the rest.
const CONTENT := 942.0 / 1052.0
## The plate is shifted down by this fraction of its height (negative: up) so the hearth's fire
## clears the board; a sliver of the sky's top is cropped instead.
const PLATE_DROP := -0.02
## The anvil model's length horn tip to heel, and the middle of that span (glTF units, measured in
## Blender; the horn points to -x in the model).
const ANVIL_LENGTH := 0.991
const ANVIL_MIDDLE := -0.0045
## How much of the screen's width the whole anvil spans, horn to heel: the floor shows in the rest.
const ANVIL_SCREEN_SHARE := 1.0
## The anvil is this much deeper front to back than its model, length kept: its ~33 cm face then
## nearly reaches the 49 cm board's front and back edges.
const ANVIL_WIDEN := 1.45
## The anvil's stump in the model: its footprint (x by z) and the middle of it along x.
const STUMP_SIZE := Vector2(0.76, 0.76)
const STUMP_MIDDLE := 0.10
## The stone block the anvil stands on, raising the board; it reaches this far past the stump.
const BLOCK_HEIGHT := 0.28
const BLOCK_LIP := 0.06
## The two little stools, yours and your opponent's: seat height, and distance from the board's
## centre to each stool's centre.
const SEAT_HEIGHT := 0.55
const SEAT_DISTANCE := 1.05
## The smith's stool is taller, so a short man sits with his chest at the anvil's face; it stands
## just clear of the block. He is built for a seat SMITH_SEAT_HEIGHT up, his boots tucked back
## onto the stool's rung SMITH_RUNG up (both from his own origin, which is placed under his seat).
const SMITH_SEAT_HEIGHT := 0.80
const SMITH_RUNG := 0.3
## Where his seat is, below the board's base: fixed, whatever the window's shape does to the
## anvil's size (_fit_anvil), so he always sits as high over the board; his stool fills the rest.
const SMITH_SEAT_Y := -0.3
const SMITH_STOOL_GAP := 0.03
## Model heights (glTF units) of the reduced props, bottom at the origin.
const HEIGHTS := {"anvil": 0.781, "stool": 1.023}
## node, model, UV in the painting under the prop's base, its height as a fraction of the painting's,
## distance from the seat, yaw. Spots and sizes are measured in forge_composition.png.
const PROPS := [
	["StoolA", "stool", Vector2(0.384, 0.79), 0.08, 4.4, 0.3],
	["StoolB", "stool", Vector2(0.688, 0.775), 0.065, 5.2, -0.4],
	["HearthAnvil", "anvil", Vector2(0.495, 0.80), 0.10, 5.6, PI * 0.5],
]
## Where the painting's floor lines meet (the porch edges), as a fraction of its height: its eye level.
const HORIZON_V := 0.67
## Floor contact of each model (glTF units, x by z): the soft shadow under it covers this.
const FOOTPRINTS := {"anvil": Vector2(0.75, 0.75), "stool": Vector2(0.95, 0.95)}
## The hearth's fire, in the painting, and how far out its light hangs.
const FIRE_UV := Vector2(0.50, 0.66)
const FIRE_DEPTH := 6.8
## The hot iron on the horn: how far out past the board's left edge it lies, and its size.
const WORK_PAST_BOARD := 0.075
const WORK_SIZE := Vector3(0.1, 0.014, 0.014)
## And how far toward the smith along the horn, so it's in his hammer's reach.
const WORK_TOWARD_SMITH := 0.03
## The board's finish: brushed light steel and blackened steel squares in a forged frame.
const BOARD_FINISH := "steel"
const RED_HOT_TILE := "red-hot"
## How long a crushed piece lies flattened before it's set aside.
const CRUSHED_SECONDS := 0.45
## The work's tint at rest, and as it flares under a blow.
const WORK_COOL := Color(1, 1, 1)
const WORK_FLARE := Color(1.6, 1.5, 1.3)

const Blacksmith := preload("res://experiments/forge/blacksmith.gd")
const PAINTED_FLOOR := preload("res://experiments/forge/painted_floor.gdshader")

var _seat: Transform3D
var _smith: Blacksmith
## The yard's floor: the painting from the opening seat, fading to lit cobbles for play.
var _floor_material: ShaderMaterial
## The plate draws through the same shader, fully painted (the painting projected onto itself is
## itself), so the scene pays for one shader, not two (docs/PERFORMANCE.md section 2).
var _plate_material: ShaderMaterial
var _elapsed := 0.0
var _fire: OmniLight3D
var _noise := FastNoiseLite.new()
## The bar of hot iron he hammers, and where its top is (world space): where the sparks fly from.
var _work: MeshInstance3D
var _work_material: StandardMaterial3D
var _work_point := Vector3.ZERO
## A hammer blow is under way: the board holds still for it.
var _striking := false


func _build_encounter() -> void:
	super._build_encounter()
	# A board of worked steel (assets/boards/styles/steel.gdshader) to match the anvil.
	_board.board_finish = BOARD_FINISH
	_seat = _shot(SEATED_EYE, SEATED_LOOK)
	_camera.transform = _play_shot()
	_zoom = PLAY_ZOOM
	var anvil := $Stage/World/Anvil as Node3D
	# Horn to the left: the flat heel end lies on the right.
	anvil.rotation.y = 0.0
	# Worn iron: some sheen, warmed against the yard's purple ambient light.
	for mesh in anvil.find_children("*", "MeshInstance3D"):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface).duplicate() as StandardMaterial3D
			material.metallic = 0.55
			material.roughness = 0.5
			material.albedo_color = Color(0.95, 0.85, 0.78)
			mesh.set_surface_override_material(surface, material)
	# The smith, on his stool across the anvil, facing you; _fit_anvil places him.
	_smith = Blacksmith.new()
	$Stage/World.add_child(_smith)
	_smith.build(SMITH_SEAT_HEIGHT, SMITH_RUNG)
	_smith.set_reduced_motion(_reduced_motion)
	# Only his arms throw shadows onto the board (docs/PERFORMANCE.md, shadows): the rest of him,
	# and both stools, stay out of the shadow pass.
	for stool in [$Stage/World/SeatPlayer, $Stage/World/SeatOpponent]:
		for mesh: MeshInstance3D in stool.find_children("*", "MeshInstance3D"):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var arms: Array = _smith.get("_shoulders")
	for mesh: MeshInstance3D in _smith.find_children("*", "MeshInstance3D", true, false):
		if not arms.any(func(shoulder: Node3D) -> bool: return shoulder.is_ancestor_of(mesh)):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_floor()
	_build_work()
	_fire = $Stage/World/HearthFire
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = 1888
	for spec in PROPS:
		# Away from the board: no shadow pass, and a coarser LOD sooner.
		var prop := get_node("Stage/World/" + spec[0]) as Node3D
		for mesh in prop.find_children("*", "MeshInstance3D"):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh.lod_bias = 0.5
		_add_contact_shadow(prop, FOOTPRINTS[spec[1]])
	get_viewport().size_changed.connect(_fit_backdrop.call_deferred)
	_fit_backdrop.call_deferred()


static var _contact_material: StandardMaterial3D


## A soft dark blob on the ground under a prop. The props stand in front of a painting, which
## can't take their shadows, so without it they read as floating over the painted floor.
func _add_contact_shadow(prop: Node3D, footprint: Vector2) -> void:
	if _contact_material == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(0.03, 0.02, 0.03, 0.85))
		gradient.set_color(1, Color(0.03, 0.02, 0.03, 0.0))
		gradient.add_point(0.55, Color(0.03, 0.02, 0.03, 0.55))
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(0.5, 0.0)
		texture.width = 64
		texture.height = 64
		_contact_material = StandardMaterial3D.new()
		_contact_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_contact_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_contact_material.albedo_texture = texture
		_contact_material.disable_fog = true
	var plane := PlaneMesh.new()
	plane.size = footprint * 1.35
	var blob := MeshInstance3D.new()
	blob.name = "ContactShadow"
	blob.mesh = plane
	blob.material_override = _contact_material
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	blob.position.y = 0.004
	prop.add_child(blob)


## The camera's vertical field of view at `zoom` for the stage's current shape (encounter.gd
## _frame_stage's rule), whatever zoom the camera is at right now.
func _fov_at(zoom: float) -> float:
	var size := Vector2(_stage.size)
	var aspect := size.x / maxf(size.y, 1.0)
	return maxf(_base_fov, rad_to_deg(2.0 * atan(0.75 / maxf(aspect, 0.5)))) * zoom


## Plate height in metres at PLATE_DEPTH, covering the opening shot (unzoomed) at the stage's aspect.
func _plate_height() -> float:
	var size := Vector2(_stage.size)
	var height := 2.0 * PLATE_DEPTH * tan(deg_to_rad(_fov_at(1.0) * 0.5)) * 1.04
	# Shifted by PLATE_DROP, it must still reach both the top and the bottom of the view.
	return maxf(height / (1.0 - 2.0 * absf(PLATE_DROP)), height * size.x / size.y / PLATE_ASPECT)


## The point on the plate at `uv`, pulled in along its view ray to `depth` from the seat.
func _on_ray(uv: Vector2, depth: float) -> Vector3:
	var height := _plate_height()
	var local := Vector3((uv.x - 0.5) * height * PLATE_ASPECT, (0.5 - uv.y * CONTENT - PLATE_DROP) * height, -PLATE_DEPTH)
	var direction := (_seat.basis * local).normalized()
	return _seat.origin + direction * depth * local.length() / PLATE_DEPTH


## Sizes the anvil to span ANVIL_SCREEN_SHARE of the view's width at the board, centred under it,
## and stands it and the yard's floor on the ground. Follows the window's shape.
func _fit_anvil() -> void:
	var size := Vector2(_stage.size)
	var scale := _anvil_scale(size.x / size.y)
	var height: float = HEIGHTS["anvil"] * scale
	var anvil := $Stage/World/Anvil as Node3D
	anvil.scale = Vector3(scale, scale, scale * ANVIL_WIDEN)
	# Horn to -x, its middle lies at ANVIL_MIDDLE: centre it under the board.
	anvil.position = Vector3(-ANVIL_MIDDLE * scale, -height, 0)
	# A stone block under the stump raises the anvil, and the board with it.
	var block := $Stage/World/Block as MeshInstance3D
	block.scale = Vector3(STUMP_SIZE.x * scale + BLOCK_LIP * 2.0, BLOCK_HEIGHT, STUMP_SIZE.y * scale * ANVIL_WIDEN + BLOCK_LIP * 2.0)
	block.position = Vector3(anvil.position.x + STUMP_MIDDLE * scale, -height - BLOCK_HEIGHT * 0.5, 0)
	var ground := -height - BLOCK_HEIGHT
	# The yard's cobbles, real 3D under it all: from the inn's steep play shot they fill the view
	# around the anvil and take its and the board's shadows.
	($Stage/World/Floor as Node3D).position.y = ground
	# Your stool behind you (out of the play shot).
	var stool_scale: float = SEAT_HEIGHT / HEIGHTS["stool"]
	var yours := $Stage/World/SeatPlayer as Node3D
	yours.scale = Vector3.ONE * stool_scale
	yours.position = Vector3(0, ground, SEAT_DISTANCE)
	# The smith's across the anvil: as wide as yours, taller, just clear of the block.
	var his := $Stage/World/SeatOpponent as Node3D
	his.scale = Vector3(stool_scale, (SMITH_SEAT_Y - ground) / HEIGHTS["stool"], stool_scale)
	var half_stool: float = FOOTPRINTS["stool"].y * stool_scale * 0.5
	his.position = Vector3(0, ground, -(block.scale.z * 0.5 + half_stool + SMITH_STOOL_GAP))
	if _smith:
		_smith.position = Vector3(his.position.x, SMITH_SEAT_Y - SMITH_SEAT_HEIGHT, his.position.z)
	_place_work(anvil)


## The anvil's scale for a view of `aspect` (width over height): ANVIL_SCREEN_SHARE of its width.
func _anvil_scale(aspect: float) -> float:
	var half_width := PLAY_DISTANCE * tan(deg_to_rad(_fov_at(PLAY_ZOOM) * 0.5)) * aspect
	return ANVIL_SCREEN_SHARE * 2.0 * half_width / ANVIL_LENGTH


## The inn's play shot (inn.gd _lean_shot): a full-size board seen from PLAY_PITCH above,
## PLAY_DISTANCE from its centre, through PLAY_ZOOM.
func _play_shot() -> Transform3D:
	var pitch := deg_to_rad(PLAY_PITCH)
	var centre := Vector3(0, ChessSet.SURFACE, 0)
	return _shot(centre + Vector3(0, sin(pitch), cos(pitch)) * PLAY_DISTANCE, centre)


func _start_encounter() -> void:
	var intro := not (_reduced_motion or skip_intro)
	if intro:
		_camera.transform = _seat
		_set_zoom(1.0)
		_floor_material.set_shader_parameter("painted", 1.0)
	await _warm_up()
	if not is_inside_tree():
		return
	if prewarm:
		prewarmed.emit()
		return
	if not intro:
		_begin_play()
		return
	# He looks up from the board at you, nods you down, and goes back to it; the camera comes
	# down to the board: your move.
	_smith.look_at_target(_camera)
	await get_tree().create_timer(INTRO_LOOK_SECONDS).timeout
	if not is_inside_tree():
		return
	_smith.nod()
	await get_tree().create_timer(INTRO_NOD_SECONDS).timeout
	if not is_inside_tree():
		return
	_smith.settle()
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		_camera.transform = _seat.interpolate_with(_play_shot(), t)
		_set_zoom(lerpf(1.0, PLAY_ZOOM, t))
		_floor_material.set_shader_parameter("painted", 1.0 - t),
		0.0, 1.0, TO_BOARD_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_begin_play)


## The floor takes the scene's cobbles and the plate's painting (Forge.tscn) into PAINTED_FLOOR,
## and the plate takes the same shader.
func _build_floor() -> void:
	var floor := $Stage/World/Floor as MeshInstance3D
	var cobbles := (floor.mesh as PlaneMesh).material as StandardMaterial3D
	var plate := ($Stage/World/Backdrop as MeshInstance3D).material_override as StandardMaterial3D
	_floor_material = ShaderMaterial.new()
	_floor_material.shader = PAINTED_FLOOR
	_floor_material.set_shader_parameter("cobbles", cobbles.albedo_texture)
	_floor_material.set_shader_parameter("cobbles_normal", cobbles.normal_texture)
	var tint := cobbles.albedo_color
	_floor_material.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	_floor_material.set_shader_parameter("uv_scale", cobbles.uv1_scale.x)
	_floor_material.set_shader_parameter("roughness_value", cobbles.roughness)
	_floor_material.set_shader_parameter("plate", plate.albedo_texture)
	_floor_material.set_shader_parameter("seat", _seat.origin)
	_floor_material.set_shader_parameter("painted", 0.0)
	floor.material_override = _floor_material
	_plate_material = _floor_material.duplicate() as ShaderMaterial
	_plate_material.set_shader_parameter("painted", 1.0)
	($Stage/World/Backdrop as MeshInstance3D).material_override = _plate_material


func _fit_backdrop() -> void:
	# The backdrop and far props are fitted to the opening shot; nothing follows board inspection.
	_fit_anvil()
	var height := _plate_height()
	var plate := $Stage/World/Backdrop as MeshInstance3D
	plate.transform = _seat * Transform3D(Basis.IDENTITY, Vector3(0, -PLATE_DROP * height, -PLATE_DEPTH))
	plate.scale = Vector3(height * PLATE_ASPECT, height, 1)
	for material in [_floor_material, _plate_material]:
		material.set_shader_parameter("plate_from_world", Projection(plate.global_transform.affine_inverse()))
	for spec in PROPS:
		var prop := get_node("Stage/World/" + spec[0]) as Node3D
		var depth: float = spec[4]
		var base := _on_ray(spec[2], depth)
		# Its painted height on the plate, shrunk with the ray to its depth.
		var world_height: float = spec[3] * CONTENT * height * depth / PLATE_DEPTH
		# The painting was made from a low eye looking level: its floor runs to a horizon at
		# HORIZON_V, far below the seat's real one. Lean the prop away from the seat about its base by
		# how far that painted horizon lies below the real one, so it is seen at the painting's
		# angle and stands on the painted floor instead of hovering over it. The lean turns about
		# the seat's own right axis, so every prop's uprights stay upright on screen, as painted.
		var horizon := (_on_ray(Vector2(0.5, HORIZON_V), 1.0) - _seat.origin).normalized()
		var lean := Basis(_seat.basis.x, -asin(-horizon.y))
		var basis := lean * Basis(Vector3.UP, spec[5]).scaled(Vector3.ONE * world_height / HEIGHTS[spec[1]])
		prop.transform = Transform3D(basis, base)
	_fire.position = _on_ray(FIRE_UV, FIRE_DEPTH)


func _process(delta: float) -> void:
	_elapsed += delta
	# The hearth fire breathes; the plate's painted flames stay put.
	var flicker := _noise.get_noise_1d(_elapsed * 2.3) * 0.5 + _noise.get_noise_1d(_elapsed * 7.1 + 40.0) * 0.25
	_fire.light_energy = 3.4 * (1.0 + 0.22 * flicker)


func _thinking_text() -> String:
	return "The smith considers the board..."


## A bar of iron glowing hot from the hearth, lying on the anvil's horn: the smith's work.
func _build_work() -> void:
	# Unshaded, see-through and textured, like the props' contact shadows and the fires
	# (common/forge_sparks.gd): the same generated shader, so no new one. Hottest in the middle.
	var gradient := Gradient.new()
	gradient.set_color(0, Color("7a1c06"))
	gradient.set_color(1, Color("7a1c06"))
	gradient.add_point(0.5, Color("ffb040"))
	gradient.add_point(0.3, Color("ff5a14"))
	gradient.add_point(0.7, Color("ff5a14"))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	# Along the bar: the cylinder's V runs its length.
	texture.fill_to = Vector2(0, 1)
	texture.width = 4
	texture.height = 32
	_work_material = StandardMaterial3D.new()
	_work_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_work_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_work_material.disable_fog = true
	_work_material.albedo_texture = texture
	_work_material.albedo_color = WORK_COOL
	# A round bar lying along the horn.
	var bar := CylinderMesh.new()
	bar.top_radius = WORK_SIZE.y * 0.5
	bar.bottom_radius = WORK_SIZE.y * 0.5
	bar.height = WORK_SIZE.x
	bar.radial_segments = 10
	bar.rings = 1
	_work = MeshInstance3D.new()
	_work.name = "Work"
	_work.mesh = bar
	_work.material_override = _work_material
	_work.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_work.rotation.z = PI * 0.5
	# Not shown (user, 2026-12-10): the bar read as a stray hot rod beside the board. It still
	# marks the spot on the horn where the smith rests his hammer between blows.
	_work.visible = false
	$Stage/World.add_child(_work)


## Lays the work on top of the horn, just past the board's left edge, and rests his hammer on it.
## The horn's height there is read off the anvil's mesh, so it follows _fit_anvil's sizing.
func _place_work(anvil: Node3D) -> void:
	if not _work:
		return
	var half_board := ChessSet.FOOTPRINT * 0.5 + 0.025
	var spot := Vector2(-half_board - WORK_PAST_BOARD, -WORK_TOWARD_SMITH)
	var top := -INF
	for mesh: MeshInstance3D in anvil.find_children("*", "MeshInstance3D"):
		var to_world := mesh.global_transform
		for corner in mesh.mesh.get_faces():
			var at := to_world * corner
			if absf(at.x - spot.x) < 0.03 and absf(at.z - spot.y) < 0.05:
				top = maxf(top, at.y)
	if top == -INF:
		top = -0.03
	_work.position = Vector3(spot.x, top + WORK_SIZE.y * 0.5, spot.y)
	_work_point = _work.position + Vector3(0, WORK_SIZE.y * 0.5, 0)
	if _smith:
		_smith.set_work(_work_point)


## The squares the game has red hot right now.
func _hot_tiles() -> Array:
	return _match.Tiles().filter(func(entry: Dictionary) -> bool: return entry.get("id", "") == RED_HOT_TILE) \
		.map(func(entry: Dictionary) -> int: return int(entry["square"]))


## Your move has come in (the game's state already has it, and the turn end after it). If a red-hot
## square on the board has gone, the smith's hammer fell on it when your turn ended: play your move
## with whatever stood there still standing, then bring the hammer down and crush it. His reply
## waits until the blow has landed.
func _smash_after_your_move(from: int, to: int) -> void:
	var live: Array = _hot_tiles()
	var struck: Array = _board.hot_squares().filter(func(square: int) -> bool: return square not in live)
	if struck.is_empty():
		return
	_match.Busy = true
	_striking = true
	var pieces: Array = _match.Pieces()
	var standing := {}
	for entry: Dictionary in pieces:
		standing[int(entry["id"])] = true
	# Whoever stood on each struck square as your turn ended, if the blow took them: the piece you
	# moved onto it, or the one you left there.
	var crushed: Array[int] = []
	var staged := pieces.duplicate()
	for square: int in struck:
		var entry: Dictionary = _board.piece_entry_at(from) if to == square else (_board.piece_entry_at(square) if from != square else {})
		if entry.is_empty() or standing.has(int(entry["id"])):
			continue
		var victim := entry.duplicate()
		victim["square"] = square
		staged.append(victim)
		crushed.append(int(entry["id"]))
	_board.show_pieces(staged)
	await get_tree().create_timer(ChessSet.MOVE_SECONDS + 0.1).timeout
	if not is_inside_tree():
		return
	for square: int in struck:
		var point: Vector3 = _board.to_global(_board.square_point(square))
		_smith.smash(point)
		await _smith.struck
		if not is_inside_tree():
			return
		_board.fire().burst(_board.fire().to_local(point))
		_board.hot().quench(square)
		_flash_work()
		var holder: Node3D = _board.piece_at(square)
		if holder and int(holder.get_meta("entry", {}).get("id", -1)) in crushed:
			_crush(holder)
	await get_tree().create_timer(CRUSHED_SECONDS).timeout
	_striking = false
	_match.Busy = false


## A piece the hammer lands on is squashed flat, and springs back as it's set aside.
func _crush(holder: Node3D) -> void:
	var tween := holder.create_tween()
	tween.tween_property(holder, "scale", Vector3(1.35, 0.12, 1.35), 0.05).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_interval(CRUSHED_SECONDS)
	tween.tween_property(holder, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## The iron flares white-hot under the blow, and cools back.
func _flash_work() -> void:
	var tween := create_tween()
	tween.tween_property(_work_material, "albedo_color", WORK_FLARE, 0.04)
	tween.tween_property(_work_material, "albedo_color", WORK_COOL, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## The shared warm-up, then the hammer's own draws behind the same cover: a red-hot square (its
## glow, wash and embers), a burning square, a spray of sparks off the work and the board's marks,
## from the play shot. The embers and sparks are MultiMesh instances, a variant the scene draws
## nowhere else, so the first hot square or blow would otherwise stall a frame to compile them.
func _warm_up() -> void:
	_build_cover()
	_inspect.prepare_warmup()
	await ShaderWarmup.warm(_stage, func(done: float) -> void: _cover_bar.value = done * 0.9)
	if not is_inside_tree():
		return
	var shot := _camera.transform
	_camera.transform = _play_shot()
	var fire: Node3D = _board.fire()
	var squares: int = _match.Width * _match.Height
	_board.mark(0, [1, 2], [2], [3, 4], 5 % squares)
	# Key -1: no square of the game's, so a real fire is never touched.
	fire.ignite(-1, _board.square_point(squares / 2), 0.0, false)
	fire.burst(fire.to_local(_work_point))
	_board.hot().heat(-1, _board.square_point(0), false)
	for frame in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	fire.douse(-1, false)
	fire.stop_sparks()
	_board.hot().quench(-1, false)
	_board.mark(-1, [], [], [])
	_camera.transform = shot
	_inspect.reset()
	_cover_bar.value = 1.0
	_cover.queue_free()


func _board_ready() -> void:
	_board.fire().reduced_motion = _reduced_motion
	_board.hot().reduced_motion = _reduced_motion


func _scene_allows_inspect() -> bool:
	# The hammer comes down on the board: hold it still while he swings.
	return not _striking


func _before_move(from: int, to: int, by_enemy: bool) -> void:
	if by_enemy:
		_smith.reach(_board.to_global(_board.square_point(from)))
		await get_tree().create_timer(Blacksmith.REACH_SECONDS).timeout
	else:
		await _smash_after_your_move(from, to)


func _finish_encounter(winner: String) -> void:
	_say({"player": "You take the smith's king. He grunts, and goes back to his hammer.",
		"enemy": "The smith takes your king. He goes back to his hammer.",
		"timeout": "Your time is up. The forge goes cold."}.get(winner, "A draw. The smith wipes his brow."))

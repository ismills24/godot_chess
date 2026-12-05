extends "res://common/scene_kit.gd"
## The gutter: a night street in the menu alley's look, built only as far as the camera ever
## sees (docs/PERFORMANCE.md, section 1). You sit in the road with the board on the wet cobbles;
## Sprat sits on the kerb across it with the pavement and a brick house front behind him: a door
## with a stone step, a window lit from inside, and a gas lamp at the kerb's edge throwing the
## light the game is played by. A candle stub in a tin by the board keeps the squares warm.
## World space: the board's centre is the origin, you are toward +Z, the kerb runs along x.
##
## Lights (one rig: docs/PERFORMANCE.md, section 3): the gas lamp is the key (a spot on the
## board, the only shadowed light) plus an unshadowed pool round its post for the pavement and
## whoever stands there, a cool moon fill from above, and the candle's small warm fill on the board.

const COBBLES := preload("res://menu/props/cobbles.jpg")
const COBBLE_NORMAL := preload("res://menu/props/cobbles_normal.jpg")
const STREET_COBBLES := preload("res://inn/street_cobbles.gdshader")
const Palette := preload("res://gutter/palette.gd")

## The kerb's road face, its depth and height; the house front's face behind the pavement.
const KERB_Z := -0.55
const KERB_DEPTH := 0.2
const KERB_HEIGHT := 0.15
const WALL_Z := -2.0
## Where Sprat sits: on the kerb top, his boots in the gutter.
const URCHIN_SEAT := Vector3(0.0, KERB_HEIGHT, KERB_Z - 0.1)
## The gas lamp's lantern, and the candle's flame.
const LANTERN_AT := Vector3(-0.85, 2.42, KERB_Z - 0.34)
const CANDLE_AT := Vector3(-0.37, 0.0, 0.08)
const FLAME_AT := CANDLE_AT + Vector3(0, 0.085, 0)
## The pavement the passerby walks along (his feet's height and line), and where he stops,
## just behind Sprat's right shoulder to look at the game.
const WALK_Y := KERB_HEIGHT
const WALK_Z := -1.3
const WALK_FROM_X := -3.2
const WALK_TO_X := 3.4
const STOP_X := -0.6

var _candle: OmniLight3D
var _flicker: Tween


func build() -> void:
	var paving := _animated_material(STREET_COBBLES)
	paving.set_shader_parameter("cobbles", COBBLES)
	paving.set_shader_parameter("relief", COBBLE_NORMAL)
	paving.set_shader_parameter("fire_at", FLAME_AT)
	paving.set_shader_parameter("backlight_at", Vector3(3.0, 3.0, -4.0))
	paving.set_shader_parameter("lantern_at", LANTERN_AT)
	paving.set_shader_parameter("lantern_strength", 1.6)
	# The road, from under the kerb to behind your back.
	var road := PlaneMesh.new()
	road.size = Vector2(6.4, 3.2)
	_no_shadow(_mesh(self, road, paving, Vector3(0, 0, KERB_Z + 1.5)))
	# The pavement behind the kerb, cobbled too, up to the house front.
	var pavement_depth := KERB_Z - KERB_DEPTH - WALL_Z
	_no_shadow(_mesh(self, Palette.box(Vector3(6.4, KERB_HEIGHT, pavement_depth)), paving,
		Vector3(0, KERB_HEIGHT * 0.5, WALL_Z + pavement_depth * 0.5)))
	var kerb_stone := Palette.paint(Color("4a4b48"), 0.82)
	_no_shadow(_mesh(self, Palette.box(Vector3(6.4, KERB_HEIGHT + 0.01, KERB_DEPTH)), kerb_stone,
		Vector3(0, (KERB_HEIGHT + 0.01) * 0.5, KERB_Z - KERB_DEPTH * 0.5)))

	# The house front: soot-dark brick, a door up a stone step, a window lit from within.
	var brick := _masonry(Color("8a6a5a"), 0.8, false)
	var wall := QuadMesh.new()
	wall.size = Vector2(6.8, 3.6)
	# Brick tiles per metre as on the inn's street and the menu alley's facades.
	brick.set_shader_parameter("tile_scale", wall.size * Vector2(0.267, 0.28))
	_no_shadow(_mesh(self, wall, brick, Vector3(0, 1.8, WALL_Z)))
	var timber := Palette.paint(Color("2a1d15"), 0.8)
	var door_x := 0.95
	_box(timber, Vector3(door_x, KERB_HEIGHT + 1.05, WALL_Z + 0.02), Vector3(0.92, 2.1, 0.06))
	for x: float in [-0.5, 0.5]:
		_box(timber, Vector3(door_x + x, KERB_HEIGHT + 1.1, WALL_Z + 0.04), Vector3(0.08, 2.2, 0.08))
	_box(timber, Vector3(door_x, KERB_HEIGHT + 2.22, WALL_Z + 0.04), Vector3(1.08, 0.1, 0.08))
	var step := Palette.paint(Color("5b5a55"), 0.85)
	_box(step, Vector3(door_x, KERB_HEIGHT + 0.06, WALL_Z + 0.2), Vector3(1.25, 0.12, 0.4))
	_box(Palette.paint(Color("a88440"), 0.35, 0.9), Vector3(door_x + 0.32, KERB_HEIGHT + 1.05, WALL_Z + 0.06), Vector3(0.05, 0.05, 0.04))
	var window_x := -1.45
	var pane := Palette.glow(Color("ffb366"), 1.3)
	_box(pane, Vector3(window_x, KERB_HEIGHT + 1.45, WALL_Z + 0.005), Vector3(0.95, 0.85, 0.02))
	for x: float in [-0.49, 0.0, 0.49]:
		_box(timber, Vector3(window_x + x, KERB_HEIGHT + 1.45, WALL_Z + 0.03), Vector3(0.05, 0.92, 0.05))
	for y: float in [-0.44, 0.0, 0.44]:
		_box(timber, Vector3(window_x, KERB_HEIGHT + 1.45 + y, WALL_Z + 0.03), Vector3(1.02, 0.05, 0.05))
	_box(step, Vector3(window_x, KERB_HEIGHT + 0.98, WALL_Z + 0.06), Vector3(1.1, 0.06, 0.14))

	# The gas lamp at the kerb's edge: an iron post and a glass lantern.
	var iron := Palette.paint(Color("232828"), 0.6, 0.4)
	var post := Vector3(LANTERN_AT.x, KERB_HEIGHT, LANTERN_AT.z)
	_box(iron, post + Vector3(0, 0.06, 0), Vector3(0.16, 0.12, 0.16))
	_box(iron, post + Vector3(0, 1.1, 0), Vector3(0.07, 2.1, 0.07))
	_box(iron, LANTERN_AT + Vector3(0, -0.22, 0), Vector3(0.2, 0.05, 0.2))
	_box(iron, LANTERN_AT + Vector3(0, 0.2, 0), Vector3(0.28, 0.06, 0.28))
	_box(iron, LANTERN_AT + Vector3(0, 0.27, 0), Vector3(0.14, 0.08, 0.14))
	for x: int in [-1, 1]:
		for z: int in [-1, 1]:
			_box(iron, LANTERN_AT + Vector3(x * 0.1, 0, z * 0.1), Vector3(0.025, 0.42, 0.025))
	_box(Palette.glow(Color("ffd9a0"), 2.4), LANTERN_AT, Vector3(0.18, 0.36, 0.18))

	# A candle stub stood in a tobacco tin by the board.
	_box(Palette.paint(Color("6b5a3c"), 0.45, 0.7), CANDLE_AT + Vector3(0, 0.012, 0), Vector3(0.075, 0.024, 0.05))
	_box(Palette.paint(Color("a89a78"), 0.7), CANDLE_AT + Vector3(0, 0.05, 0), Vector3(0.016, 0.055, 0.016))
	var flame := _mesh(self, _flame_mesh(), Palette.glow(Color("ffb24a"), 3.0), FLAME_AT + Vector3(0, -0.008, 0))
	flame.scale = Vector3(0.028, 0.045, 0.028)
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Rubbish in the gutter: a sodden handbill and a cabbage leaf.
	_box(Palette.paint(Color("8c8572"), 0.95), Vector3(0.75, 0.003, KERB_Z + 0.12), Vector3(0.16, 0.004, 0.11), Vector3(0, 0.5, 0))
	_box(Palette.paint(Color("4d5a32"), 0.9), Vector3(-0.95, 0.004, KERB_Z + 0.2), Vector3(0.1, 0.006, 0.07), Vector3(0, -0.3, 0.1))
	_flush_boxes()
	for child in get_children():
		if child is MultiMeshInstance3D:
			(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lights()


func set_reduced_motion(enabled: bool) -> void:
	super.set_reduced_motion(enabled)
	if _flicker:
		_flicker.kill()
		_flicker = null
	if not enabled and _candle:
		_start_flicker()


func _lights() -> void:
	var key := SpotLight3D.new()
	key.name = "GasLamp"
	key.light_color = Color("ffcf95")
	key.light_energy = 4.5
	key.spot_range = 5.0
	key.spot_angle = 34.0
	key.spot_attenuation = 1.1
	key.shadow_enabled = true
	key.shadow_blur = 1.5
	add_child(key)
	key.look_at_from_position(LANTERN_AT + Vector3(0, -0.1, 0), Vector3(0.05, 0, -0.2), Vector3.UP)
	var pool := OmniLight3D.new()
	pool.name = "LampPool"
	pool.light_color = Color("ffc88a")
	pool.light_energy = 1.1
	pool.omni_range = 2.8
	pool.omni_attenuation = 1.4
	pool.position = LANTERN_AT + Vector3(0, -0.15, -0.1)
	add_child(pool)
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color("8fb0cc")
	moon.light_energy = 0.32
	moon.rotation_degrees = Vector3(-55, 28, 0)
	add_child(moon)
	_candle = OmniLight3D.new()
	_candle.name = "Candle"
	_candle.light_color = Color("ffb366")
	_candle.light_energy = 0.55
	_candle.omni_range = 0.9
	_candle.omni_attenuation = 1.3
	_candle.position = FLAME_AT + Vector3(0, 0.02, 0)
	add_child(_candle)
	_start_flicker()


## The candle wavers: a looping tween on its light, not a per-frame script.
func _start_flicker() -> void:
	_flicker = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	for energy: float in [0.62, 0.5, 0.58, 0.47, 0.6, 0.53]:
		_flicker.tween_property(_candle, "light_energy", energy, 0.13 + energy * 0.2)


func _no_shadow(node: MeshInstance3D) -> MeshInstance3D:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

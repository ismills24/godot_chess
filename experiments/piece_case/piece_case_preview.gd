extends Node3D
## The piece case (assets/props/piece_case/piece_case.glb, tools/asset_harness/export_piece_case.py)
## on a table, its lid open, three-quarter view. Empty, or with `--filled` a random assortment of the
## HD wood pieces (the player's maple side, at the size inn/chess_set.gd stands them on a 6x6 board)
## lying in its ten compartments, exactly one of them the king. `--seed=N` picks another assortment, `--lid=<deg>`
## sets the lid (0 shut, -105 open). `--enemy=7,9,16` instead lays enemy armies of those sizes (dark pieces)
## in the cases cut to fit them (RogueChess.Runs.EnemyCase: two rows, the narrowest with a slot each), side by side.
## Stills (not headless; with --out it saves the window and quits):
##   Godot --path . --resolution 1600x900 res://experiments/piece_case/PieceCasePreview.tscn -- --out=<png> [--filled] [--seed=N] [--lid=deg] [--enemy=N,...]

const CASE := preload("res://assets/props/piece_case/piece_case.glb")
const WOOD_PIECE := preload("res://assets/pieces/wood_hd/wood_hd_piece.gd")
const CHESS_SET := preload("res://inn/chess_set.gd")
const PIECE_CASE := preload("res://common/piece_case.gd")
## The lid's open angle about its hinge (local X); 0 is shut.
const LID_OPEN := -105.0
## What fills the other nine slots, drawn at random: an army is mostly pawns.
const OTHERS := ["pawn", "pawn", "pawn", "pawn", "knight", "knight", "bishop", "bishop", "rook", "rook", "queen"]

var _out := ""
var _filled := false
var _seed := 7
var _lid := LID_OPEN
var _enemy: Array[int] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--filled":
			_filled = true
		elif arg.begins_with("--seed="):
			_seed = int(arg.substr(7))
		elif arg.begins_with("--lid="):
			_lid = float(arg.substr(6))
		elif arg.begins_with("--enemy="):
			for n in arg.substr(8).split(","):
				_enemy.append(int(n))
	_stage()
	if not _enemy.is_empty():
		_enemies()
		if _out != "":
			_capture.call_deferred()
		return
	var case := CASE.instantiate() as Node3D
	add_child(case)
	(case.get_node("Lid") as Node3D).rotation_degrees.x = _lid
	if _filled:
		_fill(case)
	if _out != "":
		_capture.call_deferred()


func _fill(case: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var king := rng.randi_range(0, 9)
	# A 6x6 board's square, and the wood pieces' scale on it (chess_set.gd's _piece).
	var square: float = CHESS_SET.FOOTPRINT / 6.0
	for index in 10:
		var marker := case.get_node("Slot_%d_%d" % [index % 5, index / 5]) as Node3D
		var kind: String = "king" if index == king else OTHERS[rng.randi_range(0, OTHERS.size() - 1)]
		var piece := WOOD_PIECE.new() as Node3D
		piece.set("piece_kind", kind)
		piece.set("style", "wood")
		# Lying in its compartment, head to the hinge, as piece_case.gd lays them.
		var symbol: String = {"pawn": "P", "rook": "R", "knight": "N", "bishop": "B", "queen": "Q", "king": "K"}[kind]
		piece.transform = PIECE_CASE.lying(symbol, marker.position, square / CHESS_SET.WOOD_SQUARE)
		case.add_child(piece)
		PIECE_CASE.unshadow(piece)


## Enemy armies of each size in `_enemy`, in their cases side by side, front to the camera.
func _enemies() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var square: float = CHESS_SET.FOOTPRINT / 6.0
	var widths: Array[float] = []
	for count in _enemy:
		var columns := clampi((count + 1) / 2, 2, 10)
		widths.append(columns * PIECE_CASE.COMPARTMENT + (columns - 1) * PIECE_CASE.DIVIDER + 2 * PIECE_CASE.WALL)
	var gap := 0.06
	var total := gap * (widths.size() - 1)
	for w in widths:
		total += w
	var x := -total * 0.5
	for index in _enemy.size():
		var count: int = _enemy[index]
		var columns := clampi((count + 1) / 2, 2, 10)
		var case := (load(PIECE_CASE.CASE_FOR_COLUMNS % columns) as PackedScene).instantiate() as Node3D
		add_child(case)
		PIECE_CASE.use_case_materials(case)
		case.position = Vector3(x + widths[index] * 0.5, 0, 0)
		x += widths[index] + gap
		(case.get_node("Lid") as Node3D).rotation_degrees.x = _lid
		var king := rng.randi_range(0, count - 1)
		for slot in mini(count, columns * 2):
			var marker := case.get_node("Slot_%d_%d" % [slot % columns, slot / columns]) as Node3D
			var kind: String = "king" if slot == king else OTHERS[rng.randi_range(0, OTHERS.size() - 1)]
			var piece := WOOD_PIECE.new() as Node3D
			piece.set("piece_kind", kind)
			piece.set("style", "wood")
			piece.set("dark_wood", true)
			var symbol: String = {"pawn": "p", "rook": "r", "knight": "n", "bishop": "b", "queen": "q", "king": "k"}[kind]
			piece.transform = PIECE_CASE.lying(symbol, marker.position, square / CHESS_SET.WOOD_SQUARE)
			case.add_child(piece)
			PIECE_CASE.unshadow(piece)
		var label := Label3D.new()
		label.text = "%d pieces: 2x%d case" % [count, columns]
		label.font_size = 64
		label.pixel_size = 0.0004
		label.outline_size = 12
		label.position = Vector3(0, 0.002, 0.2)
		label.rotation_degrees.x = -90
		case.add_child(label)
	var camera := get_viewport().get_camera_3d()
	var reach := maxf(total, 0.6)
	camera.position = Vector3(0, reach * 0.62, reach * 0.95)
	camera.look_at(Vector3(0, 0.03, 0.0))


func _stage() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("17120f")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("7a6c66")
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-52, 28, 0)
	key.light_color = Color("ffe2c0")
	key.light_energy = 1.15
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 3.0
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30, -140, 0)
	fill.light_color = Color("b8c6ff")
	fill.light_energy = 0.35
	add_child(fill)
	var table := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3, 3)
	table.mesh = plane
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color("3b2e26")
	cloth.roughness = 0.9
	table.material_override = cloth
	add_child(table)
	var camera := Camera3D.new()
	camera.fov = 32
	add_child(camera)
	camera.position = Vector3(0.36, 0.40, 0.58)
	camera.look_at(Vector3(0.0, 0.07, -0.04))
	camera.current = true


func _capture() -> void:
	for frame in 60:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_out.get_base_dir())
	get_viewport().get_texture().get_image().save_png(_out)
	get_tree().quit()

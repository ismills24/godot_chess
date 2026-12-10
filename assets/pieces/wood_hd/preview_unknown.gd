extends SceneTree
## Fog of war's unknown piece (wood_hd_piece.gd's piece_kind "unknown") on a board, seen from
## about the play camera's angle, next to standard pieces for scale. Run (not headless):
## Godot --path . --script res://assets/pieces/wood_hd/preview_unknown.gd -- <out.png> [mode] [style]
## mode: "plain" (maple and walnut unknown pieces between a pawn, knight, bishop and queen),
## "empowered" (the same with the empowered ones beside the plain ones) or "styles" (light,
## dark and dark empowered unknown pieces in each of the seven styles).

const HdPiece = preload("res://assets/pieces/wood_hd/wood_hd_piece.gd")
const STYLES = ["wood", "grain", "plastic", "cel", "marble", "metal", "porcelain"]
const SQUARE := 1.45


func _init() -> void:
	call_deferred("_capture")


func _capture() -> void:
	root.size = Vector2i(1600, 900)
	var args := OS.get_cmdline_user_args()
	var mode: String = args[1] if args.size() > 1 else "plain"
	var style: String = args[2] if args.size() > 2 else "wood"
	var stage := Node3D.new()
	root.add_child(stage)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("1e1a20")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("8a7f86")
	environment.environment.ambient_light_energy = 0.55
	environment.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	stage.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_color = Color("ffd9a8")
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	stage.add_child(sun)
	var columns := 7 if mode == "styles" else (6 if mode == "empowered" else 6)
	var rows := 3 if mode == "styles" else 2
	_board(stage, columns, rows)
	var placements: Array = []  # [column, row, kind, dark, empowered, style]
	match mode:
		"styles":
			for i in STYLES.size():
				placements.append([i, 0, "unknown", false, false, STYLES[i]])
				placements.append([i, 1, "unknown", true, false, STYLES[i]])
				placements.append([i, 2, "unknown", true, true, STYLES[i]])
		"empowered":
			placements = [[0, 0, "pawn", false, false, style], [1, 0, "unknown", false, false, style],
				[2, 0, "unknown", false, true, style], [3, 0, "unknown", true, true, style],
				[4, 0, "unknown", true, false, style], [5, 0, "bishop", true, false, style],
				[0, 1, "knight", true, false, style], [1, 1, "unknown", true, true, style],
				[2, 1, "queen", true, false, style], [3, 1, "unknown", true, false, style],
				[4, 1, "unknown", true, true, style], [5, 1, "rook", true, false, style]]
		_:
			placements = [[0, 0, "pawn", false, false, style], [1, 0, "unknown", false, false, style],
				[2, 0, "knight", false, false, style], [3, 0, "bishop", true, false, style],
				[4, 0, "unknown", true, false, style], [5, 0, "pawn", true, false, style],
				[0, 1, "rook", true, false, style], [1, 1, "unknown", true, false, style],
				[2, 1, "queen", true, false, style], [3, 1, "unknown", true, false, style],
				[4, 1, "king", true, false, style], [5, 1, "unknown", true, false, style]]
	for placement: Array in placements:
		var piece := HdPiece.new()
		piece.piece_kind = placement[2]
		piece.dark_wood = placement[3]
		piece.empowered = placement[4]
		piece.style = placement[5]
		piece.position = _square(placement[0], placement[1], columns)
		# As the board turns them: the knight faces across, the dark side faces the player.
		piece.rotation.y = deg_to_rad((90.0 if placement[2] == "knight" else 0.0) + (180.0 if placement[3] else 0.0))
		stage.add_child(piece)
	var camera := Camera3D.new()
	stage.add_child(camera)
	var middle := _square(columns - 1, rows - 1, columns) * 0.5 + _square(0, 0, columns) * 0.5
	camera.fov = 42
	var back := 9.6 if mode == "styles" else 8.4
	camera.position = middle + Vector3(0, back * 0.82, back * 0.78)
	camera.look_at(middle + Vector3(0, 0.6, 0))
	camera.current = true
	for frame in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var out := "user://unknown_preview.png"
	if not args.is_empty():
		out = args[0]
	root.get_texture().get_image().save_png(out)
	quit()


## Row 0 is nearest the camera.
func _square(column: int, row: int, columns: int) -> Vector3:
	return Vector3((column - (columns - 1) * 0.5) * SQUARE, 0, -row * SQUARE)


## Maple and walnut squares a little past the pieces, on a dark table.
func _board(stage: Node3D, columns: int, rows: int) -> void:
	var table := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	table.mesh = plane
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color("2b211c")
	table.material_override = cloth
	table.position.y = -0.02
	stage.add_child(table)
	var light := StandardMaterial3D.new()
	light.albedo_color = Color("a8875e")
	light.roughness = 0.6
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("4a3020")
	dark.roughness = 0.6
	var tile := PlaneMesh.new()
	tile.size = Vector2(SQUARE, SQUARE)
	for column in range(-1, columns + 1):
		for row in range(-1, rows + 1):
			var square := MeshInstance3D.new()
			square.mesh = tile
			square.material_override = light if (column + row) % 2 == 0 else dark
			square.position = _square(column, row, columns) + Vector3(0, -0.002, 0)
			stage.add_child(square)

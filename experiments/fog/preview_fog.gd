extends SceneTree
## Stills of the fog of war (common/vision_fog.gd) on the shared chess set: every square further
## than one square (Chebyshev) from a light piece is dark. Pure GDScript.
## Run (not headless):
##   Godot --path . --resolution 1600x900 --script res://experiments/fog/preview_fog.gd -- stage <out.png> [files] [ranks] [board_style] [nofog]
##     A set on a table under a warm lamp, from White's chair.
##   Godot --path . --resolution 1600x900 --script res://experiments/fog/preview_fog.gd -- scene <out.png> <scene.tscn> [board_style] [nofog]
##     A place's play view (seated, no intro), the fog laid on its board.
##   Godot --path . --script res://experiments/fog/preview_fog.gd -- sheet <out.png> <columns> <in.png>...
##     The given stills side by side in a grid, each at half size.

const ChessSet := preload("res://inn/chess_set.gd")
const PLACEMENTS := {
	6: "r1qkbr/pp1ppp/2n3/2pP2/PP2PP/RNQKBR",
	8: "r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP1B1PPP/R2QKB1R",
	10: "r3k4r/pppp2pppp/55/4pp4/55/3P6/55/2N4P2/PPP1PPPP1P/R2QKB3R",
}


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	match args[0]:
		"stage":
			await _stage(args)
		"scene":
			await _scene(args)
		"sheet":
			_sheet(args)
	quit()


func _stage(args: PackedStringArray) -> void:
	root.size = Vector2i(1600, 900)
	var files := int(args[2]) if args.size() > 2 else 8
	var ranks := int(args[3]) if args.size() > 3 else files
	if args.size() > 4 and args[4] != "":
		ChessSet.board_style = args[4]
	var stage := Node3D.new()
	root.add_child(stage)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("1c1418")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("6a5a66")
	environment.environment.ambient_light_energy = 0.5
	environment.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	stage.add_child(environment)
	var table := MeshInstance3D.new()
	var top := PlaneMesh.new()
	top.size = Vector2(3, 3)
	table.mesh = top
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("5a2e1c")
	wood.roughness = 0.7
	table.material_override = wood
	stage.add_child(table)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(-0.4, 0.5, 0.25)
	lamp.light_color = Color("ffc890")
	lamp.light_energy = 1.6
	lamp.omni_range = 2.0
	lamp.shadow_enabled = true
	stage.add_child(lamp)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-60, 150, 0)
	fill.light_color = Color("a8b8ff")
	fill.light_energy = 0.25
	stage.add_child(fill)
	var board := ChessSet.new()
	board.configure(files, ranks)
	stage.add_child(board)
	var placement: String = PLACEMENTS.get(files, "") if files == ranks else ""
	board.build(placement)
	var camera := Camera3D.new()
	camera.near = 0.01
	stage.add_child(camera)
	camera.current = true
	camera.position = Vector3(0, 0.5, 0.36)
	camera.look_at(Vector3(0, 0, -0.02))
	camera.fov = 40.0
	if not args.has("nofog"):
		_fog(board)
	await _save(args[1])


func _scene(args: PackedStringArray) -> void:
	root.size = Vector2i(1600, 900)
	if args.size() > 3 and args[3] != "":
		ChessSet.board_style = args[3]
	var scene: Node = load(args[2]).instantiate()
	scene.set("skip_intro", true)
	root.add_child(scene)
	while scene.get("_playing") == false:
		await process_frame
	while scene.get("_tossing") == true:
		await process_frame
	for frame in 60:
		await process_frame
	if not args.has("nofog"):
		_fog(scene.get("_board"))
	await _save(args[1])


## Lays the fog on `board` the way the game does (chess_set.gd show_vision, drawn through the
## board's own shader), darkening every square more than one square from a light piece.
func _fog(board: Node3D) -> void:
	var seen := {}
	for child in board.get_children():
		if not (child is Node3D and child.has_meta("symbol")):
			continue
		var symbol := String(child.get_meta("symbol"))
		if symbol != symbol.to_upper():
			continue
		var at: Vector2i = board.square_at((child as Node3D).position)
		if at.x >= 0:
			seen[at] = true
	var points := {}
	for rank in board.ranks:
		for file in board.files:
			var lit := false
			for eye: Vector2i in seen:
				if maxi(absi(eye.x - file), absi(eye.y - rank)) <= 1:
					lit = true
					break
			if not lit:
				var index: int = rank * board.files + file
				points[index] = board.square_point(index)
	board.show_vision(points.keys(), false)
	print("fog: %d dark squares of %d" % [points.size(), board.files * board.ranks])


func _save(path: String) -> void:
	for frame in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	# The window's alpha is not shown on screen, but the see-through fog leaves it below 1: drop it.
	var image := root.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	image.save_png(path)


func _sheet(args: PackedStringArray) -> void:
	var columns := int(args[2])
	var images: Array[Image] = []
	for i in range(3, args.size()):
		var image := Image.load_from_file(args[i])
		image.convert(Image.FORMAT_RGB8)
		image.resize(image.get_width() / 2, image.get_height() / 2, Image.INTERPOLATE_LANCZOS)
		images.append(image)
	var w := images[0].get_width()
	var h := images[0].get_height()
	var rows := ceili(images.size() / float(columns))
	var sheet := Image.create_empty(w * columns, h * rows, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.08, 0.07, 0.08))
	for i in images.size():
		sheet.blit_rect(images[i], Rect2i(0, 0, w, h), Vector2i((i % columns) * w, (i / columns) * h))
	sheet.save_png(args[1])

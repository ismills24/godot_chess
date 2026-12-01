extends SceneTree
## The fat (Bouncer) build of every piece: maple in front, walnut behind, and the slim set at
## the back for comparison. Run (not headless):
## Godot --path . --script res://assets/pieces/wood_hd/preview_fat.gd -- <out.png> [style]

const HdPiece = preload("res://assets/pieces/wood_hd/wood_hd_piece.gd")
const KINDS = ["pawn", "knight", "bishop", "rook", "queen", "king"]


func _init() -> void:
	call_deferred("_capture")


func _capture() -> void:
	root.size = Vector2i(1600, 900)
	var args := OS.get_cmdline_user_args()
	var stage := Node3D.new()
	root.add_child(stage)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("2a2430")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("8a8090")
	environment.environment.ambient_light_energy = 0.6
	stage.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -35, 0)
	sun.light_color = Color("ffd9a8")
	sun.shadow_enabled = true
	stage.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(14, 10)
	floor_mesh.mesh = plane
	var felt := StandardMaterial3D.new()
	felt.albedo_color = Color("3b2f2a")
	floor_mesh.material_override = felt
	stage.add_child(floor_mesh)
	for row in 3:
		for i in KINDS.size():
			var piece := HdPiece.new()
			piece.piece_kind = KINDS[i]
			piece.dark_wood = row == 1
			piece.fat = row < 2
			if args.size() > 1:
				piece.style = args[1]
			piece.position = Vector3((i - 2.5) * 1.5, 0, -row * 1.7)
			piece.rotation.y = deg_to_rad(90.0 if KINDS[i] == "knight" else 0.0) - 0.5
			stage.add_child(piece)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.position = Vector3(0, 3.6, 6.2)
	camera.look_at(Vector3(0, 0.6, -1.4))
	camera.fov = 52
	camera.current = true
	for frame in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var out := "user://fat_preview.png"
	if not args.is_empty():
		out = args[0]
	root.get_texture().get_image().save_png(out)
	quit()

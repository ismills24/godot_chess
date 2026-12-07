extends SceneTree
## Debug still: the rooftop from the seated camera position, but with a narrow lens aimed at a
## point, to inspect distant city detail. Optionally without the finish filter or fog.
## Run (not headless): <godot> --path . --resolution 1600x900 --script res://experiments/chimney_corner/capture_detail.gd -- <out.png> <x> <y> <z> <fov> [raw|cooked] [from x y z]

func _init() -> void:
	call_deferred("_go")

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	root.size = Vector2i(1600, 900)
	var scene: Node = load("res://experiments/chimney_corner/ChimneyCorner.tscn").instantiate()
	scene.set("skip_intro", true)
	root.add_child(scene)
	while scene.get("_playing") == false:
		await process_frame
	for frame in 30:
		await process_frame
	var camera: Camera3D = scene.get_node("Stage/Camera")
	if args.size() > 6:
		camera.global_position = Vector3(float(args[6]), float(args[7]), float(args[8]))
	camera.look_at(Vector3(float(args[1]), float(args[2]), float(args[3])))
	camera.fov = float(args[4])
	scene.set("_base_fov", camera.fov)
	if args.size() > 5 and args[5] == "raw":
		(scene.get_node("Display").material as ShaderMaterial).set_shader_parameter("enabled", false)
	for frame in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	quit()

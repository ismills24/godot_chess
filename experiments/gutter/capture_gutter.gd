extends SceneTree
## Stills of the gutter (gutter/Gutter.tscn) from each of its shots, in the order play shows them:
## the gentleman mid-toss and the coin down on the board (the opening toss, before the first
## move), the play view, and seated looking at Sprat.
## Run (not headless): Godot --path . --resolution 1600x900 --script res://experiments/gutter/capture_gutter.gd -- <out dir>


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://gutter"
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1600, 900)
	var scene: Node = load("res://gutter/Gutter.tscn").instantiate()
	scene.set("skip_intro", true)
	root.add_child(scene)
	while scene.get("_playing") == false:
		await process_frame
	var passerby: Node = scene.get("_passerby")
	var coin: Node3D = scene.get("_coin")
	await passerby.flicked
	await create_timer(0.12).timeout
	await _save(out + "/toss.png")
	await coin.settled
	await create_timer(0.3).timeout
	await _save(out + "/coin.png")
	while scene.get("_tossing") == true:
		await process_frame
	for frame in 30:
		await process_frame
	await _save(out + "/play.png")
	var camera: Camera3D = scene.get("_camera")
	camera.transform = scene._shot(scene.SEATED_FROM, scene.SEATED_AT)
	scene._set_zoom(1.0)
	for frame in 10:
		await process_frame
	await _save(out + "/seated.png")
	quit()


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)

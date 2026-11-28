extends SceneTree
## A PNG still of any scene: instances it, lets it settle for a number of frames and saves the window.
## For asset previews, menus and other scenes without their own capture script (CLAUDE.md, section Demos).
## Run (not headless): Godot --path . --resolution 1600x900 --script res://tools/demos/capture_scene.gd -- <scene.tscn> <out.png> [frames=90]


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <scene.tscn> <out.png> [frames]")
		quit(1)
		return
	root.size = Vector2i(1600, 900)
	root.add_child(load(args[0]).instantiate())
	var frames := int(args[2]) if args.size() > 2 else 90
	for frame in frames:
		await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(args[1].get_base_dir())
	root.get_texture().get_image().save_png(args[1])
	quit()

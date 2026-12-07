extends SceneTree
## Deterministic presentation-time frames; no changes to RunSession or gameplay time.
func _init() -> void:
	call_deferred("_go")

func _go() -> void:
	root.size = Vector2i(1600, 900)
	var scene = load("res://experiments/chimney_corner/ChimneyCorner.tscn").instantiate()
	root.add_child(scene)
	while not scene._playing:
		await process_frame
	scene.set_process(false)
	scene._inspect.set_process(false)
	var camera: Transform3D = scene._camera.transform
	var directory := "res://artifacts/asset_harness/roof_smoke_frames"
	DirAccess.make_dir_recursive_absolute(directory)
	var first: Image
	var last: Image
	for frame in 60:
		# One deterministic presentation step: fog, smoke and the lantern's flicker.
		scene._elapsed = frame * 0.1
		scene._process(0.0)
		await process_frame
		await RenderingServer.frame_post_draw
		last = root.get_texture().get_image()
		last.save_png(directory + "/%04d.png" % frame)
		if frame == 0:
			first = last
	assert(camera == scene._camera.transform)
	var changed := 0
	# Only sky around far-stack plumes: excludes gameplay, the new roof and low fog.
	for y in range(8, 180, 3):
		for x in range(900, 1590, 3):
			if (first.get_pixel(x, y) - last.get_pixel(x, y)).v > 0.012:
				changed += 1
	assert(changed > 50, "Smoke pixels did not animate")
	print("PASS: plume animation changes ", changed, " sampled sky pixels; camera unchanged")
	quit()

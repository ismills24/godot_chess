extends SceneTree
## Deterministic presentation-time frames of the rooftop's living lights, from the seated eye.
##   flame:   the lantern close up, starting just before the strongest draught in the first two
##            minutes, so the clip shows breathing, a gutter and the recovery.
##   windows: the city past the parapet through a longer lens: firelit and gas-lit windows,
##            people crossing in front of lamps, rooms going dark.
## Frames are 0.1 s apart: play them at 10 fps for real time. Asserts the lit pixels actually
## change, then writes PNG frames for tools/demos/make_gif.py.
## Run (not headless): <godot> --path . --resolution 1600x900 --script res://experiments/chimney_corner/capture_lights.gd -- <flame|windows> <out_dir>

func _init() -> void:
	call_deferred("_go")

func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var shot: String = args[0]
	var directory: String = args[1]
	root.size = Vector2i(1600, 900)
	var scene = load("res://experiments/chimney_corner/ChimneyCorner.tscn").instantiate()
	scene.set("skip_intro", true)
	root.add_child(scene)
	while not scene._playing:
		await process_frame
	scene.set_process(false)
	scene._inspect.set_process(false)
	var camera: Camera3D = scene._camera
	var start := 0.0
	var step := 0.1
	var frames := 60
	var probe: Rect2i
	if shot == "flame":
		var worst := 0.0
		for i in 1200:
			var draught: float = scene._noise.get_noise_1d(i * 0.1 * 0.12 + 200.0)
			if draught > worst:
				worst = draught
				start = maxf(0.0, i * 0.1 - 3.0)
		frames = 90
		camera.look_at(Vector3(-0.46, 0.15, 0.045))
		camera.fov = 16.0
		probe = Rect2i(700, 300, 200, 300)
	else:
		step = 0.1
		frames = 100
		camera.look_at(Vector3(7.0, -7.5, -32.0))
		camera.fov = 26.0
		probe = Rect2i(0, 0, 1600, 900)
	scene.set("_base_fov", camera.fov)
	DirAccess.make_dir_recursive_absolute(directory)
	for old in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(old))
	var images: Array[Image] = []
	for frame in frames:
		scene._elapsed = start + frame * step
		scene._process(0.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.save_png(directory.path_join("%04d.png" % frame))
		if frame % 10 == 0:
			images.append(image)
	# The lights must move: count probe pixels whose value changes across the sampled frames.
	var changed := 0
	for y in range(probe.position.y, probe.end.y, 4):
		for x in range(probe.position.x, probe.end.x, 4):
			var low := 1.0
			var high := 0.0
			for image in images:
				var v := image.get_pixel(x, y).v
				low = minf(low, v)
				high = maxf(high, v)
			if high - low > 0.04:
				changed += 1
	assert(changed > 40, "Lights did not animate")
	print("PASS: %s lights change %d sampled pixels from t=%.1f" % [shot, changed, start])
	quit()

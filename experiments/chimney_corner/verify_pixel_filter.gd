extends SceneTree
## Compare final pixels with the filter toggled, with presentation motion frozen.
var scene
var finish: ShaderMaterial

func _init() -> void:
	call_deferred("_go")

func _frame(enabled: bool) -> Image:
	finish.set_shader_parameter("enabled", enabled)
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _check_pose(label: String) -> bool:
	var before := await _frame(false)
	var after := await _frame(true)
	var mask: Image = scene._sharp_mask.viewport.get_texture().get_image()
	var sharp_pixels := 0
	var changed_sharp := 0
	var changed_scenery := 0
	for y in range(160, root.size.y - 80, 3):
		for x in range(20, root.size.x - 20, 3):
			var a := before.get_pixel(x, y)
			var b := after.get_pixel(x, y)
			var difference := maxf(absf(a.r-b.r), maxf(absf(a.g-b.g), absf(a.b-b.b)))
			# Window stretch can make the stage/mask larger than the final window capture.
			var mx := clampi(int(x * float(mask.get_width()) / after.get_width()), 0, mask.get_width() - 1)
			var my := clampi(int(y * float(mask.get_height()) / after.get_height()), 0, mask.get_height() - 1)
			if mask.get_pixel(mx, my).r > 0.9:
				sharp_pixels += 1
				if difference > 0.005:
					changed_sharp += 1
			elif difference > 0.01:
				changed_scenery += 1
	after.save_png("res://experiments/chimney_corner/pixel_" + label + ".png")
	mask.save_png("res://experiments/chimney_corner/pixel_mask_" + label + ".png")
	if sharp_pixels <= 1000 or changed_sharp != 0 or changed_scenery <= 1000:
		push_error("FAIL %s: sharp=%d changed_sharp=%d changed_scenery=%d" % [label, sharp_pixels, changed_sharp, changed_scenery])
		return false
	if label == "play":
		before.save_png("res://experiments/chimney_corner/pixel_disabled.png")
		mask.save_png("res://experiments/chimney_corner/pixel_mask.png")
	print("PASS ", label, ": ", sharp_pixels, " sharp samples unchanged; ", changed_scenery, " scenery samples filtered")
	return true

func _go() -> void:
	create_timer(60).timeout.connect(func() -> void: quit(1))
	root.size = Vector2i(1600, 900)
	scene = load("res://experiments/chimney_corner/ChimneyCorner.tscn").instantiate()
	root.add_child(scene)
	while not scene._playing:
		await process_frame
	scene.set_process(false)
	scene._inspect._clear_hint()
	scene._inspect.set_process(false)
	finish = scene.get_node("Display").material
	assert(scene._stage.size == root.size)
	assert(scene._sharp_mask.viewport.disable_3d)
	var camera: Transform3D = scene._camera.transform
	if not await _check_pose("play"):
		quit(1)
		return
	scene._inspect.begin()
	await create_timer(0.8).timeout
	scene._inspect.drag(Vector2(450, 90))
	if not await _check_pose("inspect"):
		quit(1)
		return
	assert(scene._camera.transform == camera)
	scene._inspect.release()
	await create_timer(0.7).timeout
	for size in [Vector2i(900, 1200), Vector2i(2100, 900)]:
		root.size = size
		if not await _check_pose("aspect_%d" % size.x):
			quit(1)
			return
		assert(scene._sharp_mask.viewport.size == scene._stage.size)
	root.size = Vector2i(1600, 900)
	for frame in 3:
		await process_frame
	# A real move/AI reply can add/remove/reparent piece meshes; the mask must follow.
	for square in scene._match.Width * scene._match.Height:
		if scene._match.IsMine(square):
			var targets = scene._match.Targets(square)
			if not targets.is_empty():
				scene._match.TryMove(square, targets[0])
				break
	while scene._match.Ply < 2 or not scene._match.IsPlayerTurn():
		await process_frame
	await create_timer(0.7).timeout
	if not await _check_pose("after_move"):
		quit(1)
		return
	quit()

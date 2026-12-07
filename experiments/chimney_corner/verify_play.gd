extends SceneTree
## Real shared controls, camera-envelope coverage and ordinary move/undo smoke test.

func _init() -> void:
	call_deferred("_go")

func _go() -> void:
	create_timer(45).timeout.connect(func() -> void: quit(1))
	root.size = Vector2i(1600, 900)
	var scene = load("res://experiments/chimney_corner/ChimneyCorner.tscn").instantiate()
	root.add_child(scene)
	while not scene._playing:
		await process_frame
	var camera: Transform3D = scene._camera.transform
	var home: Transform3D = scene._board.transform
	var focus = scene._inspect
	focus.begin()
	await create_timer(0.8).timeout
	focus.drag(Vector2(500, 100))
	assert(scene._camera.transform == camera)
	assert(focus.busy and focus.held)
	var point: Vector3 = scene._board.to_global(scene._board.square_point(15))
	assert(scene._square_under(scene._camera.unproject_position(point)) == 15)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://experiments/chimney_corner/inspect.png")
	focus.release()
	await create_timer(0.6).timeout
	assert(scene._board.transform.is_equal_approx(home))
	assert(not focus.busy)
	for size in [Vector2i(1600, 900), Vector2i(900, 1200), Vector2i(2100, 900)]:
		root.size = size
		for frame in 4:
			await process_frame
		for zoom in [0.8, 1.0, 1.2]:
			scene._set_zoom(zoom)
			var plate: MeshInstance3D = scene.get_node("Stage/World/City")
			for spec in scene.PLUMES:
				var plume: MeshInstance3D = scene.get_node("Stage/World/" + spec[0])
				var uv: Vector2 = spec[1]
				var stack := plate.to_global(Vector3((uv.x - 0.5) * 12, (0.5 - uv.y) * 6.75, 0))
				var source := plume.to_global(Vector3(-0.35, -0.48, 0))
				assert(scene._camera.unproject_position(stack).distance_to(scene._camera.unproject_position(source)) < 1.0,
					"Smoke detached from its chimney")
			for layer_name in ["City"]:
				var city: MeshInstance3D = scene.get_node("Stage/World/" + layer_name)
				assert(is_equal_approx(city.scale.x, city.scale.y), "Backdrop artwork stretched")
				# The plate keeps its world placement while the seat looks further down, so below
				# mid-frame the view passes under (and, keystoned, beside) its lower edge: there the
				# parapet and the board fill the frame. Sky can show only in the upper half, so the
				# top corners and the mid-height sides must land on the artwork.
				for corner in [Vector2.ZERO, Vector2(size.x, 0), Vector2(0, size.y * 0.5), Vector2(size.x, size.y * 0.5)]:
					var origin: Vector3 = scene._camera.project_ray_origin(corner)
					var direction: Vector3 = scene._camera.project_ray_normal(corner)
					var plane := Plane(city.global_basis.z.normalized(), city.global_position)
					var hit = plane.intersects_ray(origin, direction)
					assert(hit != null)
					var local: Vector3 = city.to_local(hit)
					assert(absf(local.x) <= 6 and absf(local.y) <= 3.375, "Backdrop edge visible")
	scene._set_zoom(1.0)
	root.size = Vector2i(1600, 900)
	for square in scene._match.Width * scene._match.Height:
		if scene._match.IsMine(square):
			var targets = scene._match.Targets(square)
			if not targets.is_empty():
				scene._match.TryMove(square, targets[0])
				break
	while scene._match.Ply < 2 or not scene._match.IsPlayerTurn():
		await process_frame
	assert(scene._match.CanUndo())
	scene._undo_button.pressed.emit()
	while scene._match.Ply != 0 or not scene._match.IsPlayerTurn():
		await process_frame
	assert(scene._match.Ply == 0)
	assert(scene._mist_materials[0].get_shader_parameter("elapsed") > 0)
	print("PASS: rooftop inspect, picking, backdrop coverage at three aspects, move/AI, HUD undo, animated fog")
	quit()


extends SceneTree
## Asset evidence using the real rooftop material and light rig.
func _init() -> void:
	call_deferred("_go")

func _go() -> void:
	root.size = Vector2i(1000, 1000)
	var scene = load("res://experiments/chimney_corner/ChimneyCorner.tscn").instantiate()
	root.add_child(scene)
	while not scene._playing:
		await process_frame
	for spec in [["oil", Vector3(-0.405, 0.27, 0.61), Vector3(-0.405, 0.18, -0.035), 36.0],
		["chimney", Vector3(-0.15, 0.65, 1.25), Vector3(-0.65, 0.40, -0.24), 49.0],
		["roof", Vector3(0.5, 0.85, 0.55), Vector3(-0.43, 0.12, -1.3), 43.0]]:
		scene._camera.transform = scene._shot(spec[1], spec[2])
		scene._camera.fov = spec[3]
		scene._fit_backdrop()
		for frame in 15:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://experiments/chimney_corner/props/" + spec[0] + "_ingame.png")
	quit()

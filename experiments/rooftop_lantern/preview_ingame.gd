extends SceneTree
## Temporary in-engine prop review. Does not modify the playable inn scene.
var output := "res://experiments/rooftop_lantern"
var textured_98k := "--textured-98k" in OS.get_cmdline_user_args()
var calibrated := "--calibrated" in OS.get_cmdline_user_args()
func _init() -> void:
	call_deferred("_go")
func capture(name: String) -> void:
	for frame in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var prefix := "textured_98k_" if textured_98k else ""
	if calibrated: prefix += "calibrated_"
	root.get_texture().get_image().save_png(output.path_join(prefix + name + ".png"))
func _go() -> void:
	Engine.max_fps = 30
	root.size = Vector2i(1600,900)
	var scene: Node = load("res://inn/Inn.tscn").instantiate()
	scene.set("skip_intro",true)
	root.add_child(scene)
	while not scene.get("_playing"):
		await process_frame
	Engine.max_fps = 30
	for frame in 30:
		await process_frame
	var stage: SubViewport = scene.get_node("Stage")
	var camera: Camera3D = stage.get_node("Camera")
	var original_camera := camera.transform
	var original_fov := camera.fov
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var asset := "lantern_98k_textured.glb" if textured_98k else "lantern.glb"
	assert(document.append_from_file(output.path_join(asset),state) == OK)
	var lantern: Node3D = document.generate_scene(state)
	if calibrated:
		for node in lantern.find_children("*", "MeshInstance3D", true, false):
			for surface in node.mesh.get_surface_count():
				var material: StandardMaterial3D = node.get_active_material(surface).duplicate()
				material.metallic = 0.45
				node.set_surface_override_material(surface,material)
	stage.add_child(lantern)
	var board: Node3D = scene.get("_board")
	lantern.position = board.position + Vector3(0.06,0,0.49)
	lantern.rotation.y = PI * 0.25
	lantern.scale = Vector3.ONE * 0.60
	if textured_98k:
		# The retained source is unit-height and centered on Y=0, unlike the old prop.
		lantern.scale = Vector3.ONE * 0.30
		lantern.position.y += 0.15
	# Wider context shot so the prop beside the board is visible.
	camera.fov = 58.0
	await capture("ingame_inn")
	var display: ColorRect = scene.get_node("Display")
	var original_display_material := display.material
	var pixel := ShaderMaterial.new()
	pixel.shader = load("res://menu/pixel_finish.gdshader")
	pixel.set_shader_parameter("stage_texture",stage.get_texture())
	pixel.set_shader_parameter("vignette",0.48)
	pixel.set_shader_parameter("shadow_tint",Vector3(0.012,0.026,0.032))
	pixel.set_shader_parameter("highlight_tint",Vector3(1.03,0.98,0.92))
	display.material = pixel
	await capture("ingame_pixel")
	# Detail shot uses the same scene, lighting and native-resolution pixel finish.
	var target: Vector3 = lantern.position + Vector3(0,0 if textured_98k else 0.15,0)
	camera.position = target + Vector3(-0.65,0.37,0.38)
	camera.look_at(target)
	camera.fov = 38.0
	await capture("ingame_detail")
	if textured_98k:
		camera.position = target + Vector3(-0.32,0.22,-0.60)
		camera.look_at(target)
		camera.fov = 34.0
		await capture("ingame_lit_detail")
		display.material = original_display_material
		await capture("ingame_detail_scenegrade")
	print("LANTERN_PREVIEW_COMPLETE")
	quit()


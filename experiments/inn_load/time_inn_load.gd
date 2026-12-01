extends SceneTree
## Times where entering the inn spends its time: loading the scene, building it (_ready up to the
## warm-up), and each frame of the shader warm-up, printing every frame slower than 50 ms with
## what was let in. Run (not headless): Godot --path . --resolution 1600x900 --script res://experiments/inn_load/time_inn_load.gd

const SLOW_US := 50000

var _last := 0
var _scene: Node
var _start := 0


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	root.size = Vector2i(1600, 900)
	_start = Time.get_ticks_usec()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shadow-quality="):
			# What the soft shadow filter costs in compile time (project.godot has 3, ultra).
			var quality := int(argument.get_slice("=", 1))
			RenderingServer.positional_soft_shadow_filter_set_quality(quality)
			RenderingServer.directional_soft_shadow_filter_set_quality(quality)
	if "--offscreen" in OS.get_cmdline_user_args():
		# Leave out everything never on screen from the stool or the board view.
		var warmup = load("res://common/shader_warmup.gd")
		var views: Array[Transform3D] = [load("res://inn/inn.gd")._lean_shot()]
		warmup.measure_views = views
	var packed: PackedScene = load("res://inn/Inn.tscn")
	_mark("load Inn.tscn")
	_scene = packed.instantiate()
	_mark("instantiate")
	root.add_child(_scene)
	_mark("add_child (_ready: build world, bartender, match, until warm-up starts)")
	var frames := 0
	var slow_total := 0
	while _scene.get("_cover") != null and is_instance_valid(_scene.get("_cover")):
		await process_frame
		frames += 1
		var now := Time.get_ticks_usec()
		var took := now - _last
		if took > SLOW_US:
			slow_total += took
			print("  frame %d: %d ms (bar %.2f)" % [frames, took / 1000, _bar()])
		_last = now
	print("warm-up: %d frames, %d ms in slow frames" % [frames, slow_total / 1000])
	print("TOTAL until cover gone: %d ms" % ((Time.get_ticks_usec() - _start) / 1000))
	var warmup = load("res://common/shader_warmup.gd")
	print("meshes: %d, hidden as never on screen: %d" % [_scene.find_children("*", "GeometryInstance3D", true, false).size(), warmup.measure_hidden])
	if "--still" in OS.get_cmdline_user_args():
		for i in 30:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[-1])
	if "--twice" in OS.get_cmdline_user_args():
		# A second visit in the same session: free it and enter again.
		_scene.queue_free()
		await process_frame
		_start = Time.get_ticks_usec()
		_last = _start
		_scene = packed.instantiate()
		root.add_child(_scene)
		var again := 0
		while _scene.get("_cover") != null and is_instance_valid(_scene.get("_cover")):
			await process_frame
			var now := Time.get_ticks_usec()
			if now - _last > SLOW_US:
				again += now - _last
			_last = now
		print("SECOND VISIT until cover gone: %d ms (%d ms in slow frames)" % [(Time.get_ticks_usec() - _start) / 1000, again / 1000])
	quit()


func _bar() -> float:
	var bar = _scene.get("_cover_bar")
	return bar.value if bar else -1.0


func _mark(what: String) -> void:
	var now := Time.get_ticks_usec()
	print("%s: %d ms" % [what, (now - (_last if _last else _start)) / 1000])
	_last = now

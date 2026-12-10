extends SceneTree
## Headless check of the forge's opening: it starts on your seat looking at the smith with the
## painted courtyard behind him, he looks up at you, then the camera ends on the play shot, and the
## anvil is sized the same as when the opening is skipped.
## Run with a window (the warm-up waits on drawn frames, so headless never starts play):
## <godot> --path . --resolution 1600x900 --script res://experiments/forge/check_forge_intro.gd
## Prints FORGE INTRO OK and exits 0, or prints each failure and exits 1.

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	root.size = Vector2i(1600, 900)
	var skipped := await _anvil_scale_when_playing(true)
	var scene: Node = load("res://experiments/forge/Forge.tscn").instantiate()
	scene.set("skip_intro", false)
	root.add_child(scene)
	for frame in 3:
		await process_frame
	var camera := scene.get_node("Stage/Camera") as Camera3D
	var plate := scene.get_node("Stage/World/Backdrop") as Node3D
	var smith: Node3D = scene.get("_smith")
	_expect(camera.is_position_in_frustum(plate.global_position), "opening: the painted plate is not in view")
	_expect(smith != null and camera.is_position_in_frustum(smith.head_position()), "opening: the smith's face is not in view")
	_expect(_painted(scene) > 0.99, "opening: the floor is not the painting (painted %.2f)" % _painted(scene))
	var looked := false
	var deadline := Time.get_ticks_msec() + 60000
	while scene.get("_playing") == false and Time.get_ticks_msec() < deadline:
		if smith and float(smith.get("_look")) > 0.5:
			looked = true
		await process_frame
	_expect(scene.get("_playing") == true, "the opening never handed over to play")
	_expect(looked, "the smith never looked up at you")
	if scene.has_method("_play_shot"):
		var play: Transform3D = scene.call("_play_shot")
		_expect(camera.transform.origin.distance_to(play.origin) < 0.01, "play did not start on the play shot")
	else:
		_failures.append("the forge has no _play_shot()")
	_expect(absf(_painted(scene)) < 0.01, "play: the floor is not lit cobbles (painted %.2f)" % _painted(scene))
	var anvil := (scene.get_node("Stage/World/Anvil") as Node3D).scale.x
	_expect(absf(anvil - skipped) < 0.001, "anvil scale %.3f after the opening, %.3f without it" % [anvil, skipped])
	if _failures.is_empty():
		print("FORGE INTRO OK")
		quit(0)
	else:
		for failure in _failures:
			printerr("FAIL: ", failure)
		quit(1)


func _anvil_scale_when_playing(skip: bool) -> float:
	var scene: Node = load("res://experiments/forge/Forge.tscn").instantiate()
	scene.set("skip_intro", skip)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while scene.get("_playing") == false and Time.get_ticks_msec() < deadline:
		await process_frame
	for frame in 3:
		await process_frame
	var scale := (scene.get_node("Stage/World/Anvil") as Node3D).scale.x
	scene.queue_free()
	await process_frame
	return scale


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


## How much of the floor is the projected painting (1) rather than lit cobbles (0).
func _painted(scene: Node) -> float:
	var floor := scene.get_node("Stage/World/Floor") as MeshInstance3D
	var material := floor.get_active_material(0) as ShaderMaterial
	if material == null:
		return -1.0
	return float(material.get_shader_parameter("painted"))

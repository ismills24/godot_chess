extends SceneTree
## Headless check of the smith in the forge at several window shapes: the anvil resizes with the
## view's width, and he must stay sat up over it, his eyes well above the board.
## Run with a window (the warm-up waits on drawn frames, so headless never starts play):
## <godot> --path . --resolution 1600x900 --script res://experiments/forge/check_forge_smith.gd
## Prints FORGE SMITH OK and exits 0, or prints each failure and exits 1.

const SHAPES := [Vector2i(1600, 900), Vector2i(1200, 900), Vector2i(2520, 1080), Vector2i(3200, 900)]

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	for shape: Vector2i in SHAPES:
		root.size = shape
		var scene: Node = load("res://experiments/forge/Forge.tscn").instantiate()
		root.add_child(scene)
		var deadline := Time.get_ticks_msec() + 60000
		while scene.get("_playing") == false and Time.get_ticks_msec() < deadline:
			await process_frame
		if scene.get("_playing") == false:
			_failures.append("%s: never started playing" % shape)
		for frame in 5:
			await process_frame
		var smith: Node3D = scene.get("_smith")
		if smith == null:
			_failures.append("%s: no smith" % shape)
		else:
			var eyes: float = smith.head_position().y
			if eyes < 0.25:
				_failures.append("%s: eyes at %.2f over the board's base, want >= 0.25" % [shape, eyes])
		scene.queue_free()
		await process_frame
	if _failures.is_empty():
		print("FORGE SMITH OK")
		quit(0)
	else:
		for failure in _failures:
			printerr("FAIL: ", failure)
		quit(1)

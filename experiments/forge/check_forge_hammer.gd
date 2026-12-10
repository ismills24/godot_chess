extends SceneTree
## Check of the smith's hammer in the forge: resting, its head must sit on the hot iron on the
## anvil's horn; raised for a blow, it must come well up off it. Smashing a red-hot square, it must
## come down onto any square of the board and rise well over it.
## Run with a window (the warm-up waits on drawn frames):
## <godot> --path . --resolution 1600x900 --script res://experiments/forge/check_forge_hammer.gd
## Prints FORGE HAMMER OK and exits 0, or prints each failure and exits 1.

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	root.size = Vector2i(1600, 900)
	var scene: Node = load("res://experiments/forge/Forge.tscn").instantiate()
	scene.set("skip_intro", true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 120000
	while scene.get("_playing") == false and Time.get_ticks_msec() < deadline:
		await process_frame
	for frame in 10:
		await process_frame
	var smith: Node3D = scene.get("_smith")
	var work: Vector3 = scene.get("_work_point")
	var head := _head(smith)
	print("work ", work, " head ", head, " shoulder ", (smith.get("_shoulders")[1] as Node3D).global_position)
	if head.distance_to(work) > 0.05:
		_failures.append("resting hammer head %.3f m off the work, want <= 0.05" % head.distance_to(work))
	smith.set("_raise", 1.0)
	await create_timer(0.1).timeout
	var raised := _head(smith)
	print("raised ", raised)
	if raised.y - work.y < 0.15:
		_failures.append("raised hammer only %.2f m over the work, want >= 0.15" % (raised.y - work.y))
	# The red-hot anvil's smash: on every square of the board the hammer's head must come down onto
	# the square, and rise well clear of the pieces over it.
	var board: Node3D = scene.get("_board")
	var squares: int = board.files * board.ranks
	var worst := 0.0
	for square in squares:
		var target: Vector3 = board.to_global(board.square_point(square))
		smith.set("_target", target)
		smith.set("_toward", 1.0)
		smith.set("_raise", 0.0)
		await process_frame
		await process_frame
		var miss := _head(smith).distance_to(target + Vector3(0, 0.02, 0))
		worst = maxf(worst, miss)
		if miss > 0.04:
			_failures.append("smash on square %d lands %.3f m off it, want <= 0.04" % [square, miss])
		smith.set("_raise", 1.0)
		await process_frame
		await process_frame
		var lift := _head(smith).y - target.y
		if lift < 0.15:
			_failures.append("smash on square %d raised only %.2f m over it, want >= 0.15" % [square, lift])
	print("smash: worst miss %.3f m over %d squares" % [worst, squares])
	smith.set("_toward", 0.0)
	smith.set("_raise", 0.0)
	if _failures.is_empty():
		print("FORGE HAMMER OK")
		quit(0)
	else:
		for failure in _failures:
			printerr("FAIL: ", failure)
		quit(1)


func _head(smith: Node3D) -> Vector3:
	var wrist: Node3D = smith.get("_wrists")[smith.HAMMER_ARM]
	return wrist.to_global(Vector3(0, -smith.HAMMER_LENGTH, 0))

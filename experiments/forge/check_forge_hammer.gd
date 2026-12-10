extends SceneTree
## Check of the smith's hammer in the forge: resting, its striking face must sit flat on the hot iron
## on the anvil's horn (face down, head upright); raised for a blow, it must come well up off it.
## Smashing a red-hot square, it must come down face first and flat onto any square of the board,
## and rise well over it.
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
	# Poses are set straight through its _animate(), which otherwise runs only every MOTION_STEP.
	smith.call("_animate")
	var work: Vector3 = scene.get("_work_point")
	var head := _head(smith)
	print("work ", work, " head ", head, " shoulder ", (smith.get("_shoulders")[1] as Node3D).global_position)
	if head.distance_to(work) > 0.05:
		_failures.append("resting hammer head %.3f m off the work, want <= 0.05" % head.distance_to(work))
	_check_face(smith, "resting on the work")
	smith.set("_raise", 1.0)
	smith.call("_animate")
	var raised := _head(smith)
	print("raised ", raised)
	if raised.y - work.y < 0.15:
		_failures.append("raised hammer only %.2f m over the work, want >= 0.15" % (raised.y - work.y))
	# The red-hot anvil's smash: on every square of the board the hammer's head must come down onto
	# the square, and rise well clear of the pieces over it.
	var board: Node3D = scene.get("_board")
	var squares: int = board.files * board.ranks
	var worst := 0.0
	var worst_tilt := 0.0
	for square in squares:
		var target: Vector3 = board.to_global(board.square_point(square))
		smith.set("_target", target)
		smith.set("_toward", 1.0)
		smith.set("_raise", 0.0)
		smith.call("_animate")
		var miss := _head(smith).distance_to(target)
		worst = maxf(worst, miss)
		if miss > 0.04:
			_failures.append("smash on square %d lands %.3f m off it, want <= 0.04" % [square, miss])
		worst_tilt = maxf(worst_tilt, _check_face(smith, "smash on square %d" % square))
		smith.set("_raise", 1.0)
		smith.call("_animate")
		var lift := _head(smith).y - target.y
		if lift < 0.15:
			_failures.append("smash on square %d raised only %.2f m over it, want >= 0.15" % [square, lift])
	print("smash: worst miss %.3f m, worst face tilt %.1f deg over %d squares" % [worst, worst_tilt, squares])
	smith.set("_toward", 0.0)
	smith.set("_raise", 0.0)
	if _failures.is_empty():
		print("FORGE HAMMER OK")
		quit(0)
	else:
		for failure in _failures:
			printerr("FAIL: ", failure)
		quit(1)


## The middle of the hammer's striking face.
func _head(smith: Node3D) -> Vector3:
	var wrist: Node3D = smith.get("_wrists")[smith.HAMMER_ARM]
	return wrist.to_global(Vector3(0, -smith.HAMMER_LENGTH, -smith.HAMMER_FACE))


## The face must point straight down (the head's long axis upright) at the blow: fails `what` if
## it tilts more than 10 degrees. Returns the tilt, in degrees.
func _check_face(smith: Node3D, what: String) -> float:
	var wrist: Node3D = smith.get("_wrists")[smith.HAMMER_ARM]
	var normal: Vector3 = (wrist.global_basis * Vector3(0, 0, -1)).normalized()
	var tilt := rad_to_deg(normal.angle_to(Vector3.DOWN))
	if tilt > 10.0:
		_failures.append("%s: hammer face tilts %.1f deg off straight down, want <= 10" % [what, tilt])
	return tilt

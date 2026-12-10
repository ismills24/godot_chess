extends SceneTree
## Headless check of the forge's blacksmith: built in few meshes, short and seated, his right hand
## goes toward what he reaches for and his head lifts to what he looks at.
## Run: <godot> --headless --path . --script res://experiments/forge/check_blacksmith.gd
## Prints BLACKSMITH OK and exits 0, or prints each failure and exits 1.

const SEAT := 0.80

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var script := load("res://experiments/forge/blacksmith.gd") as GDScript
	if script == null or not script.can_instantiate():
		printerr("FAIL: blacksmith.gd missing or does not compile")
		quit(1)
		return
	var smith: Node3D = script.new()
	root.add_child(smith)
	smith.set_reduced_motion(true)
	smith.build(SEAT)
	_check_meshes(smith)
	_check_height(smith)
	_check_reach(smith)
	_check_look(smith)
	_check_feet(script)
	_check_tucked_feet(script)
	_check_level_reach(script)
	if _failures.is_empty():
		print("BLACKSMITH OK")
		quit(0)
	else:
		for failure in _failures:
			printerr("FAIL: ", failure)
		quit(1)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _check_meshes(smith: Node3D) -> void:
	var meshes := smith.find_children("*", "MeshInstance3D", true, false).size()
	_expect(meshes > 0 and meshes <= 40, "merged meshes: %d, want 1..40" % meshes)


func _check_height(smith: Node3D) -> void:
	var eyes: float = smith.head_position().y
	_expect(eyes > SEAT + 0.45 and eyes < SEAT + 0.70, "eyes at %.2f, want short and seated (%.2f..%.2f)" % [eyes, SEAT + 0.45, SEAT + 0.70])


func _check_reach(smith: Node3D) -> void:
	var wrist: Node3D = smith.get("_wrists")[0]
	var point := Vector3(0, 1.0, 1.0)
	smith._animate()
	var rest := wrist.global_position
	smith.set("_reach_point", point)
	smith.set("_reach", 1.0)
	smith._animate()
	var reached := wrist.global_position
	_expect(rest.distance_to(point) - reached.distance_to(point) >= 0.15,
		"reach closed %.2f m on the piece, want >= 0.15" % (rest.distance_to(point) - reached.distance_to(point)))
	_expect(reached.z > rest.z, "reaching hand went back (z %.2f -> %.2f)" % [rest.z, reached.z])
	smith.set("_reach", 0.0)


func _check_look(smith: Node3D) -> void:
	var head: Node3D = smith.get("_head")
	smith._animate()
	var studying := head.rotation.x
	var you := Node3D.new()
	root.add_child(you)
	you.position = Vector3(0, 1.3, 2.0)
	smith.set("_look_target", you)
	smith.set("_look", 1.0)
	smith._animate()
	_expect(head.rotation.x < studying, "head did not lift to look (pitch %.2f -> %.2f)" % [studying, head.rotation.x])


## Built with feet_at, his boots rest on that height (the anvil's block), not on the ground.
func _check_feet(script: GDScript) -> void:
	# A script error aborts this function without stopping the check: count it unless we finish.
	const UNFINISHED := "feet check did not finish (script error)"
	_failures.append(UNFINISHED)
	var smith: Node3D = script.new()
	root.add_child(smith)
	smith.set_reduced_motion(true)
	smith.build(SEAT, 0.28)
	var lowest := INF
	for mesh: MeshInstance3D in smith.find_children("*", "MeshInstance3D", true, false):
		var box := mesh.global_transform * mesh.get_aabb()
		lowest = minf(lowest, box.position.y)
	_expect(absf(lowest - 0.28) < 0.02, "boots bottom at %.3f, want 0.28 (on the block)" % lowest)
	_failures.erase(UNFINISHED)


## On a tall stool his feet tuck back onto a rung: no part of a boot more than 0.33 m in front of his
## hips (the anvil's stump starts just beyond that at the forge).
func _check_tucked_feet(script: GDScript) -> void:
	const UNFINISHED := "tucked feet check did not finish (script error)"
	_failures.append(UNFINISHED)
	var smith: Node3D = script.new()
	root.add_child(smith)
	smith.set_reduced_motion(true)
	smith.build(SEAT, 0.3)
	var hips: Node3D = smith.get("_hips")
	var front := -INF
	var boots: Material = smith.get("_boots")
	for mesh: MeshInstance3D in smith.find_children("*", "MeshInstance3D", true, false):
		if mesh.material_override == boots:
			front = maxf(front, (mesh.global_transform * mesh.get_aabb()).end.z)
	_expect(front - hips.global_position.z <= 0.33, "boots reach %.2f m in front of his hips, want <= 0.33" % (front - hips.global_position.z))
	_failures.erase(UNFINISHED)


## A piece level with his shoulder (the board on the anvil, at the forge): his fingertips end near
## it and point at it, not up over it.
func _check_level_reach(script: GDScript) -> void:
	const UNFINISHED := "level reach check did not finish (script error)"
	_failures.append(UNFINISHED)
	var smith: Node3D = script.new()
	root.add_child(smith)
	smith.set_reduced_motion(true)
	smith.build(SEAT, 0.3)
	var shoulder: Node3D = smith.get("_shoulders")[0]
	var wrist: Node3D = smith.get("_wrists")[0]
	var point := Vector3(shoulder.global_position.x, shoulder.global_position.y - 0.1, shoulder.global_position.z + 0.55)
	smith.set("_reach_point", point)
	smith.set("_reach", 1.0)
	smith._animate()
	var fingers := -wrist.global_basis.y.normalized()
	var tip := wrist.global_position + fingers * 0.14
	_expect(fingers.y <= 0.05, "reaching fingers point up (y %.2f)" % fingers.y)
	_expect(tip.distance_to(point) < 0.12, "fingertip %.2f m from the piece, want < 0.12" % tip.distance_to(point))
	_failures.erase(UNFINISHED)

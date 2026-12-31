extends SceneTree
## The inventory screen in a live run: starts a real run (run/prototype.json), opens the case from the
## map, drags the king onto the queen's slot through the screen's own input handler (saving a still of
## the drag, the queen's slot glowing), drops it (they swap), confirms, steps into the inn and checks
## the king starts on the queen's old file, the queen on the king's (a play-view still).
## Run (not headless): <godot> --path . --resolution 1600x900 --script res://experiments/inventory_screen/verify_inventory.gd -- --run-seed=7 <screen.png> <play.png>


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	root.size = Vector2i(1600, 900)
	var host: Node = load("res://run/Run.tscn").instantiate()
	host.set("SkipEncounterIntro", true)
	host.set("StoragePath", "user://runs/verify_inventory.json")
	root.add_child(host)
	var open: Button = null
	for frame in 300:
		await process_frame
		open = _button(host, "Inventory")
		if open:
			break
	assert(open != null and not open.disabled, "No Inventory button on the map")
	open.pressed.emit()
	await process_frame
	var screen: Node = host.find_child("InventoryScreen", true, false)
	assert(screen != null, "The Inventory button did not open the screen")
	for frame in 30:
		await process_frame
	# Drag the king (front row, centre) onto the queen beside it, as the mouse would.
	var king := _slot_on_screen(screen, 2, 0)
	var queen := _slot_on_screen(screen, 3, 0)
	_mouse(screen, king, true)
	for step in 10:
		var motion := InputEventMouseMotion.new()
		motion.position = king.lerp(queen + Vector2(45, -45), (step + 1) / 10.0)
		screen.call("_on_case_input", motion)
		await process_frame
	for frame in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	if args.size() > 0:
		root.get_texture().get_image().save_png(args[0])
	_mouse(screen, queen, false)
	var slots: Array = screen.call("slots")
	assert(slots[2] == {"col": 3, "row": 0} and slots[3] == {"col": 2, "row": 0}, "The drop did not swap king and queen: %s" % [slots])
	_button(screen, "Confirm").pressed.emit()
	var square: Button = null
	for frame in 60:
		await process_frame
		square = host.find_child("Square_2_1", true, false) as Button
		if square:
			break
	assert(square != null, "Confirm did not return to the map")
	square.pressed.emit()
	var scene: Node = null
	for wait in 900:
		await process_frame
		scene = host.find_child("Inn", true, false)
		if scene and scene.get("_playing"):
			break
	assert(scene != null and scene.get("_playing"), "The inn did not load")
	var game: Object = scene.get("_match")
	var width: int = game.get("Width")
	var files := {}
	for slot: Dictionary in game.call("InventorySlots"):
		for piece: Dictionary in game.call("Pieces"):
			if piece["id"] == slot["piece_id"]:
				files[piece["symbol"]] = int(piece["square"]) % width
				if piece["symbol"] == "K":
					assert(slot["col"] == 3, "The king's slot is %d, not 3" % slot["col"])
	print("king file %s, queen file %s" % [files.get("K"), files.get("Q")])
	assert(files.has("K") and files.has("Q") and files["K"] == files["Q"] + 1, "King and queen are not swapped on the board: %s" % [files])
	await create_timer(2.5).timeout
	await RenderingServer.frame_post_draw
	if args.size() > 1:
		root.get_texture().get_image().save_png(args[1])
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://runs/verify_inventory.json"))
	print("PASS: inventory screen from the map, king and queen swapped by drag, confirmed, king starts on the queen's file")
	quit()


func _button(under: Node, text: String) -> Button:
	for found in under.find_children("*", "Button", true, false):
		if (found as Button).text == text:
			return found
	return null


## Where slot (col, row) of the screen's case shows, in its case view's coordinates.
func _slot_on_screen(screen: Node, col: int, row: int) -> Vector2:
	var case: Node3D = screen.get("_case")
	var camera: Camera3D = screen.get("_camera")
	return camera.unproject_position(case.to_global(case.mouth_point(col, row)))


func _mouse(screen: Node, at: Vector2, pressed: bool) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = pressed
	click.position = at
	screen.call("_on_case_input", click)

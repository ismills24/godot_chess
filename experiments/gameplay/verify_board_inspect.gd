extends SceneTree
## Run with a rendering window: Godot --path . --script res://experiments/gameplay/verify_board_inspect.gd

var _verified := 0

func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	create_timer(200.0).timeout.connect(func() -> void: quit(1))
	root.size = Vector2i(1600, 900)
	var paths := ["res://gutter/Gutter.tscn", "res://inn/Inn.tscn",
		"res://experiments/gameplay/InheritedEncounter.tscn", "res://sewer/Sewer.tscn",
		"res://town_gate/TownGate.tscn"]
	for i in paths.size():
		await _verify(paths[i], i != 1)
		# GDScript assertions abort their coroutine, not the caller: never report a false PASS.
		if _verified != i + 1:
			quit(1)
			return
	print("PASS: inherited encounter, gutter, inn, sewer and town gate: input, HUD, inspect mode and choreography")
	quit()


func _verify(path: String, skip_intro: bool) -> void:
	var scene = load(path).instantiate()
	scene.skip_intro = skip_intro
	var gutter := path.contains("gutter")
	var label := "inspect_" + path.get_file().get_basename().to_lower()
	root.add_child(scene)
	while not scene._playing or (gutter and scene._tossing):
		await process_frame
	var focus = scene._inspect
	focus.reduced_motion = false
	var home: Transform3D = scene._board.transform
	var camera: Transform3D = scene._camera.transform
	var coin: Vector3 = scene._coin.position if gutter else Vector3.ZERO
	var board_shadows := {}
	for mesh in scene._board.find_children("*", "GeometryInstance3D", true, false):
		board_shadows[mesh] = mesh.cast_shadow
	await _save(label + "_before")
	var middle := InputEventMouseButton.new()
	middle.button_index = MOUSE_BUTTON_MIDDLE
	middle.pressed = true
	root.push_input(middle)
	# Shadows must remain through the opening fade, not disappear on mouse-down.
	for i in focus._scenery.size():
		assert(focus._scenery[i].cast_shadow == focus._original_shadows[i])
	await create_timer(0.15).timeout
	for i in focus._scenery.size():
		assert(focus._scenery[i].cast_shadow == focus._original_shadows[i], "Preserve shadows while scenery fades")
	await _save(label + "_entering")
	await create_timer(0.65).timeout
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(180, -25)
	root.push_input(motion)
	assert(focus._yaw > 0.0 and focus._tilt < 0.0, "Both inspect drag axes must be inverted")
	assert(focus.held and focus.busy, "Middle mouse should enter inspection")
	assert(scene._camera.transform == camera, "Inspection must not move the camera")
	assert(not gutter or scene._coin.position == coin, "The coin must stay attached to its square")
	assert(not scene._can_play(), "Dragging must not accidentally move a piece")
	var point: Vector3 = scene._board.to_global(scene._board.square_point(27))
	var screen: Vector2 = scene._camera.unproject_position(point)
	assert(scene._square_under(screen) == 27, "Picking must use the tilted board plane")
	for mesh in focus._scenery:
		assert(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Scenery must not cast shadows in inspect mode")
	for mesh in board_shadows:
		assert(mesh.cast_shadow == board_shadows[mesh], "Pieces must keep their own shadows")
	await _save(label + "_held")
	# Advice is calculated without changing the live position, then revealed only after a pause.
	var pieces_before := JSON.stringify(scene._match.Pieces())
	var ply_before_hint: int = scene._match.Ply
	await create_timer(1.1).timeout
	assert(not focus._hint_shown, "Do not nudge while the idle delay is still running")
	root.push_input(motion)
	await create_timer(1.0).timeout
	assert(not focus._hint_shown, "Dragging must restart the idle delay")
	var hint_square: int = scene._match.HintSquare()
	assert(hint_square >= 0 and scene._match.Targets(hint_square).size() > 0, "Advice must name a legal player piece")
	var hinted_piece: Node3D = scene._board.piece_at(hint_square)
	var piece_rotation := hinted_piece.rotation
	await create_timer(0.6).timeout
	assert(focus._hint_shown and focus._hint_piece == hinted_piece, "Idle inspection must nudge the suggested piece")
	assert(not hinted_piece.rotation.is_equal_approx(piece_rotation), "The hint should visibly wobble")
	await create_timer(focus.HINT_SECONDS + focus.HINT_PAUSE_SECONDS).timeout
	assert(focus._hint_piece == hinted_piece and not hinted_piece.rotation.is_equal_approx(piece_rotation),
		"The hint must repeat after its rest while inspection remains idle")
	assert(scene._match.Ply == ply_before_hint and JSON.stringify(scene._match.Pieces()) == pieces_before,
		"Background advice and wobbling must not change the game")
	root.push_input(motion)
	assert(not focus._hint_shown and hinted_piece.rotation.is_equal_approx(piece_rotation), "Dragging must cancel and restore the nudge")
	# Full rotation and both tilt extremes must keep the board and tall pieces on screen.
	for angle in 24:
		for tilt in [-focus.MAX_TILT, focus.MAX_TILT]:
			focus._yaw = angle * TAU / 24.0
			focus._tilt = tilt
			focus._pose()
			for x in [-0.245, 0.245]:
				for z in [-0.245, 0.245]:
					for y in [0.0, 0.1]:
						var corner: Vector2 = scene._camera.unproject_position(scene._board.to_global(Vector3(x, y, z)))
						assert(Rect2(0, 0, 1600, 900).has_point(corner), "Rotated board must fit the view")
	middle.pressed = false
	root.push_input(middle)
	await create_timer(0.5).timeout
	assert(not focus.busy and scene._board.transform == home, "Release must restore the board")
	assert(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Release must restore the cursor")
	await _save(label + "_after")
	# Rapid release and focus loss must also restore the exact home pose and materials.
	focus.begin()
	await create_timer(0.08).timeout
	focus.release()
	await create_timer(0.5).timeout
	assert(scene._board.transform == home)
	for i in focus._scenery.size():
		assert(focus._scenery[i].cast_shadow == focus._original_shadows[i], "Cancelled fade must not disable shadows later")
	focus.reduced_motion = true
	focus.begin()
	await create_timer(0.2).timeout
	focus.drag(Vector2(500, 500))
	focus._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert(not focus.busy and scene._board.transform == home)
	for i in focus._scenery.size():
		assert(focus._scenery[i].material_overlay == focus._original_overlays[i])
		assert(focus._scenery[i].cast_shadow == focus._original_shadows[i])
	focus.begin()
	await create_timer(0.2).timeout
	# Focus-loss cursor warps can queue motion; advance idle deterministically for this accessibility check.
	focus._process(focus.HINT_IDLE_SECONDS)
	assert(focus._hint_shown and focus._hint_piece == null, "Reduced motion should give a stationary hint")
	assert(focus._control_hint.text.begins_with("Hint:"))
	focus.release()
	await create_timer(0.2).timeout
	assert(focus._control_hint.text == focus.CONTROL_HINT)
	# Escape should leave inspect mode without conceding the match.
	focus.begin()
	var escape := InputEventAction.new()
	escape.action = "ui_cancel"
	escape.pressed = true
	root.push_input(escape)
	assert(not focus.busy and scene._match.IsPlayerTurn())
	# Match refresh must reset the board before scene choreography or new markers run.
	focus.begin()
	scene._match.emit_signal("Refreshed")
	assert(not focus.busy and scene._board.transform == home)
	# Exercise inherited board selection, legal destinations and HUD Undo, not adapter calls.
	var original_ply: int = scene._match.Ply
	var from := -1
	var to := -1
	for square in scene._match.Width * scene._match.Height:
		var targets = scene._match.Targets(square)
		if not targets.is_empty():
			from = square
			to = targets[0]
			break
	assert(from >= 0)
	_click_square(scene, from)
	assert(scene._chosen == from and to in scene._reach, "Inherited selection must mark legal moves")
	_click_square(scene, to)
	assert(scene._match.HintSquare() == -1, "Submitting a move must invalidate the previous hint")
	await create_timer(0.1).timeout
	while not scene._match.IsPlayerTurn():
		await process_frame
	await create_timer(0.5).timeout
	assert(scene._match.Ply > original_ply, "Inherited input must submit the move")
	assert(not scene._undo_button.disabled and scene._match.CanUndo(), "Shared HUD must enable Undo")
	scene._undo_button.emit_signal("pressed")
	while scene._match.Ply != original_ply or not scene._match.IsPlayerTurn():
		await process_frame
	assert(scene._match.Ply == original_ply, "Shared Undo must restore the position")
	# Teardown during inspection must release the global mouse capture.
	focus.begin()
	print("PASS: ", label, " inverted input, idle hints, legal advice, shadows, picking, restoration, focus loss, Escape and match refresh")
	scene.queue_free()
	await process_frame
	assert(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	_verified += 1


func _click_square(scene: Node, square: int) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = scene._camera.unproject_position(scene._board.to_global(scene._board.square_point(square)))
	root.push_input(event)
	event.pressed = false
	root.push_input(event)


func _save(label: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://" + label + ".png")
	print(label, ": ", ProjectSettings.globalize_path("user://" + label + ".png"))

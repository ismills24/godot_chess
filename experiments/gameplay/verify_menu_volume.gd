extends SceneTree
## Godot --path . --script res://experiments/gameplay/verify_menu_volume.gd -- --no-prewarm
const TEST_SETTINGS := "user://menu-volume-verification.cfg"
const AudioSettings := preload("res://common/audio_settings.gd")


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	create_timer(30.0).timeout.connect(func() -> void: quit(1))
	root.size = Vector2i(1600, 900)
	var old := ConfigFile.new()
	old.set_value("display", "reduced_motion", true)
	old.set_value("audio", "master_volume", 0.75)
	old.save(TEST_SETTINGS)
	var menu = load("res://menu/MainMenu.tscn").instantiate()
	menu.settings_file = TEST_SETTINGS
	root.add_child(menu)
	await process_frame
	menu._activate(1)
	assert(menu._settings_open)
	assert(menu._sign._captions[1].mesh.text == "Volume")
	assert(not menu._config.has_section_key("display", "reduced_motion"))
	assert(is_equal_approx(menu._volume, 0.75))
	var master := AudioServer.get_bus_index(&"Master")
	assert(is_equal_approx(AudioServer.get_bus_volume_linear(master), 0.75))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = _point(menu, 0.5)
	root.push_input(click)
	assert(menu._volume_dragging and is_equal_approx(menu._volume, 0.5))
	var motion := InputEventMouseMotion.new()
	motion.position = _point(menu, -0.3)
	root.push_input(motion)
	assert(menu._volume == 0.0 and AudioServer.is_bus_mute(master))
	motion.position = _point(menu, 1.3)
	root.push_input(motion)
	assert(menu._volume == 1.0 and not AudioServer.is_bus_mute(master))
	click.pressed = false
	click.position = _point(menu, 0.35)
	root.push_input(click)
	assert(not menu._volume_dragging and is_equal_approx(menu._volume, 0.35))
	var key := InputEventAction.new()
	key.action = "ui_right"
	key.pressed = true
	root.push_input(key)
	assert(is_equal_approx(menu._volume, 0.4))
	var saved := ConfigFile.new()
	assert(saved.load(TEST_SETTINGS) == OK)
	assert(is_equal_approx(AudioSettings.volume_from(saved), 0.4))
	AudioSettings.apply(1.0)
	AudioSettings.load_and_apply(TEST_SETTINGS)
	assert(is_equal_approx(AudioServer.get_bus_volume_linear(master), 0.4))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://menu-volume-verification.png")
	print("Screenshot: ", ProjectSettings.globalize_path("user://menu-volume-verification.png"))
	menu._activate(2)
	assert(not menu._settings_open and not menu._sign._volume_controls.visible)
	menu.queue_free()
	await process_frame
	menu = load("res://menu/MainMenu.tscn").instantiate()
	menu.settings_file = TEST_SETTINGS
	root.add_child(menu)
	assert(is_equal_approx(menu._volume, 0.4), "Volume should survive reopening the menu")
	menu.queue_free()
	await process_frame
	AudioSettings.load_and_apply()
	await RenderingServer.frame_post_draw
	print("PASS: volume slider mouse/keyboard input, clamping, mute, persistence and removed motion setting")
	quit()


func _point(menu: Node, value: float) -> Vector2:
	var sign_node = menu._sign
	var local := Vector3(sign_node.VOLUME_LEFT + sign_node.VOLUME_WIDTH * value, -0.075, sign_node.PLAQUE_FRONT)
	var on_stage: Vector2 = menu._camera.unproject_position(sign_node._plaques[1].to_global(local))
	return on_stage / Vector2(menu._stage.size) * root.get_visible_rect().size

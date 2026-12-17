extends SceneTree
## Stills of Blitz mode: the New-run picker with Blitz chosen, the ladder map after the first three stops, and the
## encounter icon set. Run (not headless):
## Godot --path . --resolution 1600x900 --script res://experiments/blitz/capture_blitz.gd -- <picker.png> <map.png> <icons.png>


func _init() -> void:
	call_deferred("_go")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	root.size = Vector2i(1600, 900)
	var host: Node = load("res://run/Run.tscn").instantiate()
	root.add_child(host)
	for frame in 10:
		await process_frame
	var mode := host.find_child("Mode", true, false) as OptionButton
	mode.select(1)
	mode.item_selected.emit(1)
	var rank := host.find_child("Rank", true, false) as OptionButton
	rank.select(3)
	for frame in 5:
		await process_frame
	await _shot(args[0])
	var demo: Node = load("res://experiments/blitz/BlitzDemo.cs").new()
	root.add_child(demo)
	demo.call("OpenAdvanced", host, 3)
	for frame in 10:
		await process_frame
	await _shot(args[1])
	host.queue_free()
	_icons()
	for frame in 10:
		await process_frame
	await _shot(args[2])
	quit()


func _icons() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#142126")
	bg.size = Vector2(1600, 900)
	root.add_child(bg)
	var row := HBoxContainer.new()
	row.position = Vector2(80, 330)
	row.add_theme_constant_override("separation", 40)
	bg.add_child(row)
	for pair in [["inn", "The inn"], ["gutter", "The gutter"], ["sewer", "The sewer"], ["rooftop", "The rooftop"],
			["forge", "The forge"], ["town_gate", "The town gate"], ["regular", "Regular"], ["shop", "The shop"]]:
		var box := VBoxContainer.new()
		var icon := TextureRect.new()
		icon.texture = load("res://run/icons/%s.svg" % pair[0])
		icon.custom_minimum_size = Vector2(128, 128)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		box.add_child(icon)
		var label := Label.new()
		label.text = pair[1]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 22)
		box.add_child(label)
		row.add_child(box)

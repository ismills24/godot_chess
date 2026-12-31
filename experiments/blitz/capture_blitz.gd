extends SceneTree
## Stills of Blitz mode: the New-run picker with Blitz chosen, the ladder map after the first three stops, the
## ladder's stop icons, and (optionally) the map with its Escape menu open. Run (not headless):
## Godot --path . --resolution 1600x900 --script res://experiments/blitz/capture_blitz.gd -- <picker.png> <map.png> <icons.png> [menu.png]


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
	if args.size() > 3:
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		root.push_input(escape)
		for frame in 5:
			await process_frame
		assert(host.find_child("LadderMenu", true, false) != null, "Escape did not open the ladder menu")
		await _shot(args[3])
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
	for pair in [["piece_king", "Your army"], ["piece_pawn", "Regular"], ["piece_knight", "Miniboss\n(gutter, rooftop, forge)"],
			["piece_bishop", "Miniboss\n(inn, sewer)"], ["piece_queen", "Boss"], ["shop", "Shop"]]:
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

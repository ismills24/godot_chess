extends SceneTree
## Times the launch warm-up (the main menu building the inn behind its "Preparing the night"
## card), then how long the inn takes to open afterwards and its slowest frame. Saves a still of
## the card halfway through.
## Run (not headless): Godot --path . --resolution 1600x900 --script res://experiments/inn_load/time_launch_prewarm.gd -- <card.png>

const SLOW_US := 50000


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	root.size = Vector2i(1600, 900)
	var start := Time.get_ticks_usec()
	var menu: Node = load("res://menu/MainMenu.tscn").instantiate()
	root.add_child(menu)
	var still_saved := false
	while menu.get("_prewarming") != null:
		await process_frame
		var bar: Variant = menu.get("_prewarming").get("_cover_bar") if menu.get("_prewarming") else null
		if not still_saved and bar and bar.value > 0.5 and not args.is_empty():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[0])
			still_saved = true
	print("LAUNCH warm-up: %d ms" % ((Time.get_ticks_usec() - start) / 1000))
	menu.queue_free()
	await process_frame
	start = Time.get_ticks_usec()
	var last := start
	var worst := 0
	var inn: Node = load("res://inn/Inn.tscn").instantiate()
	root.add_child(inn)
	while not inn.get("_playing"):
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
	print("INN after launch warm-up: playing after %d ms (intro included), slowest frame %d ms" % [(Time.get_ticks_usec() - start) / 1000, worst / 1000])
	var slow := 0
	for frame in 120:
		await process_frame
		var now := Time.get_ticks_usec()
		if now - last > SLOW_US:
			slow += 1
		last = now
	print("first 120 frames of play: %d slower than 50 ms" % slow)
	quit()

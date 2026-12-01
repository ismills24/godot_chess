extends SceneTree
## Stills of the run clock: in a battle's HUD (the inn) after a few seconds of your turn, and on the district map
## after leaving. Starts a real run (seed 7), steps onto the inn and skips its intro.
## Run (not headless): Godot --path . --resolution 1600x900 --script res://experiments/run_clock/capture_run_clock.gd -- --run-seed=7 <battle.png> <map.png>


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	root.size = Vector2i(1600, 900)
	var host: Node = load("res://run/Run.tscn").instantiate()
	host.set("SkipEncounterIntro", true)
	root.add_child(host)
	for frame in 10:
		await process_frame
	# The inn is one square up from the start.
	var square := host.find_child("Square_2_1", true, false) as Button
	square.pressed.emit()
	# Into the inn (it may show a loading screen first), seated at the board; let the clock run a little.
	var scene: Node = null
	for wait in 600:
		await process_frame
		scene = host.find_child("Inn", true, false)
		if scene and scene.get("_playing"):
			break
	await create_timer(4.0).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	# Concede and go back to the map: the time spent is gone from the run.
	scene.get("_match").Leave()
	await create_timer(2.5).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[1])
	quit()

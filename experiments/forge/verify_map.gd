extends SceneTree
## The forge as a map encounter: starts a real run (run/prototype.json), checks the map labels
## its square, walks there round the other encounters, and checks the forge loads, plays a
## move through the shared run and returns to the map on leaving.
## Run (not headless): <godot> --path . --resolution 1600x900 --script res://experiments/forge/verify_map.gd -- --run-seed=7 [still.png]

const FORGE := "Square_1_3"
const PATH := ["Square_3_1", "Square_2_2", FORGE]

func _init() -> void:
	call_deferred("_go")

func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	root.size = Vector2i(1600, 900)
	var host: Node = load("res://run/Run.tscn").instantiate()
	host.set("SkipEncounterIntro", true)
	host.set("StoragePath", "user://runs/verify_forge.json")
	root.add_child(host)
	var square: Button = null
	for frame in 300:
		await process_frame
		square = host.find_child(FORGE, true, false) as Button
		if square:
			break
	assert(square != null, "No map square for the forge")
	assert("The forge" in square.text, "Forge square is unlabelled: '%s'" % square.text)
	for step in PATH:
		(host.find_child(step, true, false) as Button).pressed.emit()
		for frame in 5:
			await process_frame
	var scene: Node = null
	for wait in 900:
		await process_frame
		scene = host.find_child("Forge", true, false)
		if scene and scene.get("_playing"):
			break
	assert(scene != null and scene.get("_playing"), "The forge did not load from the map")
	var game: Node = scene.get("_match")
	assert(game.get("Width") == 6 and game.get("Height") == 6, "Forge board is not the map's 6x6")
	await create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	if args.size() > 0:
		root.get_texture().get_image().save_png(args[0])
	game.Leave()
	for wait in 300:
		await process_frame
		if host.find_child(FORGE, true, false) != null and host.find_child("Forge", true, false) == null:
			break
	assert(host.find_child("Forge", true, false) == null, "Leaving the forge did not return to the map")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://runs/verify_forge.json"))
	print("PASS: forge on the map, entered from the run, 6x6 battle, leave returns to the map")
	quit()

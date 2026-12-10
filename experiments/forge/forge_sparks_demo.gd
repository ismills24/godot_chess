extends Node
## The forge's sparks, shown from the play seat (experiments/forge/ForgeSparksDemo.tscn): the smith
## brings his hammer down on the hot iron, the sparks arc onto two empty squares and they catch;
## they burn a while, a second blow lights one more, then the first two die down to a scorch.
## Quits when done. The squares are picked here, not by the game: it only shows the look.
## GIF (tools/demos/render_demos.sh forge-sparks):
##   <godot> --path . --resolution 1280x720 --fixed-fps 30 --write-movie <dir>/f.png res://experiments/forge/ForgeSparksDemo.tscn
## Still of burning squares (no movie writer):
##   <godot> --path . --resolution 1600x900 res://experiments/forge/ForgeSparksDemo.tscn -- --still=<out.png>

## Squares to light, best first (rank * 6 + file on the forge's 6x6 board): the middle ones.
const CANDIDATES := [14, 21, 15, 20, 8, 27, 13, 22]

var _scene: Node


func _ready() -> void:
	_scene = load("res://experiments/forge/Forge.tscn").instantiate()
	_scene.set("skip_intro", true)
	add_child(_scene)
	_run.call_deferred()


func _run() -> void:
	while _scene.get("_playing") == false:
		await get_tree().process_frame
	var board: Node3D = _scene.get("_board")
	var empty := _empty_squares()
	var still := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--still="):
			still = arg.substr(8)
	if still != "":
		# Two empty squares burning, and one under a piece (a piece that walked into the fire).
		var occupied: int = _scene.get("_match").Pieces().filter(func(p: Dictionary) -> bool:
			return String(p["symbol"]).to_lower() == "p")[0]["square"]
		board.ignite_fire(empty.slice(0, 2) + [occupied], false)
		await _wait(1.2)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(still)
		get_tree().quit()
		return
	await _wait(0.6)
	await _blow(empty.slice(0, 2))
	await _wait(1.6)
	await _blow(empty.slice(2, 3))
	await _wait(1.0)
	board.douse_fire(empty.slice(0, 2))
	await _wait(2.6)
	get_tree().quit()


## One blow of his hammer, its sparks lighting `squares`.
func _blow(squares: Array) -> void:
	var smith: Node3D = _scene.get("_smith")
	smith.strike()
	await smith.struck
	_scene.call("_sparks_onto", squares)
	await smith.strike_done


func _empty_squares() -> Array:
	var taken := {}
	for piece: Dictionary in _scene.get("_match").Pieces():
		taken[int(piece["square"])] = true
	return CANDIDATES.filter(func(square: int) -> bool: return not taken.has(square))


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

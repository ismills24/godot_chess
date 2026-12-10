extends Node
## The red-hot anvil in the forge, from the play seat (experiments/forge/ForgeHammerDemo.tscn), played
## through the real game: you push a pawn, the smith replies and the square under one of your
## pieces turns red hot; you move another piece and leave it there, and when your turn ends he
## brings his hammer down on it. Quits when done.
## GIF (tools/demos/render_demos.sh forge-hammer-smith):
##   <godot> --path . --resolution 1280x720 --fixed-fps 30 --write-movie <dir>/f.png res://experiments/forge/ForgeHammerDemo.tscn
## Still of a red-hot square at the start of your turn (no movie writer):
##   <godot> --path . --resolution 1600x900 res://experiments/forge/ForgeHammerDemo.tscn -- --still=<out.png>

var _scene: Node
var _match: Node


func _ready() -> void:
	_scene = load("res://experiments/forge/Forge.tscn").instantiate()
	_scene.set("skip_intro", true)
	add_child(_scene)
	_run.call_deferred()


func _run() -> void:
	while _scene.get("_playing") == false:
		await get_tree().process_frame
	_match = _scene.get("_match")
	var still := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--still="):
			still = arg.substr(8)
	await _wait(0.8)
	# Your first move: a pawn steps up. The smith answers, and your 2nd turn starts red hot.
	_play(_pick([]))
	await _your_turn()
	var hot: Array = _hot()
	if hot.is_empty():
		push_error("forge hammer demo: no red-hot square at the start of the 2nd turn")
		get_tree().quit(1)
		return
	if still != "":
		await _wait(1.6)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(still)
		get_tree().quit()
		return
	await _wait(2.2)
	# You leave the hot piece where it stands and move something else: the hammer falls on it.
	_play(_pick(hot))
	await _wait(0.5)
	while _match.get("Busy") or not _match.IsPlayerTurn():
		await get_tree().process_frame
	await _wait(1.0)
	get_tree().quit()


## A move for you, [from, to]: a pawn's single step if one can, else any move; never from or onto a
## square in `avoid`, and never a capture.
func _pick(avoid: Array) -> Array:
	var best: Array = []
	for piece: Dictionary in _match.Pieces():
		var from := int(piece["square"])
		if from in avoid or not _match.IsMine(from):
			continue
		for to: int in _match.Targets(from):
			if to in avoid or _match.IsCapture(from, to):
				continue
			var pawn_step: bool = String(piece["symbol"]) == "P" and absi(to - from) == int(_match.Width)
			if pawn_step and absi((from % int(_match.Width)) * 2 - int(_match.Width) + 1) <= 1:
				return [from, to]
			if best.is_empty() or pawn_step:
				best = [from, to]
	return best


func _play(move: Array) -> void:
	if move.is_empty() or not _match.TryMove(move[0], move[1]):
		push_error("forge hammer demo: no move to play")
		get_tree().quit(1)


func _your_turn() -> void:
	await _wait(0.3)
	while not _match.IsPlayerTurn():
		await get_tree().process_frame
	await _wait(0.3)


func _hot() -> Array:
	return _match.Tiles().filter(func(entry: Dictionary) -> bool: return entry.get("id", "") == "red-hot") \
		.map(func(entry: Dictionary) -> int: return int(entry["square"]))


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

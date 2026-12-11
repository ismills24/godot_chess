extends Node
## The town gate's two games, from the play seat (experiments/town_gate/TownGateDemo.tscn), played
## through the real game from a set-up first game (gate_demo.json: your king one step from the gate):
## the king steps onto the gate and wins the race, the board clears and the second game begins with
## the pieces you kept against the captain's army; then a couple of moves. Quits when done.
## GIF (tools/demos/render_demos.sh town-gate):
##   <godot> --path . --resolution 1280x720 --fixed-fps 30 --write-movie <dir>/f.png res://experiments/town_gate/TownGateDemo.tscn
## Stills (no movie writer): -- --still=<game1.png> [--still2=<game2.png>]

var _scene: Node
var _match: Node


func _ready() -> void:
	_scene = load("res://town_gate/TownGate.tscn").instantiate()
	_scene.set("skip_intro", true)
	_scene.set("preview_config", "res://experiments/town_gate/gate_demo.json")
	add_child(_scene)
	_run.call_deferred()


func _run() -> void:
	while _scene.get("_playing") == false:
		await get_tree().process_frame
	_match = _scene.get("_match")
	var still := ""
	var still2 := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--still="):
			still = arg.substr(8)
		elif arg.begins_with("--still2="):
			still2 = arg.substr(9)
	await _wait(1.0)
	if still != "":
		await _save(still)
	# Your king steps onto the gate (d5 -> d6).
	var width := int(_match.Width)
	if not _match.TryMove(4 * width + 3, 5 * width + 3):
		push_error("town gate demo: the king can't reach the gate")
		get_tree().quit(1)
		return
	while _match.Stage() == 0 or not _match.IsPlayerTurn():
		await get_tree().process_frame
	await _wait(2.0)
	if still2 != "":
		await _save(still2)
		get_tree().quit()
		return
	if still != "":
		get_tree().quit()
		return
	for turn in 2:
		_play(_pick())
		await _wait(0.3)
		while _match.get("Busy") or not _match.IsPlayerTurn():
			await get_tree().process_frame
		await _wait(0.6)
	get_tree().quit()


## A quiet move for you: a pawn's step if one can, else anything.
func _pick() -> Array:
	var best: Array = []
	for piece: Dictionary in _match.Pieces():
		var from := int(piece["square"])
		if not _match.IsMine(from):
			continue
		for to: int in _match.Targets(from):
			if _match.IsCapture(from, to):
				continue
			if String(piece["symbol"]) == "P":
				return [from, to]
			if best.is_empty():
				best = [from, to]
	return best


func _play(move: Array) -> void:
	if move.is_empty() or not _match.TryMove(move[0], move[1]):
		push_error("town gate demo: no move to play")
		get_tree().quit(1)


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

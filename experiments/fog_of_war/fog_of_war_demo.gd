extends Node
## Fog of war, from the play seat (experiments/fog_of_war/FogOfWarDemo.tscn), played through the
## real game: you see only the squares round your pieces; the enemies beyond are unknown pieces
## (marked if they have a power). You push your pieces forward a few turns and the dark lifts off
## the squares they reach, showing what stands there. Quits when done.
## GIF (tools/demos/render_demos.sh fog-of-war):
##   <godot> --path . --resolution 1280x720 --fixed-fps 30 --write-movie <dir>/f.png res://experiments/fog_of_war/FogOfWarDemo.tscn
## Still of the opening position (no movie writer):
##   <godot> --path . --resolution 1600x900 res://experiments/fog_of_war/FogOfWarDemo.tscn -- --still=<out.png>

const TURNS := 3

var _scene: Node
var _match: Node


func _ready() -> void:
	_scene = load("res://experiments/fog_of_war/FogOfWar.tscn").instantiate()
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
	await _wait(0.9)
	if still != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(still)
		get_tree().quit()
		return
	for turn in TURNS:
		_play(_pick())
		await _your_turn()
		await _wait(0.4)
	await _wait(0.8)
	get_tree().quit()


## Your move, [from, to]: the one that goes furthest up the board (a capture first), so vision
## pushes into the dark.
func _pick() -> Array:
	var best: Array = []
	var best_score := -INF
	var width := int(_match.Width)
	for piece: Dictionary in _match.Pieces():
		var from := int(piece["square"])
		if not _match.IsMine(from):
			continue
		for to: int in _match.Targets(from):
			var score := float(to / width - from / width) + (10.0 if _match.IsCapture(from, to) else 0.0)
			score -= absf((to % width) - (width - 1) * 0.5) * 0.1
			if score > best_score:
				best_score = score
				best = [from, to]
	return best


func _play(move: Array) -> void:
	if move.is_empty() or not _match.TryMove(move[0], move[1]):
		push_error("fog of war demo: no move to play")
		get_tree().quit(1)


func _your_turn() -> void:
	await _wait(0.3)
	while _match.get("Busy") or not _match.IsPlayerTurn():
		if _scene.get("_finished"):
			return
		await get_tree().process_frame
	await _wait(0.3)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

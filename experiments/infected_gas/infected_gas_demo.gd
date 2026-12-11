extends Node
## An Infected piece's gas, in the sewer from the play seat (experiments/infected_gas/InfectedGasDemo.tscn),
## played through the real game (InfectedGas.tscn: the sewer, fog of war and all, with most of the
## guard's army Infected, infected_preview.json). You push up and take the first enemy piece you
## can; when an Infected one falls, a cloud of green gas billows over the 3x3 round it and every
## piece in it catches Rot: they stay mottled green with rot (chess_set.gd's sick pieces). Then
## one more move each, to show the sickness stays. Quits when done.
## GIF (tools/demos/render_demos.sh infected):
##   <godot> --path . --resolution 1280x720 --fixed-fps 30 --write-movie <dir>/f.png res://experiments/infected_gas/InfectedGasDemo.tscn
## Still just after the gas clears (no movie writer):
##   <godot> --path . --resolution 1600x900 res://experiments/infected_gas/InfectedGasDemo.tscn -- --still=<out.png>

const MAX_TURNS := 14

var _scene: Node
var _match: Node


func _ready() -> void:
	_scene = load("res://experiments/infected_gas/InfectedGas.tscn").instantiate()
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
	await _wait(0.6)
	var gassed := false
	for turn in MAX_TURNS:
		var move := _pick()
		_play(move)
		var sick_before := _sick_count()
		await _your_turn()
		if _scene.get("_finished"):
			break
		if _sick_count() > sick_before:
			gassed = true
			break
	if not gassed:
		push_error("infected gas demo: no Infected piece was taken")
		get_tree().quit(1)
		return
	if still != "":
		await _wait(0.6)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(still)
		get_tree().quit()
		return
	await _wait(1.6)
	get_tree().quit()


## Your move, [from, to]: a capture if there is one (an Infected piece's first), else the step
## that goes furthest up the board toward the middle, so the armies meet.
func _pick() -> Array:
	var best: Array = []
	var best_score := -INF
	var width := int(_match.Width)
	var infected := {}
	for piece: Dictionary in _match.Pieces():
		for badge: Dictionary in piece.get("badges", []):
			if badge.get("id", "") == "infected":
				infected[int(piece["square"])] = true
	for piece: Dictionary in _match.Pieces():
		var from := int(piece["square"])
		if not _match.IsMine(from) or String(piece["symbol"]) == "K":
			continue
		for to: int in _match.Targets(from):
			var score := float(to / width - from / width)
			score -= absf((to % width) - (width - 1) * 0.5) * 0.3
			if _match.IsCapture(from, to):
				score += 20.0 + (10.0 if infected.has(to) else 0.0)
			if score > best_score:
				best_score = score
				best = [from, to]
	return best


## Your pieces carrying a disease.
func _sick_count() -> int:
	var count := 0
	for piece: Dictionary in _match.Pieces():
		for badge: Dictionary in piece.get("badges", []):
			if String(badge.get("id", "")) in ["rot", "plague", "miasma"]:
				count += 1
	return count


func _play(move: Array) -> void:
	if move.is_empty() or not _match.TryMove(move[0], move[1]):
		push_error("infected gas demo: no move to play")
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

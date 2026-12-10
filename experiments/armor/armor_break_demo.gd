extends Node
## An Armored pawn's armour breaking, from the forge's play seat (experiments/armor/ArmorBreakDemo.tscn):
## the nearest white piece lunges at an armoured pawn, is thrown back (a blocked capture leaves the
## attacker where it was), and the pawn's armour breaks, going back to wood (chess_set.gd's
## `_armour_breaks`). Staged here for the look: the lunge isn't a game move. Quits when done.
## GIF: tools/demos/render_demos.sh armor-break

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
	var pieces: Array = _scene.get("_match").Pieces()
	var target: Dictionary = {}
	for piece: Dictionary in pieces:
		if _armored(piece):
			target = piece
			break
	var attacker: Dictionary = {}
	var best := INF
	var at: Vector3 = board.piece_at(int(target["square"])).position
	for piece: Dictionary in pieces:
		if String(piece["symbol"]) == String(piece["symbol"]).to_upper() and String(piece["symbol"]).to_lower() != "k":
			var d: float = board.piece_at(int(piece["square"])).position.distance_to(at)
			if d < best:
				best = d
				attacker = piece
	var holder: Node3D = board.piece_at(int(attacker["square"]))
	var home := holder.position
	await _wait(0.8)
	# The lunge: most of the way in, a hop up...
	var lunge := create_tween()
	lunge.tween_property(holder, "position", home.lerp(at, 0.62) + Vector3(0, 0.02, 0), 0.32) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await lunge.finished
	# ...the armour takes the blow and breaks, and the attacker is thrown back to its square.
	var after: Array = pieces.map(func(piece: Dictionary) -> Dictionary:
		if int(piece["id"]) != int(target["id"]):
			return piece
		var copy := piece.duplicate()
		copy["badges"] = (piece["badges"] as Array).filter(func(b: Dictionary) -> bool: return b.get("id", "") != "armored")
		return copy)
	# Animated: the pawn's armour flies off, and the attacker, off its square, slides back to it.
	board.show_pieces(after, true)
	await _wait(2.4)
	get_tree().quit()


static func _armored(piece: Dictionary) -> bool:
	for badge: Dictionary in piece.get("badges", []):
		if badge.get("id", "") == "armored":
			return true
	return false


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

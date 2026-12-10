extends Node
## An Armored pawn's armour breaking, from the forge's play seat (experiments/armor/ArmorBreakDemo.tscn):
## a white piece lunges at an armoured pawn, is thrown back (a blocked capture leaves the attacker
## where it was), and the pawn's armour breaks, going back to wood (chess_set.gd's `_armour_breaks`).
## Staged here for the look: the lunge isn't a game move. Quits when done.
## Which attack comes from the render id (`-- --demo=<id>`):
##   armor-break         the forge's real opening position, the nearest white piece attacks
##   armor-break-knight  a knight jumps in at it
##   armor-break-bishop  a bishop comes in from two squares away on the diagonal
## GIFs: tools/demos/render_demos.sh armor-break armor-break-knight armor-break-bishop

const ARMOR := {"id": "armored", "code": "Ar", "color": Color.WHITE}
## Square = rank * 6 + file on the forge's 6x6 board, White at rank 0. The armoured pawn is on c4.
const TARGET := 20
const STAGED := {
	"armor-break-knight": {"attacker": 7, "symbol": "N", "reach": 0.62},   # b2, a knight's jump from c4
	"armor-break-bishop": {"attacker": 6, "symbol": "B", "reach": 0.74},   # a2, two squares down the diagonal
}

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
	var demo := "armor-break"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--demo="):
			demo = arg.substr(7)

	var pieces: Array
	var target: Dictionary
	var attacker: Dictionary
	var reach := 0.62
	if STAGED.has(demo):
		var staged: Dictionary = STAGED[demo]
		reach = staged["reach"]
		target = {"id": 1, "square": TARGET, "symbol": "p", "badges": [ARMOR]}
		attacker = {"id": 2, "square": staged["attacker"], "symbol": staged["symbol"], "badges": []}
		pieces = [target, attacker,
			{"id": 3, "square": 33, "symbol": "k", "badges": []},
			{"id": 4, "square": 3, "symbol": "K", "badges": []},
			{"id": 5, "square": 28, "symbol": "p", "badges": [ARMOR]},
			{"id": 6, "square": 25, "symbol": "p", "badges": []},
			{"id": 7, "square": 10, "symbol": "P", "badges": []},
			{"id": 8, "square": 11, "symbol": "P", "badges": []}]
		board.resize(6, 6)
		board.show_pieces(pieces, false)
	else:
		pieces = _scene.get("_match").Pieces()
		for piece: Dictionary in pieces:
			if _armored(piece):
				target = piece
				break
		attacker = _nearest_white(board, pieces, board.piece_at(int(target["square"])).position)

	var at: Vector3 = board.piece_at(int(target["square"])).position
	var holder: Node3D = board.piece_at(int(attacker["square"]))
	var home := holder.position
	var hop := String(attacker["symbol"]).to_lower() == "n"
	await _wait(0.9)
	# The lunge: most of the way in (a knight leaps, the others slide)...
	var stop := home.lerp(at, reach)
	var lift := 0.09 if hop else 0.015
	var lunge := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	lunge.tween_method(func(t: float) -> void:
		holder.position = home.lerp(stop, t) + Vector3(0, lift * sin(t * PI), 0),
		0.0, 1.0, 0.42 if hop else 0.36)
	await lunge.finished
	# ...the armour takes the blow and breaks, and the attacker is thrown back to its square.
	var after: Array = pieces.map(func(piece: Dictionary) -> Dictionary:
		if int(piece["id"]) != int(target["id"]):
			return piece
		var copy := piece.duplicate()
		copy["badges"] = (piece["badges"] as Array).filter(func(b: Dictionary) -> bool: return b.get("id", "") != "armored")
		return copy)
	# Animated: the pawn's armour flies off, and the attacker, off its square, goes back to it.
	board.show_pieces(after, true)
	await _wait(2.4)
	get_tree().quit()


static func _nearest_white(board: Node3D, pieces: Array, at: Vector3) -> Dictionary:
	var best := INF
	var found: Dictionary = {}
	for piece: Dictionary in pieces:
		var symbol := String(piece["symbol"])
		if symbol == symbol.to_upper() and symbol.to_lower() != "k":
			var d: float = board.piece_at(int(piece["square"])).position.distance_to(at)
			if d < best:
				best = d
				found = piece
	return found


static func _armored(piece: Dictionary) -> bool:
	for badge: Dictionary in piece.get("badges", []):
		if badge.get("id", "") == "armored":
			return true
	return false


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

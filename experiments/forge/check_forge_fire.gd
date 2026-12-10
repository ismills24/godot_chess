extends SceneTree
## Check of the forge's sparks in a real game: plays the first legal move each turn until the
## `forge-sparks` effect lays Fire tiles, then expects the smith to strike and the board to show a
## fire on exactly those squares; then undoes and expects the board to follow the game back.
## Run with a window: <godot> --path . --resolution 1600x900 --script res://experiments/forge/check_forge_fire.gd
## Prints FORGE FIRE OK and exits 0, or prints each failure and exits 1.

var _failures: Array[String] = []
var _scene: Node


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	root.size = Vector2i(1600, 900)
	_scene = load("res://experiments/forge/Forge.tscn").instantiate()
	_scene.set("skip_intro", true)
	root.add_child(_scene)
	while _scene.get("_playing") == false:
		await process_frame
	var game: Node = _scene.get("_match")
	var board: Node3D = _scene.get("_board")
	var struck := [false]
	(_scene.get("_smith") as Node).struck.connect(func() -> void: struck[0] = true)
	var fires: Array = []
	for turn in 12:
		if not await _until(func() -> bool: return game.IsPlayerTurn(), 30.0):
			_failures.append("turn %d: never the player's turn" % turn)
			break
		fires = _fire_tiles(game)
		if not fires.is_empty():
			break
		if not _play_any(game):
			_failures.append("turn %d: no legal move" % turn)
			break
	print("fire tiles: ", fires)
	if fires.is_empty():
		_failures.append("no Fire tiles were laid in 12 turns")
	else:
		await _until(func() -> bool: return _same(board.fire_squares(), _fire_tiles(game)), 4.0)
		if not struck[0]:
			_failures.append("the smith never struck")
		if not _same(board.fire_squares(), _fire_tiles(game)):
			_failures.append("board fires %s, game fires %s" % [board.fire_squares(), _fire_tiles(game)])
		# Undo back past the turn the fires were laid: the board must follow.
		game.Undo()
		await _until(func() -> bool: return game.IsPlayerTurn(), 10.0)
		await _until(func() -> bool: return _same(board.fire_squares(), _fire_tiles(game)), 4.0)
		print("after undo: board ", board.fire_squares(), " game ", _fire_tiles(game))
		if not _same(board.fire_squares(), _fire_tiles(game)):
			_failures.append("after undo board fires %s, game fires %s" % [board.fire_squares(), _fire_tiles(game)])
	if _failures.is_empty():
		print("FORGE FIRE OK")
		quit(0)
	else:
		for failure in _failures:
			printerr("FAIL: ", failure)
		quit(1)


func _play_any(game: Node) -> bool:
	for piece: Dictionary in game.Pieces():
		var square := int(piece["square"])
		if not game.IsMine(square):
			continue
		var targets: PackedInt32Array = game.Targets(square)
		if targets.size() > 0:
			return game.TryMove(square, targets[0])
	return false


func _fire_tiles(game: Node) -> Array:
	return game.Tiles().filter(func(t: Dictionary) -> bool: return t.get("id", "") == "fire") \
		.map(func(t: Dictionary) -> int: return int(t["square"]))


func _same(a: Array, b: Array) -> bool:
	var x := a.duplicate()
	var y := b.duplicate()
	x.sort()
	y.sort()
	return x == y


func _until(done: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true

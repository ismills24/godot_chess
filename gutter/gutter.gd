extends "res://common/encounter.gd"
## The gutter: two street urchins at chess on a battered board in the road, under a gas lamp.
## You sit on the cobbles with White; Sprat sits on the kerb across the board with Black. Before
## the first move, a gentleman comes along the pavement, stops to watch, and flips a shilling onto
## the board's centre rank: the stakes have changed. A king that starts its side's turn on the coin
## wins it, so it has to get there and survive the reply (the engine's "coin" tile, put down by the
## encounter's game-start board effect). Rendered at full resolution and graded like the inn.
##
## Shots (the camera envelope, docs/PERFORMANCE.md section 1): SEATED_FROM looking at Sprat
## (the intro), the same eyes raised to the pavement (the toss), and the play view over the
## board. Nothing is built that none of them sees.

const GutterWorld := preload("res://gutter/gutter_world.gd")
const Urchin := preload("res://gutter/urchin.gd")
const Passerby := preload("res://gutter/passerby.gd")
const Coin := preload("res://gutter/coin.gd")
const GUTTER := "gutter"
const BOARD_STYLE := "battered"
const COIN_TILE := "coin"
const COIN_SIZE := 0.36
const SEATED_FROM := Vector3(0.0, 0.6, 0.86)
const SEATED_AT := Vector3(0.0, 0.34, -0.5)
const TOSS_AT := Vector3(-0.45, 1.3, -1.3)
const INTRO_SECONDS := 1.2
const TO_BOARD_SECONDS := 1.1
const PLAY_PITCH := 65.0
const PLAY_DISTANCE := 0.9
const LEAN_ZOOM := 0.72
const BOARD_CENTRE := Vector3(0.0, ChessSet.SURFACE, 0.0)

@onready var _world: GutterWorld = $Stage/World
@onready var _urchin: Urchin = $Stage/Urchin
@onready var _passerby: Passerby = $Stage/Passerby

var _coin: Coin
var _coin_square := -1
var _tossing := false
var _previous_board_style := ""


func _warm_up() -> void:
	if ShaderWarmup.warmed(GUTTER):
		return
	_build_cover()
	_inspect.prepare_warmup()
	var shot := _camera.transform
	var zoom := _zoom
	# Everything that shows up later, where the seated eyes can see it.
	_passerby.visible = true
	_passerby.position = Vector3(GutterWorld.STOP_X, GutterWorld.WALK_Y, GutterWorld.WALK_Z)
	_coin.visible = true
	_coin.position = _board.square_point(0)
	_camera.transform = _shot(SEATED_FROM, TOSS_AT.lerp(SEATED_AT, 0.5))
	_set_zoom(1.0)
	await ShaderWarmup.warm(_stage, func(done: float) -> void: _cover_bar.value = done * 0.8)
	if not is_inside_tree():
		return
	_camera.transform = _lean_shot()
	_set_zoom(LEAN_ZOOM)
	var squares: int = _match.Width * _match.Height
	_board.mark(0, [1, 2], [2], [3, 4], 5 % squares)
	for frame in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	ShaderWarmup.keep(self, GUTTER)
	_inspect.reset()
	_board.mark(-1, [], [], [])
	_passerby.visible = false
	_coin.visible = false
	_coin_square = -1
	_place_coin()
	_camera.transform = shot
	_set_zoom(zoom)
	_cover_bar.value = 1.0
	var fade := create_tween()
	fade.tween_property(_cover.get_child(0), "modulate:a", 0.0, 0.35)
	fade.tween_callback(_cover.queue_free)


func _place_coin() -> void:
	if not _toss_pending():
		_sync_coin(false)


## Whether the coin is down but not yet seen tossed: the opening position, before any move.
func _toss_pending() -> bool:
	return _match.Ply == 0 and _match.CoinSquare() >= 0 and _coin_square < 0


## Shows the coin where the game has it. A new coin (the board effect just fired) is tossed in
## by the passerby when `animate`; one that's gone with nobody having won (an undo) just goes.
## One a king picked up stays put for _on_finished to hand to the winner.
func _sync_coin(animate: bool) -> void:
	var square: int = _match.CoinSquare()
	if square == _coin_square:
		return
	if square < 0:
		if _match.DeclaredWinner() == "":
			_coin.visible = false
			_coin_square = -1
		return
	_coin_square = square
	_coin.position = _board.square_point(square)
	if animate and not _reduced_motion:
		_toss_coin()
	else:
		_coin.place()


## The gentleman comes along the pavement, stops behind Sprat, and flips the coin onto the
## board; your eyes go up to him and follow the coin back down.
func _toss_coin() -> void:
	_tossing = true
	_match.Busy = true
	_coin.visible = false
	_say("A gentleman stops on the pavement to watch...")
	var stop := Vector3(GutterWorld.STOP_X, GutterWorld.WALK_Y, GutterWorld.WALK_Z)
	_passerby.walk(Vector3(GutterWorld.WALK_FROM_X, GutterWorld.WALK_Y, GutterWorld.WALK_Z), stop)
	var play := _camera.transform
	var zoom := _zoom
	var up := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	up.tween_method(func(t: float) -> void:
		_camera.transform = play.interpolate_with(_shot(SEATED_FROM, TOSS_AT), t)
		_set_zoom(lerpf(zoom, 1.0, t)), 0.0, 1.0, 1.0)
	_urchin.look_at_point(_passerby.global_position + Vector3(0, 1.5, 0), -1.0, 0.8)
	await _passerby.arrived
	if not is_inside_tree():
		return
	_urchin.look_at_point(_passerby.head_position(), -1.0, 0.3)
	_passerby.flick(_board.to_global(_coin.position))
	await _passerby.flicked
	if not is_inside_tree():
		return
	var landing := _coin.position
	_coin.toss(_board.to_local(_passerby.hand_position()))
	# The coin is the stake now: say so while it flies, then back down to the board with it.
	_say("He flips a shilling onto the board! Stand your king on it for a whole turn and it's yours.")
	_urchin.look_at_point(_board.to_global(landing), -1.0, 0.5)
	var raised := _camera.transform
	var down := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	down.tween_method(func(t: float) -> void:
		_camera.transform = raised.interpolate_with(_lean_shot(), t)
		_set_zoom(lerpf(1.0, LEAN_ZOOM, t)), 0.0, 1.0, 1.1)
	_passerby.walk_off(Vector3(GutterWorld.WALK_TO_X, GutterWorld.WALK_Y, GutterWorld.WALK_Z))
	await _coin.settled
	if not is_inside_tree():
		return
	# Sprat glances at where it lies and back to the board: then it's your move.
	await get_tree().create_timer(_urchin.look_at_point(_board.to_global(landing), 0.0, 0.3)).timeout
	if not is_inside_tree():
		return
	_tossing = false
	_match.Busy = false
	_say_turn()


func _finish_encounter(winner: String) -> void:
	var by_coin: bool = _match.DeclaredWinner() != ""
	var coin_left := _coin.visible and _coin_square >= 0
	var line: String
	match winner:
		"player":
			line = "Sprat can't touch your king. The shilling's yours." if by_coin \
				else "You take Sprat's king." + (" The shilling's yours too." if coin_left else "")
		"enemy":
			line = "Sprat's king held the shilling. He pockets it." if by_coin \
				else "Sprat takes your king." + (" And the shilling." if coin_left else "")
		"timeout":
			line = "Your time is up. The night is over."
		_:
			line = "A draw." + (" Neither of you gets the shilling." if coin_left else "")
	_say(line)
	if not coin_left or winner not in ["player", "enemy"]:
		if winner == "enemy":
			_urchin.cheer()
		elif winner == "player":
			_urchin.sulk()
		return
	if winner == "enemy":
		_urchin.snatch(_coin.global_position)
		await get_tree().create_timer(0.24).timeout
		if not is_inside_tree():
			return
		_coin.snatch(_board.to_local(_urchin.hand_position()), 0.3)
		await _coin.taken
		_urchin.cheer()
	else:
		# Into your pocket: down past the bottom of the view.
		var pocket := _camera.global_transform * Vector3(0.12, -0.45, -0.35)
		_coin.snatch(_board.to_local(pocket), 0.5)
		_urchin.look_at_point(_coin.global_position, 0.6)
		await _coin.taken
		_urchin.sulk()
	_coin_square = -1


func _show_tiles() -> void:
	_board.show_tiles(_match.Tiles().filter(func(entry: Dictionary) -> bool:
		return entry.get("id", "") != COIN_TILE))


func _describe(square: int) -> String:
	var text: String = _match.Describe(square)
	return text.replace("Coin", "The shilling: a king that starts its turn here wins it") if square == _coin_square else text


func _say_turn() -> void:
	if not _playing or _tossing or not _match.IsPlayerTurn():
		return
	var check: bool = _match.CheckedKing() >= 0
	if _match.CoinHolder() == "enemy":
		_say("Sprat's king is on the shilling! Take it now, or he wins.")
	elif _coin_square >= 0:
		_say("Check! Your move. The shilling's still there." if check \
			else "Your move. Hold the shilling with your king for a turn to take it.")
	else:
		_say("Check. Your move." if check else "Your move.")


static func _lean_shot() -> Transform3D:
	var pitch := deg_to_rad(PLAY_PITCH)
	var eye := BOARD_CENTRE + Vector3(0, sin(pitch), cos(pitch)) * PLAY_DISTANCE
	return _shot(eye, BOARD_CENTRE)


func _build_encounter() -> void:
	_world.build()
	_world.set_reduced_motion(_reduced_motion)
	_urchin.set_reduced_motion(_reduced_motion)
	_urchin.build()
	_urchin.position = GutterWorld.URCHIN_SEAT
	_passerby.build()
	# The battered board, on the cobbles. The style is static on ChessSet: put it back on exit.
	_previous_board_style = ChessSet.board_style
	ChessSet.board_style = BOARD_STYLE
	_board = ChessSet.new()
	_world.add_child(_board)


func _board_ready() -> void:
	_coin = Coin.new()
	_board.add_child(_coin)
	_coin.build(_board.square * COIN_SIZE)
	_coin.visible = false
	_place_coin()


func _start_encounter() -> void:
	var intro := not (_reduced_motion or skip_intro)
	if intro:
		_camera.transform = _shot(SEATED_FROM, SEATED_AT)
	else:
		_set_zoom(LEAN_ZOOM)
		_camera.transform = _lean_shot()
	await _warm_up()
	if not is_inside_tree():
		return
	if prewarm:
		prewarmed.emit()
		return
	if intro:
		# Sprat looks up at you over the board: your move.
		_urchin.look_at_point(_camera.global_position, 0.5)
		await get_tree().create_timer(INTRO_SECONDS).timeout
		if not is_inside_tree():
			return
		if _toss_pending():
			# The toss carries your eyes from Sprat up to the gentleman and down to the board.
			_begin_play()
			return
		var from := _camera.transform
		var tween := create_tween()
		tween.tween_method(func(t: float) -> void:
			_camera.transform = from.interpolate_with(_lean_shot(), t)
			_set_zoom(lerpf(1.0, LEAN_ZOOM, t)),
			0.0, 1.0, TO_BOARD_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_callback(_begin_play)
	else:
		_begin_play()


func _release_encounter() -> void:
	ChessSet.board_style = _previous_board_style


func _play_started() -> void:
	if _toss_pending():
		_sync_coin(true)


func _thinking_text() -> String:
	return "Your king's on the shilling. Sprat has one move to shift it..." if _match.CoinHolder() == "player" else "Sprat chews his lip over his move..."


func _before_move(from: int, _to: int, by_enemy: bool) -> void:
	if by_enemy:
		_urchin.reach(_board.to_global(_board.square_point(from)))
		await get_tree().create_timer(Urchin.REACH_SECONDS).timeout


func _after_move() -> void:
	_sync_coin(true)


func _after_refresh() -> void:
	_sync_coin(false)


func _scene_allows_input() -> bool:
	return not _tossing

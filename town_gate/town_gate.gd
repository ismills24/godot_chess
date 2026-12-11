extends "res://common/encounter.gd"
## The town gate: the gate guard has set out a round table on the pavement before the town's
## red sandstone gatehouse, and plays you at chess there. (run/prototype.json, "town-gate".)
##
## Shots (the camera envelope, docs/PERFORMANCE.md section 1): your seat looking at the guard
## and the gate behind him (the intro, as he looks up and nods), and the play view over the
## board. The world builds nothing that neither sees.

const TownGateWorld := preload("res://town_gate/town_gate_world.gd")
const GateGuard := preload("res://town_gate/gate_guard.gd")
const TOWN_GATE := "town_gate"
const INTRO_SECONDS := 1.5
const TO_BOARD_SECONDS := 1.3
const PLAY_PITCH := 65.0
const PLAY_DISTANCE := 0.9
const LEAN_ZOOM := 0.72

@onready var _world: TownGateWorld = $Stage/World

var _guard: GateGuard


func _build_encounter() -> void:
	_world.build()
	_world.set_reduced_motion(_reduced_motion)
	_guard = GateGuard.new()
	_world.add_child(_guard)
	_guard.position = TownGateWorld.guard_seat()
	_guard.rest_arm = TownGateWorld.GUARD_REST_ARM
	_guard.rest_wrist = TownGateWorld.GUARD_REST_WRIST
	_guard.build(TownGateWorld.SEAT_HEIGHT)
	_guard.set_reduced_motion(_reduced_motion)
	_board = ChessSet.new()
	_board.gate_finish = _world.gate_finish()
	_board.position = TownGateWorld.board_at()
	_world.add_child(_board)


func _warm_up() -> void:
	if ShaderWarmup.warmed(TOWN_GATE):
		return
	_build_cover()
	_inspect.prepare_warmup()
	var shot := _camera.transform
	var zoom := _zoom
	_camera.transform = _seated_shot()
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
	ShaderWarmup.keep(self, TOWN_GATE)
	_inspect.reset()
	_board.mark(-1, [], [], [])
	_camera.transform = shot
	_set_zoom(zoom)
	_cover_bar.value = 1.0
	var fade := create_tween()
	fade.tween_property(_cover.get_child(0), "modulate:a", 0.0, 0.35)
	fade.tween_callback(_cover.queue_free)


func _start_encounter() -> void:
	var intro := not (_reduced_motion or skip_intro)
	if intro:
		_camera.transform = _seated_shot()
	else:
		_set_zoom(LEAN_ZOOM)
		_camera.transform = _lean_shot()
	await _warm_up()
	if not is_inside_tree():
		return
	if prewarm:
		prewarmed.emit()
		return
	if not intro:
		_begin_play()
		return
	# He looks up from the board at you, nods you down, and goes back to it: your move.
	_guard.look_at_target(_camera)
	await get_tree().create_timer(0.8).timeout
	if not is_inside_tree():
		return
	_guard.nod()
	await get_tree().create_timer(INTRO_SECONDS - 0.8).timeout
	if not is_inside_tree():
		return
	_guard.settle()
	var from := _camera.transform
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		_camera.transform = from.interpolate_with(_lean_shot(), t)
		_set_zoom(lerpf(1.0, LEAN_ZOOM, t)),
		0.0, 1.0, TO_BOARD_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_begin_play)


func _thinking_text() -> String:
	return "The guard considers the board..."


func _before_move(from: int, _to: int, by_enemy: bool) -> void:
	if by_enemy:
		_guard.reach(_board.to_global(_board.square_point(from)))
		await get_tree().create_timer(GateGuard.REACH_SECONDS).timeout


## The first game is a race: the guards have no king, yours has to reach the gate.
func _say_turn() -> void:
	if _playing and not _finished and _match.IsPlayerTurn() and _match.Stage() == 0 and _match.CheckedKing() < 0:
		_say("Your move. Get your king to the gate (the gold squares).")
	else:
		super()


func _before_game(_stage: int) -> void:
	_say("Your king is through the gate! The guards fall back...")
	await get_tree().create_timer(1.2).timeout


func _game_started(_stage: int) -> void:
	_say("The captain of the gate steps out with his men. Take his king. Your move.")


func _finish_encounter(winner: String) -> void:
	_say({"player": "You take the captain's king. The guards stand aside and wave you into town.",
		"enemy": "The guard takes your king. The gate stays shut to you.",
		"timeout": "Your time is up. The night is over."}.get(winner, "A draw. The guard shrugs."))


## Your eyes on the guard, the gate behind him.
func _seated_shot() -> Transform3D:
	var head := TownGateWorld.guard_seat() + Vector3(0, 1.25, 0)
	return _shot(TownGateWorld.seat_eye(), head.lerp(TownGateWorld.board_at(), 0.25))


static func _lean_shot() -> Transform3D:
	var pitch := deg_to_rad(PLAY_PITCH)
	var centre := TownGateWorld.board_at() + Vector3(0, ChessSet.SURFACE, 0)
	return _shot(centre + Vector3(0, sin(pitch), cos(pitch)) * PLAY_DISTANCE, centre)

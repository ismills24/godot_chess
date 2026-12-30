extends "res://common/encounter.gd"
## The inn: you're seated on a stool at the bar of THE HANGING PAWN. The bartender turns round
## with the board and sets it down in front of you, then you lean in over it to play him: a game
## of chess on the counter, your White against his Black. Rendered at full resolution, graded
## like the menu's pixel finish.

const InnWorld := preload("res://inn/inn_world.gd")
const Bartender := preload("res://inn/bartender.gd")
const InnAmbience := preload("res://inn/inn_ambience.gd")
const INN := "inn"
const SERVE_AFTER := 0.3
const TO_BOARD_SECONDS := 1.1
const FOLLOW_RATE := 5.0
const PLAY_FROM := Vector3(InnWorld.BAR_STOOL_AT.x - 0.2, 1.62, InnWorld.BAR_STOOL_AT.z)
const PLAY_PITCH := 65.0
const PLAY_DISTANCE := 0.9
const BOARD_CENTRE := Vector3(InnWorld.BAR_BOARD_AT.x - 0.015, InnWorld.BAR_BOARD_AT.y + 0.03, InnWorld.BAR_BOARD_AT.z)
const LEAN_ZOOM := 0.72
const REACH_SECONDS := 0.28
const MUG_LIP := Vector3(0, 0.27, 0)
const BEER_TILE := "slippery"

@onready var _world: InnWorld = $Stage/World
@onready var _bartender: Bartender = $Stage/Bartender

var _watching := false
var _gaze := Vector3.ZERO
var _pending_beer: Array = []
var _drinking := false
var _board_light: OmniLight3D
var _ambience: InnAmbience


func _process(delta: float) -> void:
	if _watching:
		# The eyes follow the bartender as he brings the board.
		_gaze = _gaze.lerp(_bartender.head_position(), 1.0 - exp(-FOLLOW_RATE * delta))
		_camera.transform = _shot(PLAY_FROM, _gaze)


func _on_served() -> void:
	_watching = false
	_bartender.fold_arms()
	_ambience.focus(TO_BOARD_SECONDS)
	var from := _camera.transform
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		_camera.transform = from.interpolate_with(_lean_shot(), t)
		_set_zoom(lerpf(1.0, LEAN_ZOOM, t)),
		0.0, 1.0, TO_BOARD_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_begin_play)


## Compiles every shader the encounter will use before any of it is seen, behind a cover:
## the room and the bartender from the stool, then the play view (the board on the counter,
## a move marked, beer spilled on it). The Compatibility renderer compiles a
## shader the first time it's drawn, stalling that frame, and for the inn that adds up to
## seconds of stalls through the intro and again as play begins; done here, the intro and the
## game then run smoothly.
func _warm_up() -> void:
	if ShaderWarmup.warmed(INN) and not prewarm:
		# Already compiled this session (at launch, or an earlier visit): nothing to wait for.
		return
	_build_cover()
	_inspect.prepare_warmup()
	await ShaderWarmup.warm(_stage, func(done: float) -> void: _cover_bar.value = done * 0.9)
	if not is_inside_tree():
		return
	var shot := _camera.transform
	var held := _board.transform
	_board.position = InnWorld.BAR_BOARD_AT
	_board.rotation.y = -PI * 0.5
	_camera.transform = _lean_shot()
	var squares: int = _match.Width * _match.Height
	_board.mark(0, [1, 2], [2], [3, 4], 5 % squares)
	_board.show_tiles(_match.Tiles() + [{"square": 6 % squares, "name": "", "color": Color.ORCHID}])
	var beer: Node3D = _board.beer()
	_board.spill_beer([7 % squares], true, _world.keeper_mug.global_position + MUG_LIP)
	# The puddle, and drops of beer and foam in the air: every one of the spill's shaders is drawn
	# within a moment, long before it settles.
	await get_tree().create_timer(0.15).timeout
	for frame in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	# So the next visit this session finds them compiled.
	ShaderWarmup.keep(self, INN)
	_inspect.reset()
	_board.dry_beer([7 % squares], false)
	beer.stop_drops()
	_board.mark(-1, [], [], [])
	_show_tiles()
	_board.transform = held
	_camera.transform = shot
	_cover_bar.value = 1.0
	var fade := create_tween()
	fade.tween_property(_cover.get_child(0), "modulate:a", 0.0, 0.35)
	fade.tween_callback(_cover.queue_free)


## Scene-specific tile presentation: beer is poured by the bartender.
func _show_tiles() -> void:
	var tiles: Array = _match.Tiles()
	if _playing:
		var shown: Array = _board.beer_squares()
		for entry: Dictionary in tiles:
			var square := int(entry["square"])
			if entry.get("id", "") == BEER_TILE and square not in shown and square not in _pending_beer:
				_pending_beer.append(square)
		if not _pending_beer.is_empty() and not _drinking:
			_spill_from_mug()
	_board.show_tiles(tiles.filter(func(entry: Dictionary) -> bool:
		return not (entry.get("id", "") == BEER_TILE and int(entry["square"]) in _pending_beer)))


## He drinks, slams the mug down and the beer in `_pending_beer` slops out of it onto the board.
## Play carries on meanwhile: he makes his move with his other hand, and yours isn't held up.
func _spill_from_mug() -> void:
	_drinking = true
	_bartender.drink(_world.keeper_mug, true)
	await _bartender.mug_down
	# Only what's still slippery (an undo may have taken some back).
	var live: Array = _match.Tiles().filter(func(entry: Dictionary) -> bool:
		return entry.get("id", "") == BEER_TILE).map(func(entry: Dictionary) -> int: return int(entry["square"]))
	var squares := _pending_beer.filter(func(square: int) -> bool: return square in live)
	_pending_beer.clear()
	_board.spill_beer(squares, true, _world.keeper_mug.global_position + MUG_LIP)
	_show_tiles()
	await _bartender.drank
	_drinking = false


func _finish_encounter(winner: String) -> void:
	var line: String = {
		"player": "You take his king. The bartender tips his hat to you.",
		"enemy": "He takes your king. The bartender wins.",
		"timeout": "Your time is up. The night is over.",
	}.get(winner, "A draw.")
	_say(line)
	_ambience.release()


func _add_board_light() -> void:
	_board_light = OmniLight3D.new()
	_board_light.light_color = Color("ffc890")
	_board_light.omni_range = 1.1
	_board_light.omni_attenuation = 1.4
	_board_light.shadow_enabled = false
	_board_light.position = InnWorld.BAR_BOARD_AT + Vector3(-0.25, 0.55, 0)
	_board_light.light_energy = 0.001
	_world.add_child(_board_light)


## The inn's authored play shot.
static func _lean_shot() -> Transform3D:
	var pitch := deg_to_rad(PLAY_PITCH)
	var eye := BOARD_CENTRE + Vector3(-cos(pitch), sin(pitch), 0) * PLAY_DISTANCE
	return _shot(eye, BOARD_CENTRE)


func _build_encounter() -> void:
	_world.build()
	_bartender.build(InnWorld.BARTENDER_POST, -PI * 0.5, InnWorld.BAR_BOARD_AT, InnWorld.BOARD_SHELF_Y)
	# The game decides the board's size and what stands on it before he brings it over.
	_board = _bartender.board()
	_world.set_reduced_motion(_reduced_motion)
	_bartender.set_reduced_motion(_reduced_motion)
	_world.player_stool.position = InnWorld.BAR_STOOL_AT
	_add_board_light()


## He brings the board over to the counter; the case is already there, by the player.
func _case_home() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -PI * 0.5), InnWorld.BAR_BOARD_AT)


func _start_encounter() -> void:
	var intro := not (_reduced_motion or skip_intro)
	if intro:
		# Already on the stool, watching his back; he turns round with the board.
		_gaze = _bartender.head_position()
		_camera.transform = _shot(PLAY_FROM, _gaze)
	else:
		_bartender.serve(true)
		_zoom = LEAN_ZOOM
		_camera.transform = _lean_shot()
		_frame_stage()
		_bartender.fold_arms(0.0)
	await _warm_up()
	if not is_inside_tree():
		return
	if prewarm:
		prewarmed.emit()
		return
	_ambience = InnAmbience.new()
	add_child(_ambience)
	_ambience.start()
	if intro:
		_watching = true
		_bartender.served.connect(_on_served)
		get_tree().create_timer(SERVE_AFTER).timeout.connect(_bartender.serve)
	else:
		_ambience.focus(0.0)
		_begin_play()


func _play_started() -> void:
	create_tween().tween_property(_board_light, "light_energy", 0.9, 0.8)


func _thinking_text() -> String:
	return "The bartender considers his move..."


func _before_move(_from: int, _to: int, by_enemy: bool) -> void:
	if by_enemy:
		_bartender.reach()
		await get_tree().create_timer(REACH_SECONDS).timeout


func _scene_allows_inspect() -> bool:
	return not _drinking

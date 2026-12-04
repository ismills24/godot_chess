extends Node3D
## The inn: you're seated on a stool at the bar of THE HANGING PAWN. The bartender turns round
## with the board and sets it down in front of you, then you lean in over it to play him: a game
## of chess on the counter, your White against his Black. Rendered at full resolution, graded
## like the menu's pixel finish.

const InnWorld := preload("res://inn/inn_world.gd")
const Bartender := preload("res://inn/bartender.gd")
const ChessSet := preload("res://inn/chess_set.gd")
const InnMatch := preload("res://inn/InnMatch.cs")
const SharpLayer := preload("res://common/sharp_layer.gd")
const RunClock := preload("res://common/run_clock.gd")
const ShaderWarmup := preload("res://common/shader_warmup.gd")
const InnAmbience := preload("res://inn/inn_ambience.gd")
## The inn's name with ShaderWarmup.
const INN := "inn"
const MENU_SCENE := "res://menu/MainMenu.tscn"
const SETTINGS_FILE := "user://menu_settings.cfg"
const FPS_CAP := 60
## Seated, he turns round with the board this long after the encounter opens.
const SERVE_AFTER := 0.3
## Once it's down you lean in over the board to play, looking down on it so every square reads.
const TO_BOARD_SECONDS := 1.1
## How quickly the eyes catch up with him as he moves.
const FOLLOW_RATE := 5.0
const PLAY_FROM := Vector3(InnWorld.BAR_STOOL_AT.x - 0.2, 1.62, InnWorld.BAR_STOOL_AT.z)
## The play view looks down on the board's centre from PLAY_PITCH degrees (90 straight
## down, 0 level), PLAY_DISTANCE away, close enough that the board fills most of the screen.
const PLAY_PITCH := 65.0
const PLAY_DISTANCE := 0.9
const BOARD_CENTRE := Vector3(InnWorld.BAR_BOARD_AT.x - 0.015, InnWorld.BAR_BOARD_AT.y + 0.03, InnWorld.BAR_BOARD_AT.z)
const LEAN_ZOOM := 0.72
## User arg (after "--") that gives your side to an AI too, for unattended test renders.
const AUTOPLAY_ARG := "--inn-autoplay"
## How long the bartender's hand takes to get to his piece.
const REACH_SECONDS := 0.28
## He drinks whenever the beer-spill board effect fires: a pull from his mug with his left hand
## while his right plays on, then he slams it down and beer slops out of it onto the squares that
## turned Slippery. The game never waits for it.
## The lip of his mug, above where it stands (inn_world.gd builds it at size 2: 0.26 tall).
const MUG_LIP := Vector3(0, 0.27, 0)
## The tile id the beer spill leaves.
const BEER_TILE := "slippery"

@export var skip_intro := false
## Built only to compile the inn's shaders ahead of time (main menu, at launch): warms up behind
## its cover, emits prewarmed, and goes no further. The owner frees it.
var prewarm := false

signal prewarmed

@onready var _stage: SubViewport = $Stage
@onready var _camera: Camera3D = $Stage/Camera
@onready var _world: InnWorld = $Stage/World
@onready var _bartender: Bartender = $Stage/Bartender

var _previous_fps_cap := 0
var _base_fov := 50.0
## Narrows the view for the play shot: 1 while watching him serve, LEAN_ZOOM over the board.
var _zoom := 1.0
var _reduced_motion := false
## While watching the bartender bring the board: where the eyes are on him.
var _watching := false
var _gaze := Vector3.ZERO
## The game on the counter, once you've leaned in to play.
var _match: Node
var _board: Node3D
var _hud: CanvasLayer
var _status: Label
## What's under the cursor (the piece and its abilities, a special square).
var _hint: Label
## Whether you're seated and the game takes input (the match exists from the start, so the
## board he serves already has the game's size and armies on it).
var _playing := false
var _undo_button: Button
var _leave_button: Button
## Your picked-up piece's square, where it can go and which of those are captures; the
## last move's squares.
var _chosen := -1
var _reach: Array = []
var _threat: Array = []
var _last: Array = []
## Slippery squares the game already has that he hasn't poured out of his mug yet.
var _pending_beer: Array = []
var _drinking := false
## The board and pieces drawn at full resolution over the pixel stage (common/sharp_layer.gd),
## set up behind the opening cover and revealed once you lean in to play.
var _sharp: Node
## The candle-warm light hung over the board while you play; there from the start (barely lit
## until play) so the lights reaching the board, and so its shaders, never change.
var _board_light: OmniLight3D
## Covers the screen while the scene's shaders compile (see _warm_up).
var _cover: CanvasLayer
var _cover_bar: ProgressBar
## The room's sound: fire and crowd, the crowd muffled while you play (inn_ambience.gd).
## Never built for a prewarm, so the menu stays quiet.
var _ambience: InnAmbience


func _ready() -> void:
	_previous_fps_cap = Engine.max_fps
	if _previous_fps_cap == 0 or _previous_fps_cap > FPS_CAP:
		Engine.max_fps = FPS_CAP
	($Display.material as ShaderMaterial).set_shader_parameter("stage_texture", _stage.get_texture())
	_base_fov = _camera.fov
	var config := ConfigFile.new()
	if config.load(SETTINGS_FILE) == OK:
		_reduced_motion = config.get_value("display", "reduced_motion", false) == true
	_world.build()
	_bartender.build(InnWorld.BARTENDER_POST, -PI * 0.5, InnWorld.BAR_BOARD_AT, InnWorld.BOARD_SHELF_Y)
	# The game decides the board's size and what stands on it before he brings it over.
	_board = _bartender.board()
	_match = InnMatch.new()
	add_child(_match)
	_match.Begin(false)
	_board.resize(_match.Width, _match.Height)
	_board.show_pieces(_match.Pieces(), false)
	_show_tiles()
	_world.set_reduced_motion(_reduced_motion)
	_bartender.set_reduced_motion(_reduced_motion)
	_world.player_stool.position = InnWorld.BAR_STOOL_AT
	get_viewport().size_changed.connect(_frame_stage)
	_frame_stage()
	_add_board_light()
	_sharp = SharpLayer.new()
	_sharp.setup(_stage, _camera, $Display)
	add_child(_sharp)
	# The opponent's arm still shows over the sharp board when it reaches across.
	_sharp.punch_through(_bartender, _board)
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


func _process(delta: float) -> void:
	if _watching:
		# The eyes follow the bartender as he brings the board.
		_gaze = _gaze.lerp(_bartender.head_position(), 1.0 - exp(-FOLLOW_RATE * delta))
		_camera.transform = _shot(PLAY_FROM, _gaze)


func _exit_tree() -> void:
	Engine.max_fps = _previous_fps_cap


func _unhandled_input(event: InputEvent) -> void:
	if prewarm:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _playing:
			_match.Leave()
		elif get_parent().has_method("LeaveEncounter"):
			get_parent().LeaveEncounter()
		else:
			get_tree().change_scene_to_file(MENU_SCENE)
		return
	if not _playing:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		_click(_square_under(event.position))
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_chosen = -1
		_refresh_marks()
	elif event is InputEventMouseMotion:
		# A hand over anything you can pick up or move to.
		var square := _square_under(event.position)
		var live: bool = square >= 0 and (square in _reach or _match.IsMine(square))
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if live else Input.CURSOR_ARROW)
		if _hint:
			_hint.text = _match.Describe(square)


func _frame_stage() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / maxf(viewport_size.y, 1.0)
	# Full window resolution, to match the sharp board and pieces drawn over it.
	_stage.size = Vector2i(viewport_size.round()).max(Vector2i(2, 2))
	_camera.fov = maxf(_base_fov, rad_to_deg(2.0 * atan(0.75 / maxf(aspect, 0.5)))) * _zoom


## Once the board is down: look down at it and lean in, and the game begins. He stands back
## and folds his arms.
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
## the room and the bartender from the stool, then the play view (the board on the counter
## drawn sharp, a move marked, beer spilled on it). The Compatibility renderer compiles a
## shader the first time it's drawn, stalling that frame, and for the inn that adds up to
## seconds of stalls through the intro and again as play begins; done here, the intro and the
## game then run smoothly.
func _warm_up() -> void:
	if ShaderWarmup.warmed(INN) and not prewarm:
		# Already compiled this session (at launch, or an earlier visit): nothing to wait for.
		_sharp.hold(_board)
		return
	_build_cover()
	await ShaderWarmup.warm(_stage, func(done: float) -> void: _cover_bar.value = done * 0.9)
	if not is_inside_tree():
		return
	var shot := _camera.transform
	var held := _board.transform
	_board.position = InnWorld.BAR_BOARD_AT
	_board.rotation.y = -PI * 0.5
	_camera.transform = _lean_shot()
	_sharp.warm(_board)
	var squares: int = _match.Width * _match.Height
	_board.mark(0, [1, 2], [2], [3, 4], 5 % squares)
	_board.show_tiles(_match.Tiles() + [{"square": 6 % squares, "name": "", "color": Color.ORCHID}])
	var beer: Node3D = _board.beer()
	_board.spill_beer([7 % squares], true, _world.keeper_mug.global_position + MUG_LIP)
	await beer.settled
	for frame in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	# So the next visit this session finds them compiled.
	ShaderWarmup.keep(self, INN)
	_board.dry_beer([7 % squares], false)
	_board.mark(-1, [], [], [])
	_show_tiles()
	_sharp.hold(_board)
	_board.transform = held
	_camera.transform = shot
	_cover_bar.value = 1.0
	var fade := create_tween()
	fade.tween_property(_cover.get_child(0), "modulate:a", 0.0, 0.35)
	fade.tween_callback(_cover.queue_free)


## A dark card over everything while the shaders compile, with the inn's name and a thin bar.
func _build_cover() -> void:
	_cover = CanvasLayer.new()
	_cover.layer = 100
	add_child(_cover)
	var card := ColorRect.new()
	card.color = Color("0b0807")
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(card)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Georgia", "Liberation Serif", "Noto Serif", "DejaVu Serif"])
	font.font_weight = 700
	var title := Label.new()
	title.text = "PREPARING THE NIGHT" if prewarm else "THE HANGING PAWN"
	title.add_theme_font_override("font", font)
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color("d8b878"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	title.offset_left = -400
	title.offset_right = 400
	title.offset_top = -40
	title.offset_bottom = 4
	card.add_child(title)
	_cover_bar = ProgressBar.new()
	_cover_bar.show_percentage = false
	_cover_bar.max_value = 1.0
	_cover_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_cover_bar.offset_left = -160
	_cover_bar.offset_right = 160
	_cover_bar.offset_top = 24
	_cover_bar.offset_bottom = 30
	var track := StyleBoxFlat.new()
	track.bg_color = Color("2a1d14")
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("c8903c")
	_cover_bar.add_theme_stylebox_override("background", track)
	_cover_bar.add_theme_stylebox_override("fill", fill)
	card.add_child(_cover_bar)


## Starts the game on the served board: your White, the bartender's Black.
func _begin_play() -> void:
	create_tween().tween_property(_board_light, "light_energy", 0.9, 0.8)
	# The board and pieces in play, drawn at full resolution over the pixel stage.
	_sharp.reveal(_board)
	_match.connect("Moved", _on_moved)
	_match.connect("Thinking", func() -> void:
		_say("The bartender considers his move...")
		_undo_button.disabled = true
		_leave_button.disabled = true)
	_match.connect("Finished", _on_finished)
	_match.connect("Refreshed", _on_refreshed)
	_match.connect("Failed", func(message: String) -> void:
		_on_refreshed()
		_say(message))
	if AUTOPLAY_ARG in OS.get_cmdline_user_args():
		_match.Begin(true)
	_board.show_pieces(_match.Pieces(), false)
	_playing = true
	_build_hud()
	# At the board now: the run clock runs on your turns.
	_match.StartClock()
	_say("Your move.")


func _on_refreshed() -> void:
	_board.show_pieces(_match.Pieces(), false)
	_show_tiles()
	_chosen = -1
	_refresh_marks()
	_undo_button.disabled = not _match.CanUndo()
	_leave_button.disabled = false
	if _match.IsPlayerTurn():
		_say("Check. Your move." if _match.CheckedKing() >= 0 else "Your move.")


func _on_moved(from: int, to: int, by_bartender: bool) -> void:
	if by_bartender:
		# His piece moves as his hand gets to it.
		_bartender.reach()
		await get_tree().create_timer(REACH_SECONDS).timeout
	_board.show_pieces(_match.Pieces())
	_show_tiles()
	_last = [from, to]
	_chosen = -1
	_refresh_marks()
	var check: int = _match.CheckedKing()
	if _match.IsPlayerTurn():
		_say("Check. Your move." if check >= 0 else "Your move.")


## Shows the game's special squares, except Slippery ones that just appeared during play: those
## are held back until the bartender has had his drink and slops them out of his mug.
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


func _on_finished(winner: String) -> void:
	var line: String = {
		"player": "You take his king. The bartender tips his hat to you.",
		"bartender": "He takes your king. The bartender wins.",
		"timeout": "Your time is up. The night is over.",
	}.get(winner, "A draw.")
	_say(line)
	_ambience.release()
	_leave_button.text = "Return to map"
	_leave_button.disabled = false
	_undo_button.disabled = true


func _click(square: int) -> void:
	if not _match.IsPlayerTurn():
		return
	if _chosen >= 0 and square in _reach:
		var from := _chosen
		_chosen = -1
		_match.TryMove(from, square)
		return
	if square >= 0 and square != _chosen and _match.IsMine(square):
		_chosen = square
		_reach = Array(_match.Targets(square))
		_threat = _reach.filter(func(to: int) -> bool: return _match.IsCapture(square, to))
	else:
		_chosen = -1
	_refresh_marks()


func _refresh_marks() -> void:
	if _chosen < 0:
		_reach = []
		_threat = []
	_board.mark(_chosen, _reach, _threat, _last, _match.CheckedKing())


## The board square under `point` (window pixels), or -1: a ray from the camera through the
## same spot of the low-res stage, onto the board's surface.
func _square_under(point: Vector2) -> int:
	var window := get_viewport().get_visible_rect().size
	var on_stage := point / window * Vector2(_stage.size)
	var origin := _camera.project_ray_origin(on_stage)
	var along := _camera.project_ray_normal(on_stage)
	var surface := _board.global_position.y + ChessSet.SURFACE
	if absf(along.y) < 0.0001:
		return -1
	var hit := origin + along * ((surface - origin.y) / along.y)
	return _board.square_index_at(_board.to_local(hit))


## A low candle-warm light hung over the board while you play, so both sides' pieces read.
## Barely lit until play begins (_begin_play brings it up).
func _add_board_light() -> void:
	_board_light = OmniLight3D.new()
	_board_light.light_color = Color("ffc890")
	_board_light.omni_range = 1.1
	_board_light.omni_attenuation = 1.4
	_board_light.shadow_enabled = false
	_board_light.position = InnWorld.BAR_BOARD_AT + Vector3(-0.25, 0.55, 0)
	_board_light.light_energy = 0.001
	_world.add_child(_board_light)


## A single line of text low on the screen saying whose move it is.
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)
	var actions := HBoxContainer.new()
	actions.position = Vector2(22, 42)
	actions.add_theme_constant_override("separation", 12)
	_hud.add_child(actions)
	_undo_button = Button.new()
	_undo_button.text = "Undo move"
	_undo_button.disabled = not _match.CanUndo()
	_undo_button.pressed.connect(func() -> void: _match.Undo())
	actions.add_child(_undo_button)
	_leave_button = Button.new()
	_leave_button.text = "Concede and leave"
	_leave_button.pressed.connect(func() -> void: _match.Leave())
	actions.add_child(_leave_button)
	if get_parent().has_method("SaveNow"):
		var save := Button.new()
		save.text = "Save run"
		save.pressed.connect(func() -> void: get_parent().SaveNow())
		actions.add_child(save)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Georgia", "Liberation Serif", "Noto Serif", "DejaVu Serif"])
	font.font_weight = 700
	var clock := RunClock.new()
	clock.track(_match)
	_hud.add_child(clock)
	_status = Label.new()
	_status.add_theme_font_override("font", font)
	_status.add_theme_font_size_override("font_size", 26)
	_status.add_theme_color_override("font_color", Color("f0d6a0"))
	_status.add_theme_color_override("font_outline_color", Color("140c08"))
	_status.add_theme_constant_override("outline_size", 8)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_status.offset_left = -500
	_status.offset_right = 500
	_status.offset_top = -64
	_status.offset_bottom = -28
	_status.modulate.a = 0.0
	_hud.add_child(_status)
	_hint = _status.duplicate()
	_hint.add_theme_font_size_override("font_size", 20)
	_hint.add_theme_color_override("font_color", Color("d8c8a8"))
	_hint.offset_top = -100
	_hint.offset_bottom = -68
	_hint.text = ""
	_hud.add_child(_hint)
	create_tween().tween_property(_hint, "modulate:a", 1.0, 0.6)
	create_tween().tween_property(_status, "modulate:a", 1.0, 0.6)


func _say(text: String) -> void:
	if _status:
		_status.text = text


func _set_zoom(zoom: float) -> void:
	_zoom = zoom
	_frame_stage()


## Over the board to play: from your side of it, PLAY_PITCH degrees down onto its centre.
static func _lean_shot() -> Transform3D:
	var pitch := deg_to_rad(PLAY_PITCH)
	var eye := BOARD_CENTRE + Vector3(-cos(pitch), sin(pitch), 0) * PLAY_DISTANCE
	return _shot(eye, BOARD_CENTRE)


static func _shot(from: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, from).looking_at(at, Vector3.UP)

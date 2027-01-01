extends Node3D
## Common encounter lifecycle. Inherit Encounter.tscn and override the presentation hooks,
## never _ready/input/HUD plumbing. A bare inherited scene is already a playable encounter.

const BoardInspect := preload("res://common/board_inspect.gd")
const ChessSet := preload("res://inn/chess_set.gd")
const InnMatch := preload("res://inn/InnMatch.cs")
const RunClock := preload("res://common/run_clock.gd")
const SpellSlot := preload("res://common/spell_slot.gd")
const SpellCharge := preload("res://common/spell_charge.gd")
const ShaderWarmup := preload("res://common/shader_warmup.gd")
const PieceCase := preload("res://common/piece_case.gd")
const MENU_SCENE := "res://menu/MainMenu.tscn"
const AudioSettings := preload("res://common/audio_settings.gd")
const FPS_CAP := 60
## Encounter sound (the inn's fire and crowd, the gutter's coin...). Off: every encounter is silent;
## your volume setting comes back when you leave.
const SOUND_ENABLED := false

@export var skip_intro := false
@export var preview_kind := "bartender"
@export_file("*.json") var preview_config := "res://run/prototype.json"
@export var autoplay_arg := ""
@export var encounter_title := "CHESS"
@export var status_color := Color("e8e0c8")
@export var hint_color := Color("c8c4b0")
@export var outline_color := Color("0a0c0e")
@export var status_half_width := 560.0
## Where the piece case stands, from its default spot along the board's left edge (board units and
## axes). Set it on a scene whose camera doesn't take that spot in.
@export var case_offset := Vector3.ZERO
## The case's size against the one it's modelled at (common/piece_case.gd), for a scene with less room.
@export var case_size := 0.39
## Where the enemy's case stands, from its default spot along the board's right edge at the
## opponent's end (board units and axes). It is as big as the player's (case_size).
@export var enemy_case_offset := Vector3.ZERO
@export var cover_color := Color("080a0c")
@export var cover_title_color := Color("c9d2c8")
@export var cover_track_color := Color("1c2226")
@export var cover_fill_color := Color("d8c79a")

var prewarm := false
signal prewarmed

@onready var _stage: SubViewport = $Stage
@onready var _camera: Camera3D = $Stage/Camera
var _previous_fps_cap := 0
var _base_fov := 50.0
var _zoom := 1.0
var _reduced_motion := false
var _match: Node
var _inspect: BoardInspect
var _board: Node3D
var _playing := false
## The army is lifting out of the case, on its way to play (_begin_play).
var _lifting := false
var _finished := false
var _hud: CanvasLayer
var _status: Label
var _hint: Label
var _undo_button: Button
var _leave_button: Button
var _spell_slot: SpellSlot
var _spell_charge: SpellCharge
## Choosing where to cast your banked spell: _reach holds its targets.
var _casting := false
## Choosing where to use a consumable: the slot being aimed (-1 for none); _reach holds its targets.
var _aiming := -1
var _consumables: ItemCards
var _chosen := -1
var _reach: Array = []
var _threat: Array = []
var _last: Array = []
var _cover: CanvasLayer
var _cover_bar: ProgressBar
## The scene's own board finish, before any game's boardStyle replaced it (_apply_board_style).
var _scene_finish := ""
var _scene_finish_read := false
## The run's piece case beside the board (common/piece_case.gd).
var _case: PieceCase
## The enemy army's case, cut to fit it (common/piece_case.gd, enemy); null when it has no pieces.
var _enemy_case: PieceCase


func _ready() -> void:
	_previous_fps_cap = Engine.max_fps
	if _previous_fps_cap == 0 or _previous_fps_cap > FPS_CAP:
		Engine.max_fps = FPS_CAP
	($Display.material as ShaderMaterial).set_shader_parameter("stage_texture", _stage.get_texture())
	_base_fov = _camera.fov
	AudioSettings.load_and_apply()
	# A prewarmed encounter is built behind the menu: it goes quiet when it's shown (_begin_play).
	if not prewarm:
		_silence()
	_build_encounter()
	_match = InnMatch.new()
	_match.set("PreviewKind", preview_kind)
	_match.set("PreviewConfig", preview_config)
	add_child(_match)
	_match.Begin(false)
	_apply_board_style()
	_board.resize(_match.Width, _match.Height)
	_board.reveal_taken = Callable(_match, "TakenSymbol")
	_board.show_pieces(_match.Pieces(), false)
	_show_tiles()
	_board_ready()
	_inspect = BoardInspect.new()
	add_child(_inspect)
	_inspect.reduced_motion = _reduced_motion
	# All scenery under Stage is included automatically; the actual board subtree is excluded.
	_inspect.setup(_board, [_stage], _camera, _match, _can_inspect)
	# After the inspect view gathers the scenery it dims: the pieces in the case come and go.
	_build_case()
	get_viewport().size_changed.connect(_frame_stage)
	_frame_stage()
	_start_encounter()


func _exit_tree() -> void:
	Engine.max_fps = _previous_fps_cap
	if not SOUND_ENABLED:
		AudioSettings.load_and_apply()


func _silence() -> void:
	if not SOUND_ENABLED:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(&"Master"), true)
	_release_encounter()


## Presentation hooks. Assign _board in _build_encounter when a character supplies it.
func _build_encounter() -> void:
	_board = ChessSet.new()
	$Stage/World.add_child(_board)


func _board_ready() -> void:
	pass


## The board's global transform in play, where the piece case stands beside it. A scene whose
## intro brings the board in from elsewhere (the inn's bartender) gives its spot on the table.
func _case_home() -> Transform3D:
	return _board.global_transform


## A custom intro calls _begin_play exactly once when it has placed the board and camera.
func _start_encounter() -> void:
	await _warm_up()
	if not is_inside_tree():
		return
	if prewarm:
		prewarmed.emit()
	else:
		_begin_play()


func _release_encounter() -> void:
	pass


func _warm_up() -> void:
	_build_cover()
	_inspect.prepare_warmup()
	await ShaderWarmup.warm(_stage, func(done: float) -> void: _cover_bar.value = done)
	if not is_inside_tree():
		return
	_inspect.reset()
	_cover.queue_free()


func _play_started() -> void:
	pass


func _before_move(_from: int, _to: int, _by_enemy: bool) -> void:
	pass


func _after_move() -> void:
	pass


func _after_refresh() -> void:
	pass


## Presentation hooks for a battle's next game: before the board is rebuilt (may await) and after.
func _before_game(_stage: int) -> void:
	pass


func _game_started(_stage: int) -> void:
	pass


func _scene_allows_input() -> bool:
	return true


func _scene_allows_inspect() -> bool:
	return _scene_allows_input()


func _thinking_text() -> String:
	return "Your opponent considers their move..."


func _finish_encounter(winner: String) -> void:
	_say({"player": "You win.", "enemy": "Your opponent wins.",
		"timeout": "Your time is up."}.get(winner, "A draw."))


func _begin_play() -> void:
	if _playing or _lifting or prewarm:
		return
	# The army lifts out of the case onto its squares first; play begins once it's down.
	_lifting = true
	await _lift_case()
	_lifting = false
	if not is_inside_tree():
		return
	if autoplay_arg != "" and autoplay_arg in OS.get_cmdline_user_args():
		_match.Begin(true)
	_match.connect("Moved", _on_moved)
	_match.connect("Thinking", func() -> void:
		_say(_thinking_text())
		_undo_button.disabled = true
		_spell_slot.usable = false
		_leave_button.disabled = true)
	_match.connect("Finished", _on_finished)
	_match.connect("Refreshed", _on_refreshed)
	_match.connect("GameStarted", _on_game_started)
	_match.connect("Failed", func(message: String) -> void:
		_on_refreshed()
		_say(message))
	_board.show_pieces(_match.Pieces(), false)
	_playing = true
	_silence()
	_build_hud()
	_match.StartClock()
	_play_started()
	_say_turn()


func _on_refreshed() -> void:
	_board.show_pieces(_match.Pieces(), false)
	_show_tiles()
	_after_refresh()
	_chosen = -1
	_casting = false
	_aiming = -1
	_refresh_marks()
	_undo_button.disabled = _finished or not _match.CanUndo()
	_leave_button.disabled = false
	_refresh_spell()
	_say_turn()


func _on_moved(from: int, to: int, by_enemy: bool) -> void:
	# Read now: what the frame did, before the match moves on while the scene animates.
	var gas: Array = _match.GasBursts()
	await _before_move(from, to, by_enemy)
	if not is_inside_tree():
		return
	for burst: Dictionary in gas:
		_board.gas_burst(int(burst["square"]), burst["squares"], burst["infected"], _reduced_motion)
	_board.show_pieces(_match.Pieces())
	_show_tiles()
	_last = [from, to].filter(func(square: int) -> bool: return square >= 0)
	_chosen = -1
	_casting = false
	_aiming = -1
	_refresh_marks()
	_refresh_spell()
	_after_move()
	_say_turn()


## The battle's next game (the town gate's second) has begun: a fresh board with the pieces you
## kept. The board is rebuilt without animation, then the scene's _game_started hook runs.
func _on_game_started(stage: int) -> void:
	await _before_game(stage)
	if not is_inside_tree():
		return
	_apply_board_style()
	_board.resize(_match.Width, _match.Height)
	_board.show_pieces(_match.Pieces(), false)
	_show_tiles()
	_last = []
	_chosen = -1
	_casting = false
	_aiming = -1
	_refresh_marks()
	_refresh_spell()
	_undo_button.disabled = _finished or not _match.CanUndo()
	_say_turn()
	_game_started(stage)


## The current game's board finish (its battle parameters' boardStyle, e.g. the town gate's second
## game on gilded wood) over the scene's own (board_finish set in _build_encounter), before a build.
func _apply_board_style() -> void:
	if not _scene_finish_read:
		_scene_finish = _board.board_finish
		_scene_finish_read = true
	var style: String = _match.BoardStyle()
	_board.board_finish = style if style != "" else _scene_finish


func _on_finished(winner: String) -> void:
	_finished = true
	_leave_button.text = "Return to map"
	_leave_button.disabled = false
	_undo_button.disabled = true
	_refresh_spell()
	_finish_encounter(winner)
	_case.pack_in(_match.InventorySlots())
	if _enemy_case:
		_enemy_case.pack_in(_match.EnemySlots())


## The case is built open, the army in it, beside the board where play will have it.
func _build_case() -> void:
	_case = PieceCase.new()
	_case.name = "PieceCase"
	_case.offset = case_offset
	_case.size = case_size
	_case.reduced_motion = _reduced_motion
	$Stage/World.add_child(_case)
	_case.place(_case_home())
	_case.setup(_board, _match.InventorySlots())
	var enemies: Array = _match.EnemySlots()
	if enemies.is_empty():
		return
	_enemy_case = PieceCase.new()
	_enemy_case.name = "EnemyCase"
	_enemy_case.enemy = true
	_enemy_case.columns = _match.EnemyCaseColumns()
	_enemy_case.offset = enemy_case_offset
	_enemy_case.size = case_size
	_enemy_case.reduced_motion = _reduced_motion
	$Stage/World.add_child(_enemy_case)
	_enemy_case.place(_case_home())
	_enemy_case.setup(_board, enemies)


## Play is about to begin: the army lifts out of the case onto its squares (_begin_play waits).
func _lift_case() -> void:
	_case.place(_case_home())
	_case.reduced_motion = _reduced_motion
	# Both armies lift out together; play waits for the last piece to land.
	if _enemy_case:
		_enemy_case.place(_case_home())
		_enemy_case.reduced_motion = _reduced_motion
		_enemy_case.lift_out(_match.EnemySlots())
	await _case.lift_out(_match.InventorySlots())
	if _enemy_case and _enemy_case.lifting:
		await _enemy_case.lifted


func _can_inspect() -> bool:
	return _playing and not prewarm and not _finished and _scene_allows_inspect() and _match.IsPlayerTurn()


func _can_play() -> bool:
	return _playing and not _finished and _scene_allows_input() and not _inspect.busy and _match.IsPlayerTurn()


func _describe(square: int) -> String:
	return _match.Describe(square)


func _say_turn() -> void:
	if _playing and not _finished and _match.IsPlayerTurn():
		_say("Check. Your move." if _match.CheckedKing() >= 0 else "Your move.")


func _show_tiles() -> void:
	_board.show_tiles(_match.Tiles())
	_board.show_vision(_match.DarkSquares())


func _unhandled_input(event: InputEvent) -> void:
	if prewarm:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _playing and _aiming >= 0:
			_cancel_aim()
			_refresh_marks()
			return
		if _playing:
			# In Blitz conceding ends the run, so Escape doesn't; the button says so and does.
			if not _match.LossEndsRun():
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
		_cancel_cast()
		_cancel_aim()
		_refresh_marks()
	elif event is InputEventMouseMotion:
		var square := _square_under(event.position)
		var live: bool = square >= 0 and _can_play() and (square in _reach or _match.IsMine(square))
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if live else Input.CURSOR_ARROW)
		if _hint:
			_hint.text = _describe(square)


func _frame_stage() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / maxf(viewport_size.y, 1.0)
	_stage.size = Vector2i(viewport_size.round()).max(Vector2i(2, 2))
	_camera.fov = maxf(_base_fov, rad_to_deg(2.0 * atan(0.75 / maxf(aspect, 0.5)))) * _zoom


func _set_zoom(zoom: float) -> void:
	_zoom = zoom
	_frame_stage()


func _click(square: int) -> void:
	if not _can_play():
		return
	if _aiming >= 0:
		var slot := _aiming
		var aimed := square in _reach
		_cancel_aim()
		if aimed:
			_match.TryUseConsumable(slot, square)
			return
	if _casting:
		_casting = false
		if square in _reach:
			_reach = []
			_threat = []
			_match.TryCastSpell(square)
			return
		_refresh_spell()
		_say_turn()
	if _chosen >= 0 and square in _reach:
		var from := _chosen
		_chosen = -1
		_match.TryMove(from, square)
		return
	if square >= 0 and square != _chosen and _match.IsMine(square):
		_chosen = square
		_reach = Array(_match.Targets(square))
		# Captures and trapped allies it can free (it stays put) both get the ring.
		_threat = _reach.filter(func(to: int) -> bool: return _match.IsCapture(square, to) or _match.IsFree(square, to))
	else:
		_chosen = -1
	_refresh_marks()


func _refresh_marks() -> void:
	if _chosen < 0 and not _casting and _aiming < 0:
		_reach = []
		_threat = []
	_board.mark(_chosen, _reach, _threat, _last, _match.CheckedKing())


func _square_under(point: Vector2) -> int:
	return _inspect.square_under(point)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)
	var actions := HBoxContainer.new()
	actions.position = Vector2(22, 100)
	actions.add_theme_constant_override("separation", 12)
	_hud.add_child(actions)
	_undo_button = Button.new()
	_undo_button.text = "Undo move"
	_undo_button.disabled = not _match.CanUndo()
	_undo_button.pressed.connect(func() -> void:
		if _scene_allows_input():
			_match.Undo())
	actions.add_child(_undo_button)
	_leave_button = Button.new()
	_leave_button.text = "Concede (ends the run)" if _match.LossEndsRun() else "Concede and leave"
	_leave_button.pressed.connect(func() -> void: _match.Leave())
	actions.add_child(_leave_button)
	if get_parent().has_method("SaveNow"):
		var save := Button.new()
		save.text = "Save run"
		save.pressed.connect(func() -> void: get_parent().SaveNow())
		actions.add_child(save)
	var relics := ItemCards.new()
	_hud.add_child(relics)
	relics.show_items(_match.Relics(), "left")
	_consumables = ItemCards.new()
	_hud.add_child(_consumables)
	_consumables.show_items(_match.Consumables(), "right")
	_consumables.pressed.connect(_on_consumable_pressed)
	_spell_charge = SpellCharge.new()
	_spell_charge.setup(_board, _camera)
	_hud.add_child(_spell_charge)
	_spell_slot = SpellSlot.new()
	_spell_slot.pressed.connect(_on_spell_pressed)
	_hud.add_child(_spell_slot)
	# Pinned to the bottom-left corner, 22 px in.
	_spell_slot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_spell_slot.offset_left = 22
	_spell_slot.offset_right = 22 + SpellSlot.SIZE
	_spell_slot.offset_top = -22 - SpellSlot.SIZE
	_spell_slot.offset_bottom = -22
	_refresh_spell()
	_inspect.add_hint(_hud)
	var clock := RunClock.new()
	clock.track(_match)
	_hud.add_child(clock)
	_status = Label.new()
	_status.add_theme_font_override("font", _serif())
	_status.add_theme_font_size_override("font_size", 26)
	_status.add_theme_color_override("font_color", status_color)
	_status.add_theme_color_override("font_outline_color", outline_color)
	_status.add_theme_constant_override("outline_size", 8)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_status.offset_left = -status_half_width
	_status.offset_right = status_half_width
	_status.offset_top = -64
	_status.offset_bottom = -28
	_status.modulate.a = 0.0
	_hud.add_child(_status)
	_hint = _status.duplicate()
	_hint.add_theme_font_size_override("font_size", 20)
	_hint.add_theme_color_override("font_color", hint_color)
	_hint.offset_top = -100
	_hint.offset_bottom = -68
	_hint.text = ""
	_hud.add_child(_hint)
	create_tween().tween_property(_hint, "modulate:a", 1.0, 0.6)
	create_tween().tween_property(_status, "modulate:a", 1.0, 0.6)


## The spell slot (bottom left): empty, or your banked spell's icon. Shown when you can get spells
## (a generator of yours) or hold one. The circles over your generators show their next spell coming.
func _refresh_spell() -> void:
	if not _spell_slot:
		return
	var charges: Array = _match.SpellCharges()
	var spell: String = _match.SpellId()
	_spell_slot.visible = spell != "" or not charges.is_empty()
	_spell_slot.spell_id = spell
	_spell_slot.casting = _casting
	_spell_slot.usable = not _finished and _can_play() and not _match.SpellTargets().is_empty()
	_spell_slot.tooltip_text = (_match.SpellName() + ": " + _match.SpellDescription()
		+ " Casting doesn't end your turn. Click to choose a target.") if spell != "" else "No spell ready."
	_spell_charge.show_charges([] if _finished else charges)
	if _consumables:
		_consumables.show_items(_match.Consumables(), "right")
		_consumables.set_selected(_aiming)


func _on_spell_pressed() -> void:
	if not _can_play() or _match.SpellName() == "":
		return
	if _casting:
		_cancel_cast()
		_refresh_marks()
		return
	_chosen = -1
	_casting = true
	_reach = Array(_match.SpellTargets())
	# Throw Net aims at enemy pieces (threat marks); Raise Wall at empty squares (plain move dots).
	_threat = _reach.duplicate() if _match.SpellId() == "throw-net" else []
	_refresh_marks()
	_refresh_spell()
	_say(_match.SpellName() + ": choose a target.")


## A consumable card was clicked: an untargeted one is used at once; a targeted one highlights where
## it can go, and the next click on one of those squares uses it. Clicking the card again cancels.
func _on_consumable_pressed(slot: int) -> void:
	if not _can_play():
		return
	if _aiming == slot:
		_cancel_aim()
		_refresh_marks()
		return
	var targets := Array(_match.ConsumableTargets(slot))
	if targets.is_empty():
		_say("You can't use that now.")
		return
	if targets == [-1]:
		_match.TryUseConsumable(slot, -1)
		return
	_cancel_cast()
	_chosen = -1
	_aiming = slot
	_reach = targets
	_threat = []
	_consumables.set_selected(slot)
	_refresh_marks()
	_say("Choose a square.")


func _cancel_aim() -> void:
	if _aiming >= 0:
		_aiming = -1
		_reach = []
		_threat = []
		if _consumables:
			_consumables.set_selected(-1)
		_say_turn()


func _cancel_cast() -> void:
	if _casting:
		_casting = false
		_reach = []
		_threat = []
		_refresh_spell()
		_say_turn()


func _say(text: String) -> void:
	if _status:
		_status.text = text


static func _serif() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Georgia", "Liberation Serif", "Noto Serif", "DejaVu Serif"])
	font.font_weight = 700
	return font


static func _shot(from: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, from).looking_at(at, Vector3.UP)


func _build_cover() -> void:
	_cover = CanvasLayer.new()
	_cover.layer = 100
	add_child(_cover)
	var card := ColorRect.new()
	card.color = cover_color
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(card)
	var title := Label.new()
	title.text = "PREPARING THE NIGHT" if prewarm else encounter_title
	title.add_theme_font_override("font", _serif())
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", cover_title_color)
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
	track.bg_color = cover_track_color
	var fill := StyleBoxFlat.new()
	fill.bg_color = cover_fill_color
	_cover_bar.add_theme_stylebox_override("background", track)
	_cover_bar.add_theme_stylebox_override("fill", fill)
	card.add_child(_cover_bar)

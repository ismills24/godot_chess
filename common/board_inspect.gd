extends Node
## Lifts the real board while the camera stays inside the scene's authored envelope.
## Shared by encounter scenes: owns input, framing, dimming, shadow isolation and picking.
## Scenes supply their board, camera, match, scenery roots and an availability predicate.
## The camera and match clock keep running. Only scene geometry outside the board is dimmed.

signal inspection_started
signal inspection_ended

const LIFT := 0.08
## Leave room for the diagonal and the tallest pieces without widening the camera view.
const INSPECT_SCALE := 0.64
const SENSITIVITY := 0.006
const MAX_TILT := 0.22
const FADE_SECONDS := 0.65
const RETURN_SECONDS := 0.4
const HINT_IDLE_SECONDS := 1.5
const HINT_SECONDS := 0.65
const HINT_PAUSE_SECONDS := 0.8
const CONTROL_HINT := "Hold middle mouse + drag to inspect board"

var held := false
var busy := false
var reduced_motion := false
var _board: Node3D
var _home: Transform3D
var _camera: Camera3D
var _can_inspect: Callable
var _match: Node
var _idle_seconds := 0.0
var _hint_shown := false
var _hint_piece: Node3D
var _hint_rotation := Vector3.ZERO
var _hint_tween: Tween
var _control_hint: Label
var _tilt_axis := Vector3.RIGHT
var _overlay: StandardMaterial3D
var _overlays_applied := false
var _scenery: Array[GeometryInstance3D] = []
var _original_overlays: Array[Material] = []
var _original_shadows: Array[int] = []
var _amount := 0.0
var _yaw := 0.0
var _tilt := 0.0
var _tween: Tween
var _cursor := Vector2.ZERO
var _mouse_mode := Input.MOUSE_MODE_VISIBLE


func setup(board: Node3D, scenery: Array[Node], camera: Camera3D,
		match_node: Node, can_inspect: Callable) -> void:
	_board = board
	_camera = camera
	_can_inspect = can_inspect
	_match = match_node
	# Register before scene choreography, so hands and thrown props see the restored board.
	match_node.connect("Moved", func(_from: int, _to: int, _enemy: bool) -> void: reset())
	match_node.connect("Finished", func(_winner: String) -> void: reset())
	match_node.connect("Refreshed", reset)
	match_node.connect("Thinking", reset)
	match_node.connect("Failed", func(_message: String) -> void: reset())
	_overlay = StandardMaterial3D.new()
	_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay.albedo_color = Color(0, 0, 0, 0)
	for branch in scenery:
		_collect(branch)


## Effect sheets (camera-facing glows, fog and smoke quads) join this group to opt out of the
## black dimming overlay, which would darken their whole rectangle; they fade by dim_amount().
const SELF_DIMMING := &"inspect_self_dimming"


## How far the scenery is dimmed for inspection, 0 to 1.
func dim_amount() -> float:
	return _amount


func _collect(node: Node) -> void:
	if node == _board:
		return
	if node is GeometryInstance3D and not node.is_in_group(SELF_DIMMING):
		_scenery.append(node)
		_original_overlays.append(node.material_overlay)
		_original_shadows.append(node.cast_shadow)
	for child in node.get_children():
		_collect(child)


## Input belongs to the component so every encounter has the same controls and cleanup.
func _input(event: InputEvent) -> void:
	if not is_instance_valid(_board):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		if not event.pressed and held:
			release()
		elif event.pressed and not busy and _can_inspect.call():
			begin()
		else:
			return
	elif held and event is InputEventMouseMotion:
		drag(event.relative)
	elif busy and event.is_action_pressed("ui_cancel"):
		reset()
	else:
		return
	get_viewport().set_input_as_handled()


func begin() -> void:
	if busy or not _can_inspect.call():
		return
	if _tween:
		_tween.kill()
	# The inn carries its board during the intro: home is where it is NOW, not at setup.
	_home = _board.transform
	_tilt_axis = (_board.global_basis.inverse() * _camera.global_basis.x).normalized()
	_clear_hint()
	held = true
	busy = true
	_cursor = get_viewport().get_mouse_position()
	_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Snapshot on entry, preserving any scene changes since setup or the previous inspection.
	for i in _scenery.size():
		_original_overlays[i] = _scenery[i].material_overlay
		_original_shadows[i] = _scenery[i].cast_shadow
	prepare_warmup()
	inspection_started.emit()
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_method(_raise, _amount, 1.0, 0.12 if reduced_motion else FADE_SECONDS)
	# Let the stage disappear first; dropping its shadows on button-down reads as a pop.
	_tween.tween_callback(_hide_scenery_shadows)


func drag(relative: Vector2) -> void:
	if not held:
		return
	if relative.is_zero_approx():
		return
	_clear_hint()
	_yaw += relative.x * SENSITIVITY
	_tilt = clampf(_tilt + relative.y * SENSITIVITY, -MAX_TILT, MAX_TILT)
	_pose()


## Repeat the quiet cue with a short rest until dragging or leaving inspection.
func _process(delta: float) -> void:
	if not held:
		return
	if not _can_inspect.call():
		_clear_hint()
		return
	if _amount < 1.0 or _hint_shown:
		return
	_idle_seconds += delta
	if _idle_seconds < HINT_IDLE_SECONDS:
		return
	var square: int = _match.HintSquare()
	if square < 0:
		return
	var piece: Node3D = _board.piece_at(square)
	if not is_instance_valid(piece):
		return
	_hint_shown = true
	if reduced_motion:
		# Give the same advice without moving geometry when reduced motion is enabled.
		if is_instance_valid(_control_hint):
			_control_hint.text = "Hint: consider " + _match.Describe(square)
		return
	_hint_piece = piece
	_hint_rotation = piece.rotation
	_hint_tween = create_tween().set_loops()
	_hint_tween.tween_method(func(t: float) -> void:
		if is_instance_valid(_hint_piece):
			_hint_piece.rotation.z = _hint_rotation.z + sin(t * TAU * 2.0) * sin(t * PI) * 0.045,
		0.0, 1.0, HINT_SECONDS)
	_hint_tween.tween_interval(HINT_PAUSE_SECONDS)


func _restore_hint_piece() -> void:
	if is_instance_valid(_hint_piece):
		_hint_piece.rotation = _hint_rotation
	_hint_piece = null


func _clear_hint() -> void:
	if _hint_tween:
		_hint_tween.kill()
		_hint_tween = null
	_restore_hint_piece()
	_idle_seconds = 0.0
	_hint_shown = false
	if is_instance_valid(_control_hint):
		_control_hint.text = CONTROL_HINT


func _raise(amount: float) -> void:
	_amount = amount
	_overlay.albedo_color.a = amount * 0.94
	_pose()


func _pose() -> void:
	var turn := Basis(_tilt_axis, _tilt * _amount) * Basis(Vector3.UP, _yaw * _amount)
	turn = turn.scaled(Vector3.ONE * lerpf(1.0, INSPECT_SCALE, _amount))
	_board.transform = _home * Transform3D(turn, Vector3.UP * LIFT * _amount)


## Install the transparent overlay behind the loading cover so its variant warms up too.
func prepare_warmup() -> void:
	if _overlays_applied:
		return
	for i in _scenery.size():
		_original_overlays[i] = _scenery[i].material_overlay
		_scenery[i].material_overlay = _overlay
	_overlays_applied = true


func release() -> void:
	if not held:
		return
	_clear_hint()
	held = false
	_restore_cursor()
	if _tween:
		_tween.kill()
	var from := _board.transform
	var dim := _amount
	var seconds := 0.12 if reduced_motion else RETURN_SECONDS
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_method(func(t: float) -> void:
		_board.transform = from.interpolate_with(_home, t),
		0.0, 1.0, seconds * 0.65)
	# Put it back and restore the stage shadows while the scenery is still dark.
	_tween.tween_callback(_restore_scenery_shadows)
	_tween.tween_method(func(t: float) -> void:
		_amount = dim * (1.0 - t)
		_overlay.albedo_color.a = _amount * 0.94,
		0.0, 1.0, seconds * 0.35)
	_tween.tween_callback(reset)


func _hide_scenery_shadows() -> void:
	for mesh in _scenery:
		if is_instance_valid(mesh):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _restore_scenery_shadows() -> void:
	for i in _scenery.size():
		if is_instance_valid(_scenery[i]):
			_scenery[i].cast_shadow = _original_shadows[i]


func reset() -> void:
	_clear_hint()
	if _tween:
		_tween.kill()
	if held:
		_restore_cursor()
	var was_busy := busy
	held = false
	busy = false
	_amount = 0.0
	_yaw = 0.0
	_tilt = 0.0
	if was_busy and is_instance_valid(_board):
		_board.transform = _home
	for i in _scenery.size():
		if is_instance_valid(_scenery[i]):
			if _overlays_applied:
				_scenery[i].material_overlay = _original_overlays[i]
			if was_busy:
				_scenery[i].cast_shadow = _original_shadows[i]
	_overlays_applied = false
	_overlay.albedo_color.a = 0.0
	if was_busy:
		inspection_ended.emit()


## Window pixels to a square on the actual board plane, including rotation and scale.
func square_under(point: Vector2) -> int:
	var window := get_viewport().get_visible_rect().size
	var on_stage := point / window * _camera.get_viewport().get_visible_rect().size
	var origin := _board.to_local(_camera.project_ray_origin(on_stage))
	var along := _board.global_basis.inverse() * _camera.project_ray_normal(on_stage)
	if absf(along.y) < 0.0001:
		return -1
	var surface: float = _board.square_point(0).y
	var distance := (surface - origin.y) / along.y
	if distance < 0.0:
		return -1
	return _board.square_index_at(origin + along * distance)


func add_hint(hud: CanvasLayer) -> void:
	var hint := Label.new()
	hint.text = CONTROL_HINT
	_control_hint = hint
	hint.position = Vector2(22, 138)
	hint.add_theme_color_override("font_color", Color("c8c4b0"))
	hint.add_theme_color_override("font_outline_color", Color("0a0c0e"))
	hint.add_theme_constant_override("outline_size", 4)
	hud.add_child(hint)


func _restore_cursor() -> void:
	Input.mouse_mode = _mouse_mode
	if _mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.warp_mouse(_cursor)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and busy:
		reset()


func _exit_tree() -> void:
	reset()

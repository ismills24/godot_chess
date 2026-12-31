extends Control
## Between games, from the map: the run's piece case open in 3D (common/piece_case.gd), its pieces in
## their slots, with the relic and consumable cards (common/item_cards.gd) beside it. Drag a piece onto
## another slot to move it there; dropping it on an occupied slot swaps the two. Every piece, the king
## too, can only move between slots: none leaves the case. Confirm hands the new slots back, Cancel
## drops the changes (RunHost.ShowInventory submits `inventory.arrange`).
##
##   screen.show_inventory(pieces, relics, consumables)
##   pieces: [{symbol, col, row, name, abilities}] in RunInventory.Pieces order (symbol uppercase,
##   abilities a display string, may be ""); relics / consumables: ItemCards entries.
##
## Opened on its own (F6, or tools/demos/capture_scene.gd) it shows the default army and empty slots.

signal confirmed(slots: Array)
signal cancelled

const PieceCase := preload("res://common/piece_case.gd")
const ChessSet := preload("res://inn/chess_set.gd")
## How far (pixels) from a slot's centre on screen the pointer still counts as over it.
const PICK_RADIUS := 70.0
## How high a dragged piece floats over the felt, in the case's units.
const LIFT := 0.08
## How high over a slot's floor its glow ring sits: at the felt's top, round the hole.
const RING_HEIGHT := 0.014
const TEXT := Color("f0d6a0")
## The default army (RunInventory.Default), for a standalone preview.
const SAMPLE := [["R", "Rook"], ["N", "Knight"], ["K", "King"], ["Q", "Queen"], ["B", "Bishop"]]

## [{symbol, col, row, name, abilities}] in the order show_inventory was given them; col/row change as
## pieces are moved.
var _pieces: Array = []
var _case: Node3D
var _set: Node3D
var _camera: Camera3D
var _view: SubViewportContainer
var _marker: MeshInstance3D
var _relics: HBoxContainer
var _consumables: HBoxContainer
var _info: Label
## The index in _pieces of the piece being dragged, or -1.
var _dragging := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_build_stage()
	if _pieces.is_empty():
		_show_sample.call_deferred()


func show_inventory(pieces: Array, relics: Array, consumables: Array) -> void:
	_pieces = []
	for piece: Dictionary in pieces:
		_pieces.append(piece.duplicate())
	if not is_node_ready():
		await ready
	_relics.show_items(relics, "left")
	_consumables.show_items(consumables, "left")
	_refill()


## Moves the piece in slot `from` to slot `to`, swapping with whatever stands there. What a drop does.
func move_piece(from: Vector2i, to: Vector2i) -> void:
	var moving := _index_at(from)
	if moving < 0 or from == to:
		_refill()
		return
	var other := _index_at(to)
	if other >= 0:
		_pieces[other]["col"] = from.x
		_pieces[other]["row"] = from.y
	_pieces[moving]["col"] = to.x
	_pieces[moving]["row"] = to.y
	_refill()


## The new slot of every piece, [{col, row}] in show_inventory's order.
func slots() -> Array:
	var list := []
	for piece: Dictionary in _pieces:
		list.append({"col": piece["col"], "row": piece["row"]})
	return list


func confirm() -> void:
	confirmed.emit(slots())


func _show_sample() -> void:
	if not _pieces.is_empty():
		return
	var pieces := []
	for col in 5:
		pieces.append({"symbol": SAMPLE[col][0], "name": SAMPLE[col][1], "abilities": "", "col": col, "row": 0})
	for col in 5:
		pieces.append({"symbol": "P", "name": "Pawn", "abilities": "", "col": col, "row": 1})
	show_inventory(pieces, [{}, {}, {}], [{}, {}])


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("#142126")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 42)
	add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	margin.add_child(page)
	var heading := Label.new()
	heading.text = "Your case"
	heading.add_theme_font_size_override("font_size", 32)
	heading.add_theme_color_override("font_color", Color("#ebd5aa"))
	page.add_child(heading)
	var hint := Label.new()
	hint.text = "Drag a piece to another slot to move it; drop it on another piece to swap them. The front row is your back rank."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hint)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 32)
	page.add_child(row)
	_view = SubViewportContainer.new()
	_view.name = "CaseView"
	_view.stretch = true
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.gui_input.connect(_on_case_input)
	row.add_child(_view)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 12)
	side.custom_minimum_size = Vector2(380, 0)
	row.add_child(side)
	side.add_child(_caption("Relics"))
	_relics = ItemCards.new()
	side.add_child(_relics)
	side.add_child(_caption("Consumables"))
	_consumables = ItemCards.new()
	side.add_child(_consumables)
	_info = Label.new()
	_info.name = "PieceInfo"
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(0, 80)
	_info.add_theme_color_override("font_color", TEXT)
	side.add_child(_info)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(spacer)
	_button(side, "Confirm", confirm).name = "Confirm"
	_button(side, "Cancel", func() -> void: cancelled.emit()).name = "Cancel"


func _caption(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Color("#ebd5aa"))
	return label


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 42)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## The case on a table under a key and a fill light, seen from just in front and above.
func _build_stage() -> void:
	var viewport := SubViewport.new()
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.own_world_3d = true
	_view.add_child(viewport)
	var stage := Node3D.new()
	viewport.add_child(stage)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("17120f")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("7a6c66")
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	stage.add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-58, 24, 0)
	key.light_color = Color("ffe2c0")
	key.light_energy = 1.15
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 2.0
	# One shadow split: the whole stage is a hand's breadth across.
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	stage.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30, -140, 0)
	fill.light_color = Color("b8c6ff")
	fill.light_energy = 0.35
	stage.add_child(fill)
	var table := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3, 3)
	table.mesh = plane
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color("3b2e26")
	cloth.roughness = 0.9
	table.material_override = cloth
	table.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(table)
	# A 6x6 board's set, never built: it only makes the pieces, at the size the case's slots are cut for.
	_set = ChessSet.new()
	_set.configure(6, 6)
	stage.add_child(_set)
	_case = PieceCase.new()
	_case.size = 1.0
	# piece_case.gd stands the case by a board's left edge; this brings it to the origin, front toward +Z.
	var edge: float = ChessSet.FOOTPRINT * 0.5 + 0.025 + PieceCase.GAP + PieceCase.DEPTH * 0.5
	_case.offset = Vector3(edge + 0.001, 0, -PieceCase.FORWARD)
	_case.rotation.y = PI * 0.5
	stage.add_child(_case)
	_marker = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.033
	ring.outer_radius = 0.04
	_marker.mesh = ring
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = Color(1.0, 0.82, 0.42, 0.8)
	_marker.material_override = glow
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.visible = false
	stage.add_child(_marker)
	_camera = Camera3D.new()
	_camera.fov = 34
	stage.add_child(_camera)
	_camera.position = Vector3(0.0, 0.64, 0.50)
	_camera.look_at(Vector3(0.0, 0.12, -0.02))
	_camera.current = true


## Rebuilds the pieces in the case from _pieces.
func _refill() -> void:
	_dragging = -1
	_marker.visible = false
	var entries := []
	for piece: Dictionary in _pieces:
		entries.append({"piece_id": -1, "symbol": piece["symbol"], "col": piece["col"], "row": piece["row"]})
	_case.setup(_set, entries)
	# The case is turned to face the viewer, so turn its pieces with it: they look out of the case,
	# the knights half turned so their heads show.
	for piece: Dictionary in _pieces:
		var holder: Node3D = _case.piece_in(piece["col"], piece["row"])
		if holder:
			holder.rotation.y = -_case.rotation.y * (0.5 if piece["symbol"] == "N" else 1.0)
			# Up out of its well, so the whole piece shows.
			holder.position = _case.mouth_point(piece["col"], piece["row"])


func _on_case_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var point := (event as InputEventMouseButton).position
		if event.pressed:
			var slot := _slot_near(point)
			_dragging = _index_at(slot) if slot.x >= 0 else -1
			if _dragging >= 0:
				_drag_to(point)
		elif _dragging >= 0:
			var from := Vector2i(_pieces[_dragging]["col"], _pieces[_dragging]["row"])
			var to := _slot_near(point)
			move_piece(from, to if to.x >= 0 else from)
	elif event is InputEventMouseMotion:
		var point := (event as InputEventMouseMotion).position
		if _dragging >= 0:
			_drag_to(point)
		else:
			_describe(_index_at(_slot_near(point)))


## The dragged piece follows the pointer over the case; the slot it would land in glows.
func _drag_to(point: Vector2) -> void:
	var piece: Dictionary = _pieces[_dragging]
	var holder: Node3D = _case.piece_in(piece["col"], piece["row"])
	_describe(_dragging)
	if not holder:
		return
	var height := _case.to_global(_case.mouth_point(0, 0)).y + LIFT
	var origin := _camera.project_ray_origin(point)
	var direction := _camera.project_ray_normal(point)
	if absf(direction.y) > 0.0001:
		holder.global_position = origin + direction * ((height - origin.y) / direction.y)
	var target := _slot_near(point)
	_marker.visible = target.x >= 0
	if _marker.visible:
		_marker.global_position = _case.to_global(_case.mouth_point(target.x, target.y)) + Vector3(0, RING_HEIGHT, 0)


func _describe(index: int) -> void:
	if index < 0:
		_info.text = ""
		return
	var piece: Dictionary = _pieces[index]
	var abilities: String = piece.get("abilities", "")
	_info.text = piece.get("name", "") + ("\n" + abilities if abilities != "" else "")


## The slot whose centre is nearest `point` (in the case view) on screen, within PICK_RADIUS, or (-1, -1).
func _slot_near(point: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var nearest := PICK_RADIUS
	for col in 5:
		for row in 2:
			var at := _camera.unproject_position(_case.to_global(_case.mouth_point(col, row)))
			if at.distance_to(point) < nearest:
				nearest = at.distance_to(point)
				best = Vector2i(col, row)
	return best


func _index_at(slot: Vector2i) -> int:
	for index in _pieces.size():
		if _pieces[index]["col"] == slot.x and _pieces[index]["row"] == slot.y:
			return index
	return -1

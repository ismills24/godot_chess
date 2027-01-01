extends Node3D
## The player's piece case (assets/props/piece_case/piece_case.glb) beside the board in an encounter:
## the run's army waits in its slots, lifts out onto its squares as the fight starts and flies back
## as it ends, when the lid shuts.
## This node sits square with the board (same basis and scale, `place`), so the pieces it holds
## stand as the board's do; the case model under it lies along the board's left edge, its front
## (slot row 0) toward the board and its lid opening away from it; an `offset` that takes it past the
## board's centre to the right-hand side turns it round to face the board from there.
## Slots are InnMatch.InventorySlots() entries: {piece_id, symbol, col, row, square}. The pieces in
## the case are built by the chess set (its active piece style), at the size a 6x6 board stands
## them, which is what the case's slots are cut for; case and pieces then stand at `size` of that,
## so the open case fits beside the board in the play view.
## The enemy's case (`enemy`) is the same case cut `columns` compartments wide (assets/props/piece_case/
## piece_case_<columns>.glb, tools/asset_harness/export_piece_case.py --enemy, drawn with the player's case's
## materials): it stands along the board's right edge, past the lane where taken pieces stand, at the
## opponent's end, facing the board. Slots are InnMatch.EnemySlots() entries.
## Static between the lift and the pack: no processing, nothing animating.
## Its materials compile to a shader the scene already has (docs/PERFORMANCE.md, section 2): the
## model's own (colour, roughness and metal maps), else its colour map with a flat normal map, else its
## colour map alone, else flat colours, the wood and the felt (its two surfaces) each in one. It casts
## no shadow: it sits low on the table, and that keeps it out of the shadow pass.

const CASE := preload("res://assets/props/piece_case/piece_case.glb")
## The enemy's cases, two rows of 2 to 10 compartments (RogueChess.Runs.EnemyCase), at half the
## player's case's triangles and without textures.
const CASE_FOR_COLUMNS := "res://assets/props/piece_case/piece_case_%d.glb"
const ChessSet := preload("res://inn/chess_set.gd")
## The lid's open angle about its hinge (local X); 0 is shut. Just past upright (the model opens
## to -105): it leans out less, so the case fits closer to the edge of the play view.
const LID_OPEN := -95.0
const LID_SECONDS := 0.3
const FLIGHT_SECONDS := 0.45
## Between one piece taking off and the next (ten pieces: 0.45 s in all).
const STAGGER := 0.05
## How high a piece arcs over its flight, in the board's units.
const ARC := 0.1
## The case's depth (front to hinge) at full size, and the gap left between it and the board's frame.
const DEPTH := 0.305
const GAP := 0.015
## Its default spot is this far toward the player from level with the board's centre, clear of
## the opponent's side and the HUD's top-left corner.
const FORWARD := 0.03
## The case's wood and felt in flat colours, for a scene with no textured material to share a shader with.
const WOOD := Color("3b2618")
const FELT := Color("1d5a2c")
## A compartment's width and the case's end walls, at full size (export_piece_case.py): a case of
## `columns` compartments is columns * COMPARTMENT + (columns - 1) * DIVIDER + 2 * WALL long.
const COMPARTMENT := 0.0712
const DIVIDER := 0.004
const WALL := 0.014
## The enemy's case stands this far out past the board's frame, clear of the taken pieces' lane
## (inn/chess_set.gd, _taken_spot), and this far in from the board's far edge.
const TAKEN_LANE := 0.1
const FAR_MARGIN := 0.01

## The case (and the pieces in it) at this fraction of the size it's modelled at.
var size := 0.39
## Moves the case this far (board units, board axes) from its default spot by the board's left edge.
var offset := Vector3.ZERO
## No flights or lid swings: everything jumps to where it ends.
var reduced_motion := false
## The enemy's case: along the board's right edge at the opponent's end, `columns` compartments wide.
var enemy := false
## Compartments across the case (the enemy's; the player's case is always 5).
var columns := 5
## The pieces are flying out of the case (lift_out); `lifted` when they have all landed.
var lifting := false
signal lifted
## The 2x5 case's materials, by name, shared by every case of another width.
static var _case_materials := {}
var _set: Node3D
var _model: Node3D
var _lid: Node3D
## The pieces standing in the case, by slot ("col,row" -> holder built by the chess set).
var _held := {}


## Builds the case beside `chess_set` with every slot's piece in it and the lid open. The board's
## own copies of those pieces are hidden until they land (lift_out).
func setup(chess_set: Node3D, slots: Array) -> void:
	_set = chess_set
	if not _model:
		var scene: PackedScene = load(CASE_FOR_COLUMNS % columns) if enemy else CASE
		_model = scene.instantiate() as Node3D
		add_child(_model)
		_lid = _model.get_node("Lid") as Node3D
		if enemy:
			_use_case_materials()
		_share_shader()
	# Along the board's left edge, turned so its front (+Z) faces the board; or its right edge.
	var edge: float = ChessSet.FOOTPRINT * 0.5 + 0.025 + GAP + DEPTH * size * 0.5
	var at := Vector3(-edge, 0, FORWARD) + offset
	if enemy:
		# Past the taken pieces on the right, its far end level with the board's far edge.
		var far := ChessSet.FOOTPRINT * 0.5 - FAR_MARGIN - length() * size * 0.5
		at = Vector3(edge + TAKEN_LANE, 0, -maxf(far, FORWARD)) + offset
	_model.transform = Transform3D(Basis(Vector3.UP, PI * 0.5 * (1.0 if at.x < 0.0 else -1.0)).scaled(Vector3.ONE * size), at)
	for holder: Node3D in _held.values():
		holder.queue_free()
	_held.clear()
	for slot: Dictionary in slots:
		var holder := _piece(slot, _slot_point(slot))
		holder.transform = _rest(slot)
		unshadow(holder)
		_held[_key(slot)] = holder
		var on_board := _board_piece(slot)
		if on_board:
			on_board.visible = false
	open(false)


## The case's length (along its compartments) at full size.
func length() -> float:
	return columns * COMPARTMENT + (columns - 1) * DIVIDER + 2 * WALL


## A case of another width comes without textures: it takes the 2x5 case's materials, by name (same UVs).
func _use_case_materials() -> void:
	use_case_materials(_model)


## Gives `model` (a case of another width) the 2x5 case's materials. Shared with the case preview.
static func use_case_materials(model: Node3D) -> void:
	if _case_materials.is_empty():
		var source := CASE.instantiate()
		for found in source.find_children("*", "MeshInstance3D", true, false):
			var mesh := (found as MeshInstance3D).mesh
			for surface in mesh.get_surface_count():
				var material := mesh.surface_get_material(surface)
				if material:
					_case_materials[material.resource_name] = material
		source.free()
	for found in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := found as MeshInstance3D
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface)
			if material and _case_materials.has(material.resource_name):
				mesh.set_surface_override_material(surface, _case_materials[material.resource_name])


## Swaps the model's materials for ones whose generated shader the scene already uses, and turns its
## shadow off.
func _share_shader() -> void:
	var meshes: Array[MeshInstance3D] = []
	for found in _model.find_children("*", "MeshInstance3D", true, false):
		meshes.append(found)
		(found as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var own := meshes[0].get_active_material(0) as StandardMaterial3D
	var present := {}
	for found in get_viewport().find_children("*", "MeshInstance3D", true, false):
		var mesh := found as MeshInstance3D
		if mesh.mesh == null or _model.is_ancestor_of(mesh):
			continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as BaseMaterial3D
			if material:
				present[_variant(material)] = true
	if present.has(_variant(own)):
		# The felt's material is the wood's with the same maps: one material draws both.
		for mesh in meshes:
			for surface in mesh.mesh.get_surface_count():
				mesh.set_surface_override_material(surface, own)
		return
	var shared := StandardMaterial3D.new()
	shared.albedo_texture = own.albedo_texture
	shared.roughness = 0.8
	var normal := _with_flat_normal(shared)
	var surfaces: Array[StandardMaterial3D] = []
	if present.has(_variant(normal)):
		surfaces = [normal, normal]
	elif present.has(_variant(shared)):
		surfaces = [shared, shared]
	else:
		surfaces = [_flat(WOOD), _flat(FELT)]
		if not present.has(_variant(surfaces[0])):
			surfaces = [shared, shared]
	for mesh in meshes:
		for surface in mini(mesh.mesh.get_surface_count(), surfaces.size()):
			mesh.set_surface_override_material(surface, surfaces[surface])


## An untextured material of `colour`, as the wood or the felt.
static func _flat(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.roughness = 0.8
	return material


## What picks a standard material's generated shader: its modes and which maps and features it uses.
static func _variant(material: BaseMaterial3D) -> String:
	var key := "%d:%d:%d:%d:%d:" % [material.transparency, material.shading_mode, material.cull_mode,
		material.billboard_mode, int(material.vertex_color_use_as_albedo)]
	for texture in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS,
			BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_EMISSION, BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION]:
		key += "1" if material.get_texture(texture) else "0"
	for feature in [BaseMaterial3D.FEATURE_EMISSION, BaseMaterial3D.FEATURE_NORMAL_MAPPING,
			BaseMaterial3D.FEATURE_AMBIENT_OCCLUSION, BaseMaterial3D.FEATURE_DETAIL]:
		key += "1" if material.get_feature(feature) else "0"
	return key


## `material` with a flat normal map (shades exactly as without one).
static func _with_flat_normal(material: StandardMaterial3D) -> StandardMaterial3D:
	var flat := material.duplicate() as StandardMaterial3D
	var image := Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
	image.fill(Color(0.5, 0.5, 1.0))
	flat.normal_enabled = true
	flat.normal_texture = ImageTexture.create_from_image(image)
	return flat


## Stands the case by a board at `home` (the board's global transform when it's in play).
func place(home: Transform3D) -> void:
	global_transform = home


func open(animate := true) -> void:
	await _swing(LID_OPEN, animate)


func close(animate := true) -> void:
	await _swing(0.0, animate)


## Each slot's piece flies from the case to where its board piece stands (its square; beside the
## board if a resumed battle has it taken already), one after another, and the board piece shows as
## it lands. A slot whose piece the board doesn't have keeps it.
func lift_out(slots: Array) -> void:
	lifting = true
	await _lift(slots)
	lifting = false
	lifted.emit()


func _lift(slots: Array) -> void:
	if _lid.rotation_degrees.x > LID_OPEN + 1.0:
		await open(not reduced_motion)
	var last: Tween
	var delay := 0.0
	for slot: Dictionary in slots:
		var holder: Node3D = _held.get(_key(slot))
		var on_board := _board_piece(slot)
		if not holder or not on_board or not on_board.is_inside_tree():
			continue
		_held.erase(_key(slot))
		holder.visible = true
		on_board.visible = false
		var land := to_local(on_board.global_position)
		var done := func() -> void:
			on_board.visible = true
			holder.queue_free()
		if reduced_motion:
			done.call()
			continue
		last = _fly(holder, Transform3D(Basis(), land), delay)
		last.finished.connect(done)
		delay += STAGGER
	if last:
		await last.finished


## Every slot's piece flies back into its slot, from its square or from beside the board if it was
## taken (from just above the slot if the board can't say where it is), and lies down in its
## compartment; then the lid shuts over them.
func pack_in(slots: Array) -> void:
	var last: Tween
	var delay := 0.0
	for slot: Dictionary in slots:
		if _held.has(_key(slot)):
			continue
		var on_board := _board_piece(slot)
		var rest := _rest(slot)
		var from := Transform3D(Basis.from_scale(Vector3.ONE * _case_scale()), _slot_point(slot) + Vector3(0, ARC * 1.5, 0))
		if on_board and on_board.is_inside_tree():
			from = Transform3D(Basis(), to_local(on_board.global_position))
			on_board.visible = false
		var holder := _piece(slot, from.origin)
		holder.transform = from
		unshadow(holder)
		_held[_key(slot)] = holder
		if reduced_motion:
			holder.transform = rest
			continue
		last = _fly(holder, rest, delay)
		delay += STAGGER
	if last:
		await last.finished
	await close(not reduced_motion)
	_stow()


## The shut lid covers the pieces lying in the case: hide them, so they cost no draws.
func _stow() -> void:
	for holder: Node3D in _held.values():
		holder.visible = false


## Flies `holder` to `to` (this node's space) over an arc, turning and scaling on the way: from
## standing on the board to lying in its compartment, or back.
func _fly(holder: Node3D, to: Transform3D, delay: float) -> Tween:
	var from := holder.transform
	var from_turn := from.basis.get_rotation_quaternion()
	var to_turn := to.basis.get_rotation_quaternion()
	var from_scale := from.basis.get_scale()
	var to_scale := to.basis.get_scale()
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_interval(delay)
	tween.tween_method(func(t: float) -> void:
		var position := from.origin.lerp(to.origin, smoothstep(0.15, 0.85, t)) + Vector3(0, ARC * sin(t * PI), 0)
		var turn := Basis(from_turn.slerp(to_turn, smoothstep(0.2, 0.8, t))).scaled(from_scale.lerp(to_scale, t))
		holder.transform = Transform3D(turn, position),
		0.0, 1.0, FLIGHT_SECONDS)
	return tween


func _swing(angle: float, animate: bool) -> void:
	if not animate:
		_lid.rotation_degrees.x = angle
		return
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_lid, "rotation_degrees:x", angle, LID_SECONDS)
	await tween.finished


## The piece standing in the case at slot (`col`, `row`), or null if that slot is empty.
func piece_in(col: int, row: int) -> Node3D:
	return _held.get(_key({"col": col, "row": row}))


## Where slot (`col`, `row`)'s piece stands, in this node's space.
func slot_point(col: int, row: int) -> Vector3:
	return _slot_point({"col": col, "row": row})


## Where a slot's well opens, level with the top of the case, in this node's space: a piece stood
## here shows whole, as when it is held up to be looked at (the inventory screen).
func mouth_point(col: int, row: int) -> Vector3:
	var base := _model.get_node("Base")
	var meshes: Array[Node] = base.find_children("*", "MeshInstance3D", true, false)
	if base is MeshInstance3D:
		meshes.append(base)
	var top := 0.0
	for found: Node in meshes:
		top = maxf(top, (found as MeshInstance3D).get_aabb().end.y)
	var at := _model.get_node("Slot_%d_%d" % [col, row]).position as Vector3
	return _model.transform * Vector3(at.x, top, at.z)


## A piece for `slot` at `at` (this node's space), built as the board builds its own.
func _piece(slot: Dictionary, at: Vector3) -> Node3D:
	return _set._piece(self, at, slot["symbol"])


## The board's piece that came out of `slot`, on the board or taken, or null.
func _board_piece(slot: Dictionary) -> Node3D:
	var id: int = slot.get("piece_id", -1)
	return _set.piece_holder(id) if id >= 0 else null


## Where a slot's piece stands (on the felt), in this node's space.
func _slot_point(slot: Dictionary) -> Vector3:
	var marker := _model.get_node("Slot_%d_%d" % [slot["col"], slot["row"]]) as Node3D
	return _model.transform * marker.position


## Each kind's length (foot to the top of its head) and foot radius, in wood piece units
## (assets/pieces/wood_hd: the seat plus the head's height; the base mesh's half width).
const LYING := {"P": [1.50, 0.43], "R": [1.67, 0.48], "N": [1.725, 0.49], "B": [2.116, 0.49],
		"Q": [2.085, 0.52], "K": [2.448, 0.55]}


## A slot's piece lying on its side in its compartment, head to the hinge and foot (its felt pad)
## to the front (+Z of the model), centred along the compartment, its foot's rim on the felt. In this node's space.
func _rest(slot: Dictionary) -> Transform3D:
	var marker := (_model.get_node("Slot_%d_%d" % [slot["col"], slot["row"]]) as Node3D).position
	return _model.transform * lying(String(slot["symbol"]), marker, (ChessSet.FOOTPRINT / 6.0) / _set.square)


## A piece of `symbol` lying in the compartment whose floor centre is `at`, in the case model's own
## space, for a holder that is `holder_scale` times a 6x6 board's piece. Shared with the case preview.
static func lying(symbol: String, at: Vector3, holder_scale: float) -> Transform3D:
	var dims: Array = LYING.get(symbol.to_upper(), [2.0, 0.5])
	var unit := (ChessSet.FOOTPRINT / 6.0) / ChessSet.WOOD_SQUARE
	var foot := at + Vector3(0, dims[1] * unit, dims[0] * unit * 0.5)
	return Transform3D(Basis(Vector3.RIGHT, -PI * 0.5).scaled(Vector3.ONE * holder_scale), foot)


## A piece lying in the case has no contact shadow: it is drawn for a piece standing on a board, and
## would stand up as a dark disc at the foot. Its piece stops aiming it, too.
static func unshadow(holder: Node) -> void:
	for shadow in holder.find_children("Shadow", "MeshInstance3D", true, false):
		shadow.visible = false
		shadow.get_parent().set_process(false)


## The pieces' scale in the case against on the board: the case is cut for a 6x6 board's pieces.
func _case_scale() -> float:
	return size * (ChessSet.FOOTPRINT / 6.0) / _set.square


static func _key(slot: Dictionary) -> String:
	return "%d,%d" % [slot["col"], slot["row"]]

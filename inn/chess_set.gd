extends "res://common/scene_kit.gd"
## A small wooden chess set: a framed board built from primitives and the wood-set pieces.
## Local space: origin under the board's centre, light (white) pieces' home rank toward +Z.
## The board can be any size from 2x2 to 10x10 (`files` x `ranks`, 8x8 by default). It always
## fits the footprint of an 8x8 board, so a smaller board has bigger squares and pieces, and
## the scenes it sits in never need to make room for it.
## `build(placement)` takes the piece-placement field of a FEN, so a set can show the start
## or any game in progress; `captured` lists taken pieces (FEN letters) to stand beside it.
## `resize` rebuilds the board empty at another size, for a game that isn't 8x8.
## A set can also be played on: `show_pieces` moves each piece to where the game has it,
## `mark` lights the chosen piece and where it can go, `show_tiles` marks special squares,
## and `square_index_at` reads a square off a point on the board.
## Beer: `spill_beer` throws beer onto squares and leaves a puddle on each, `dry_beer` dries them
## off again (common/beer_spill.gd). Slippery squares passed to `show_tiles` are shown this way.
## Fire: `ignite_fire` lights squares with sparks (from a hammer blow, say), `douse_fire` lets them
## die down to a scorch (common/forge_sparks.gd). Fire squares passed to `show_tiles` are shown so.
## Red hot: Red hot squares passed to `show_tiles` (the forge hammer's target) glow like iron in the
## fire (common/red_hot_square.gd); `hot()` gives the node, to quench one as the hammer lands.
## Gas: `gas_burst` lets an Infected piece's cloud out over the squares round where it was taken
## (common/gas_cloud.gd). Sick pieces (entries with `sick`, InnMatch.Pieces) are blotched with rot.

## The width of a square on an 8x8 board; the longer side of any board spans 8 of these.
const SQUARE := 0.055
const FOOTPRINT := SQUARE * 8
const MAX_SIDE := 10
const START := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR"
const KINDS := "pnbrqk"  # pawn 0, knight 1, bishop 2, rook 3, queen 4, king 5
## The board's playing surface, above the set's origin.
const SURFACE := 0.0245
const MOVE_SECONDS := 0.32
const WOOD_PIECE := preload("res://assets/pieces/wood_hd/wood_hd_piece.gd")
const WOOD_KINDS := ["pawn", "knight", "bishop", "rook", "queen", "king"]
## The wood pieces are modelled for 1.45-unit squares.
const WOOD_SQUARE := 1.45
## Roughly how tall each kind stands, in squares (pawn, knight, bishop, rook, queen, king);
## ability tags float just above.
const PIECE_HEIGHTS := [0.8, 1.0, 1.05, 0.85, 1.2, 1.35]
const BEER_SPILL := preload("res://common/beer_spill.gd")
## The tile shown as a beer puddle instead of a tint and a name.
const BEER_TILE := "slippery"
const FORGE_SPARKS := preload("res://common/forge_sparks.gd")
## The tile shown as a burning bed of embers instead of a tint and a name.
const FIRE_TILE := "fire"
const RED_HOT_SQUARE := preload("res://common/red_hot_square.gd")
## The tile shown as glowing red-hot metal instead of a tint and a name.
const RED_HOT_TILE := "red-hot"
## Fog of war: the squares the player can't see are shaded dark (common/vision_fog.gd).
const VISION_FOG := preload("res://common/vision_fog.gd")
const GAS_CLOUD := preload("res://common/gas_cloud.gd")
## Seconds from a gas burst until the pieces it infects look sick (the cloud has reached them).
const GAS_REACH := 0.45
## A piece the fog hides comes as symbol "?" (InnMatch.Pieces): an unknown piece, `powered` if it
## has any ability.
const UNKNOWN := "?"
## Goal squares (the town gate's, id "gate") are washed gold by the board shader.
const GOAL_TILE := "gate"
## The little stone gate with closed iron doors that stands on the frame behind goal squares on
## the board's edge (tools/asset_harness/export_gate_arch.py), modelled in squares, its opening
## two squares wide. Loaded only by a board that has goal squares.
const GATE_ARCH := "res://town_gate/props/gate_arch.glb"

## The pieces' finish (wood_hd_piece.gd's `style`: wood, grain, plastic, cel, marble, metal,
## porcelain). Set before building.
static var piece_style := "wood"
## The board's finish, one of assets/boards/styles (the same names as the pieces' styles) or BOARD_VARIANTS;
## empty matches piece_style. Set before building.
static var board_style := ""

## Board finishes drawn by another style's shader with some of its uniforms set: [shader style,
## {uniform: value}]. They add no shader to a scene (docs/PERFORMANCE.md, the distinct-shader
## budget) and nothing to compile when a game switches to one. gilded_wood (the town gate's second
## game): the wood board a shade darker, gold leaf tooled round its frame.
const BOARD_VARIANTS := {
	"gilded_wood": ["wood", {"gilt": 1.0, "wood_tone": 0.78}],
}

## Board materials by style and size: [surface, frame].
static var _boards := {}
static var _chosen: StandardMaterial3D
static var _reach: StandardMaterial3D
static var _threat: StandardMaterial3D
static var _last: StandardMaterial3D
static var _check: StandardMaterial3D

## This board's own finish (assets/boards/styles), over board_style, e.g. the sewer's waterlogged
## wood_sewer. Set before building.
var board_finish := ""
## The gate arch's finish, [stone, iron], from the scene it stands in so it adds no material of its
## own (the town gate's sandstone and iron); empty keeps the model's plain colours. Set before
## show_tiles.
var gate_finish: Array[Material] = []
## The board's size in squares, and the width of one square.
var files := 8
var ranks := 8
var square := SQUARE
## The pieces in play, by the game's piece id, each a node standing on its square.
var _live := {}
## Taken pieces lined up off the board, per colour (0 light, 1 dark).
var _taken := [0, 0]
var _marks: Node3D
## Markers on special squares (walls, fire...), rebuilt by show_tiles.
var _tiles: Node3D
## Beer puddles on the board (common/beer_spill.gd), made by build.
var _beer: Node3D
## Fires on the board (common/forge_sparks.gd), made by build.
var _fire: Node3D
## Red-hot squares (common/red_hot_square.gd), made by build.
var _hot: Node3D
var _fog: Node3D
## Whether show_vision ran since the board was built: the first shade is there at once, not faded in.
var _vision_shown := false
## The playing surface's material (fog of war draws through it).
var _surface_material: ShaderMaterial
## Gives a taken piece's real symbol from its id ("" if unknown), so a piece the fog hid shows what
## it was as it leaves the board. Set by the encounter (InnMatch.TakenSymbol).
var reveal_taken := Callable()
## Whether show_tiles has run since the board was built: the first call puts any Slippery
## squares' puddles straight down, later ones spill the new ones in.
var _tiles_shown := false
## Ids of pieces whose sickness waits for a gas cloud to reach them (gas_burst).
var _sick_hold := {}
## The board's own meshes: the playing surface and the frame.
var _board_meshes: Array[MeshInstance3D] = []
## The gate arch behind the goal squares (GATE_ARCH), made the first time there are any.
var _gate: Node3D


## Sets the board's size before build (or use resize after it). Clamped to 2..10 a side.
func configure(new_files: int, new_ranks: int) -> void:
	files = clampi(new_files, 2, MAX_SIDE)
	ranks = clampi(new_ranks, 2, MAX_SIDE)
	square = FOOTPRINT / maxi(files, ranks)


## Rebuilds the board at `new_files` x `new_ranks` with no pieces on it; follow with
## show_pieces.
func resize(new_files: int, new_ranks: int) -> void:
	for child in get_children():
		if child is Node3D and child.has_meta("symbol"):
			remove_child(child)
			child.queue_free()
	for mesh in _board_meshes:
		mesh.queue_free()
	_board_meshes.clear()
	for node in [_marks, _tiles, _beer, _fire, _hot, _fog, _gate]:
		if node:
			node.queue_free()
	_gate = null
	_marks = null
	_tiles = null
	_beer = null
	_fire = null
	_hot = null
	_fog = null
	_vision_shown = false
	_tiles_shown = false
	_sick_hold.clear()
	_live.clear()
	_taken = [0, 0]
	configure(new_files, new_ranks)
	build("")


func build(placement := START, captured := "") -> void:
	_make_materials()
	var style := board_finish if board_finish != "" else board_style if board_style != "" else piece_style
	var board: Array = _board_materials(style, files, ranks, square)
	# Fog of war draws through the surface's material, which boards of this size share: start clear.
	_surface_material = board[0]
	_surface_material.set_shader_parameter("vision_on", false)
	_surface_material.set_shader_parameter("goal_count", 0)
	var field := Vector2(square * files, square * ranks)
	_board_meshes.append(_box_mesh(self, board[1], Vector3(0, 0.012, 0),
		Vector3(field.x + 0.05, 0.024, field.y + 0.05)))
	var surface := PlaneMesh.new()
	surface.size = field
	_board_meshes.append(_mesh(self, surface, board[0], Vector3(0, SURFACE, 0)))
	_marks = Node3D.new()
	add_child(_marks)
	_tiles = Node3D.new()
	add_child(_tiles)
	_beer = BEER_SPILL.new()
	_beer.name = "Beer"
	_beer.square_size = square
	# Under the pieces' contact shadows (about 0.0005 up) and the move marks.
	_beer.lift = 0.0003
	add_child(_beer)
	_fire = FORGE_SPARKS.new()
	_fire.name = "Fire"
	_fire.square_size = square
	_fire.lift = 0.0003
	add_child(_fire)
	_hot = RED_HOT_SQUARE.new()
	_hot.name = "RedHot"
	_hot.square_size = square
	_hot.lift = 0.0003
	add_child(_hot)
	var rows := placement.split("/") if placement != "" else PackedStringArray()
	for row in rows.size():
		var rank := ranks - 1 - row
		var file := 0
		for symbol in rows[row]:
			if symbol.is_valid_int():
				file += symbol.to_int()
				continue
			_piece(self, square_center(file, rank), symbol)
			file += 1
	for symbol in captured:
		_piece(self, _taken_spot(symbol), symbol)


## The centre of the square at `file`, `rank` (rank 0 the light side's home rank), on the surface.
func square_center(file: int, rank: int) -> Vector3:
	return Vector3((file - (files - 1) * 0.5) * square, SURFACE, ((ranks - 1) * 0.5 - rank) * square)


## The centre of square `index` (rank * files + file, as the game numbers them), on the surface.
func square_point(index: int) -> Vector3:
	return square_center(index % files, index / files)


## The square (file, rank) under `local` (a point in the set's space), or (-1, -1) off the board.
func square_at(local: Vector3) -> Vector2i:
	var file := floori(local.x / square + files * 0.5)
	var rank := floori(ranks * 0.5 - local.z / square)
	if file < 0 or file >= files or rank < 0 or rank >= ranks:
		return Vector2i(-1, -1)
	return Vector2i(file, rank)


## The game's index (rank * files + file) of the square under `local`, or -1 off the board.
func square_index_at(local: Vector3) -> int:
	var at := square_at(local)
	return -1 if at.x < 0 else at.y * files + at.x


## Puts the set's pieces where the game has them. `pieces` holds {id, square, symbol} with
## squares numbered rank * files + file, and optionally `badges`: [{code, color}], the
## piece's abilities, shown as little tags beside it. The first call replaces the pieces
## built from the placement; after that, pieces that moved slide (knights hop) to their new
## squares, taken pieces are set aside off the board, and a pawn that promoted changes shape.
func show_pieces(pieces: Array, animate := true) -> void:
	if _live.is_empty():
		for child in get_children():
			if child is Node3D and child.has_meta("symbol"):
				remove_child(child)
				child.queue_free()
	var seen := {}
	for entry: Dictionary in pieces:
		var id: int = entry["id"]
		var symbol: String = entry["symbol"]
		var to := square_point(entry["square"])
		seen[id] = true
		var holder: Node3D = _live.get(id)
		# A Bouncer is the fat build of its piece.
		var fat := _has_badge(entry, "bouncer")
		# An Armored piece is the same build forged in metal.
		var armored := _has_badge(entry, "armored")
		var powered: bool = entry.get("powered", false)
		# Sick (carrying a disease): blotched with rot, once any gas bringing it has reached it.
		var sick: bool = entry.get("sick", false) and not _sick_hold.has(id)
		var changed: bool = holder and (holder.get_meta("symbol") != symbol
				or holder.get_meta("fat", false) != fat or holder.get_meta("armored", false) != armored
				or holder.get_meta("powered", false) != powered or holder.get_meta("sick", false) != sick)
		if changed:
			# Promoted (or gained or lost Bouncer or armour, or came into or out of sight): the old
			# shape goes, the new one stands where it ends up.
			var from := holder.position
			var broke: bool = holder.get_meta("armored", false) and not armored and symbol != UNKNOWN
			holder.queue_free()
			holder = _piece(self, from, symbol, fat, armored, powered, sick)
			_live[id] = holder
			if broke and animate:
				_armour_breaks(holder, symbol != symbol.to_upper())
		if not holder:
			holder = _piece(self, to, symbol, fat, armored, powered, sick)
			_live[id] = holder
		holder.set_meta("id", id)
		holder.set_meta("square", int(entry["square"]))
		holder.set_meta("entry", entry)
		_set_badges(holder, entry.get("badges", []))
		if holder.position.distance_to(to) > 0.001:
			if symbol.to_lower() == "n" and _has_badge(entry, "bouncer"):
				_leap_l(holder, to, animate)
			else:
				_slide(holder, to, symbol.to_lower() == "n", animate)
	for id: int in _live.keys():
		if not seen.has(id):
			var holder: Node3D = _live[id]
			_live.erase(id)
			_set_badges(holder, [])
			# A piece the fog hid shows what it was as it's taken off.
			if holder.get_meta("symbol") == UNKNOWN and reveal_taken.is_valid():
				var real: String = reveal_taken.call(id)
				if real != "":
					var from := holder.position
					holder.queue_free()
					holder = _piece(self, from, real)
			_slide(holder, _taken_spot(holder.get_meta("symbol")), true, animate)


## An Infected piece's gas (InnMatch.GasBursts): a cloud bursts out of `center` (the square it was
## taken on) and rolls over `squares` (game indices), hangs a moment and thins away
## (common/gas_cloud.gd). The pieces in `infected` (ids) only turn sick as it reaches them, so call
## this before show_pieces. Nothing stays behind but the sick pieces. With `reduced_motion` the
## cloud fades in and out over the squares without rolling out.
func gas_burst(center: int, squares: Array, infected: Array = [], reduced_motion := false) -> void:
	var points := []
	for index in squares:
		points.append(square_point(int(index)))
	var cloud := GAS_CLOUD.new()
	cloud.name = "Gas"
	cloud.square_size = square
	add_child(cloud)
	cloud.burst(square_point(center) + Vector3(0, 0.002, 0), points, reduced_motion)
	if infected.is_empty():
		return
	for id in infected:
		_sick_hold[int(id)] = true
	get_tree().create_timer(GAS_REACH).timeout.connect(func() -> void:
		for id in infected:
			_sick_hold.erase(int(id))
			_show_sick(int(id)))


## Rebuilds live piece `id` where it stands if its last entry's sickness isn't showing yet.
func _show_sick(id: int) -> void:
	var holder: Node3D = _live.get(id)
	if not holder:
		return
	var entry: Dictionary = holder.get_meta("entry", {})
	if not entry.get("sick", false) or holder.get_meta("sick", false):
		return
	var fresh := _piece(self, holder.position, String(holder.get_meta("symbol")), holder.get_meta("fat", false),
		holder.get_meta("armored", false), holder.get_meta("powered", false), true)
	fresh.set_meta("square", holder.get_meta("square", -1))
	fresh.set_meta("entry", entry)
	_set_badges(fresh, entry.get("badges", []))
	holder.queue_free()
	_live[id] = fresh


## The entry show_pieces last gave the live piece on a logical square ({id, square, symbol,
## badges}), or an empty dictionary.
func piece_entry_at(square_index: int) -> Dictionary:
	var holder := piece_at(square_index)
	return holder.get_meta("entry", {}) if holder else {}


## The live piece on a logical square; presentation hints must never include captured pieces.
func piece_at(square_index: int) -> Node3D:
	for holder: Node3D in _live.values():
		if holder.get_meta("square", -1) == square_index:
			return holder
	return null


## The squares of the goal tiles among `tiles` (show_tiles' entries), at most 4.
func _goal_tiles(tiles: Array) -> Array[int]:
	var found: Array[int] = []
	for entry: Dictionary in tiles:
		if entry.get("id", "") == GOAL_TILE and found.size() < 4:
			found.append(int(entry["square"]))
	return found


## The edge of the board all of `goal_squares` lie on, as the way out in (file, rank) steps:
## (0, 1) the dark side's back rank, (0, -1) the light side's, (-1, 0) and (1, 0) the outer files.
## Zero if there are none, or they don't share an edge.
func _goal_edge(goal_squares: Array[int]) -> Vector2i:
	if goal_squares.is_empty():
		return Vector2i.ZERO
	var low := Vector2i(files, ranks)
	var high := Vector2i(-1, -1)
	for index in goal_squares:
		var cell := Vector2i(index % files, index / files)
		low = low.min(cell)
		high = high.max(cell)
	if low.y == ranks - 1:
		return Vector2i(0, 1)
	if high.y == 0:
		return Vector2i(0, -1)
	if high.x == 0:
		return Vector2i(-1, 0)
	if low.x == files - 1:
		return Vector2i(1, 0)
	return Vector2i.ZERO


## Stands the gate arch on the frame behind goal squares that lie along one edge of the board,
## spanning them and facing in, so it reads as the way out (the town gate's first game); hides it
## when there are none (its second game) or they aren't on an edge.
func _show_gate(goal_squares: Array[int]) -> void:
	var out := _goal_edge(goal_squares)
	if out == Vector2i.ZERO:
		if _gate:
			_gate.visible = false
		return
	if not _gate:
		_gate = (load(GATE_ARCH) as PackedScene).instantiate()
		_gate.name = "GateArch"
		add_child(_gate)
		if gate_finish.size() == 2:
			for mesh: MeshInstance3D in _gate.find_children("*", "MeshInstance3D", true, false):
				for surface in mesh.mesh.get_surface_count():
					var iron := mesh.mesh.surface_get_material(surface).resource_name.to_lower().contains("iron")
					mesh.set_surface_override_material(surface, gate_finish[1 if iron else 0])
	_gate.visible = true
	var low := Vector2i(files, ranks)
	var high := Vector2i(-1, -1)
	for index in goal_squares:
		low = low.min(Vector2i(index % files, index / files))
		high = high.max(Vector2i(index % files, index / files))
	var turn: float = {Vector2i(0, 1): 0.0, Vector2i(0, -1): PI, Vector2i(-1, 0): PI * 0.5,
		Vector2i(1, 0): -PI * 0.5}[out]
	var span := (high.x - low.x + 1) if out.y != 0 else (high.y - low.y + 1)
	var middle := (square_center(low.x, low.y) + square_center(high.x, high.y)) * 0.5
	# On the frame's top, its front face along the playing field's edge.
	var edge := middle + Vector3(out.x, 0, -out.y) * square * 0.5
	edge.y = 0.024
	_gate.transform = Transform3D(Basis(Vector3.UP, turn).scaled_local(Vector3(square * span * 0.5, square, square)), edge)


## Fog of war: shades the squares in `dark` (game square indices, InnMatch.DarkSquares) and lifts
## the shade off the rest. Empty: no fog.
func show_vision(dark: Array, animate := true) -> void:
	if not _fog:
		# Made the first time there's fog, so boards without it carry nothing extra.
		if dark.is_empty() or not _surface_material:
			return
		var field := Vector2(square * files, square * ranks)
		_fog = VISION_FOG.new()
		_fog.name = "VisionFog"
		_fog.square_size = square
		_fog.board_rect = Rect2(-field * 0.5, field)
		_fog.board_material = _surface_material
		add_child(_fog)
	var points := {}
	for index in dark:
		points[int(index)] = square_point(int(index))
	_fog.sync(points, animate and _vision_shown)
	_vision_shown = true


## Marks the special squares: `tiles` holds {square, name, color} and optionally `id` (the
## tile's id). Each gets a tint over the square with its name written on it, except Slippery
## squares (id "slippery"), which get a beer puddle instead: squares that turned slippery since
## the last call get beer spilled on them, and puddles whose square isn't slippery any more dry off.
## Red hot squares (id "red-hot") glow like hot iron (common/red_hot_square.gd).
## Fire squares (id "fire") likewise burn as embers and small flames: new ones catch from a shower
## of sparks, and ones that went out die down to a scorch that fades (common/forge_sparks.gd).
func show_tiles(tiles: Array) -> void:
	if not _tiles:
		return
	for child in _tiles.get_children():
		child.queue_free()
	var beer := {}
	var fire := {}
	var hot := {}
	var goals := PackedVector2Array()
	var goal_squares: Array[int] = []
	var gate_arch := _goal_edge(_goal_tiles(tiles)) != Vector2i.ZERO
	for entry: Dictionary in tiles:
		if entry.get("id", "") == BEER_TILE:
			beer[int(entry["square"])] = square_point(entry["square"])
			continue
		if entry.get("id", "") == FIRE_TILE:
			fire[int(entry["square"])] = square_point(entry["square"])
			continue
		if entry.get("id", "") == RED_HOT_TILE:
			hot[int(entry["square"])] = square_point(entry["square"])
			continue
		var at := square_point(entry["square"])
		if entry.get("id", "") == GOAL_TILE and goals.size() < 4:
			# Washed gold by the board's own shader (no extra mesh or material); named by the gate
			# arch behind them if they're on an edge (_show_gate), else by a label on each.
			var index := int(entry["square"])
			goals.append(Vector2(index % files, ranks - 1 - index / files))
			goal_squares.append(index)
			if gate_arch:
				continue
			var gate_label := _tag(String(entry.get("name", "")), Color(1.0, 0.92, 0.7), square * 0.2)
			gate_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			gate_label.rotation.x = -PI * 0.5
			gate_label.position = at + Vector3(0, 0.002, square * 0.3)
			_tiles.add_child(gate_label)
			continue
		var color: Color = entry.get("color", Color.ORCHID)
		var tint := StandardMaterial3D.new()
		tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tint.albedo_color = Color(color, 0.5)
		var plane := PlaneMesh.new()
		plane.size = Vector2(square * 0.94, square * 0.94)
		_mesh(_tiles, plane, tint, at + Vector3(0, 0.0006, 0))
		var label := _tag(String(entry.get("name", "")), color.lightened(0.5), square * 0.2)
		label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		label.rotation.x = -PI * 0.5
		label.position = at + Vector3(0, 0.002, square * 0.3)
		_tiles.add_child(label)
	if _surface_material:
		_surface_material.set_shader_parameter("goal_count", goals.size())
		if goals.size() > 0:
			_surface_material.set_shader_parameter("goal_cells", goals)
	_show_gate(goal_squares)
	_beer.sync(beer, _tiles_shown)
	_fire.sync(fire, _tiles_shown)
	_hot.sync(hot, _tiles_shown)
	_tiles_shown = true


## Throws beer onto `squares` (game indices), a beat apart, leaving a puddle on each until
## dry_beer. The beer comes from the far (dark) side, the bartender's. With `animate` false the
## puddles are just there.
## With `source` (a world-space point, e.g. the lip of the bartender's mug) the beer arcs out of it.
func spill_beer(squares: Array, animate := true, source: Variant = null) -> void:
	var points := {}
	for index: int in squares:
		points[index] = square_point(index)
	_beer.spill_all(points, animate, _beer.to_local(source) if source is Vector3 else null)


## Dries the beer off `squares` (game indices); a short fade unless `animate` is false.
func dry_beer(squares: Array, animate := true) -> void:
	for index: int in squares:
		_beer.dry(index, animate)


## The squares with a beer puddle on them.
func beer_squares() -> Array:
	return _beer.puddle_keys() if _beer else []


## The beer node itself (common/beer_spill.gd), for its `settled` and `dried` signals.
func beer() -> Node3D:
	return _beer


## Lights fires on `squares` (game indices), a beat apart, each burning until douse_fire. With
## `source` (a world-space point, e.g. where the smith's hammer struck) the sparks arc out of it
## and burst from it; otherwise they shower down. With `animate` false the fires are just there.
func ignite_fire(squares: Array, animate := true, source: Variant = null) -> void:
	var points := {}
	for index: int in squares:
		points[index] = square_point(index)
	_fire.ignite_all(points, animate, _fire.to_local(source) if source is Vector3 else null)


## Lets the fires on `squares` (game indices) die down to a scorch that fades; at once unless
## `animate`.
func douse_fire(squares: Array, animate := true) -> void:
	for index: int in squares:
		_fire.douse(index, animate)


## The squares with a fire burning on them.
func fire_squares() -> Array:
	return _fire.fire_keys() if _fire else []


## The fire node itself (common/forge_sparks.gd), for its `lit` and `out` signals and `burst`.
func fire() -> Node3D:
	return _fire


## The red-hot squares node (common/red_hot_square.gd), to quench a square as the hammer lands.
func hot() -> Node3D:
	return _hot


## The squares glowing red hot.
func hot_squares() -> Array:
	return _hot.hot_keys() if _hot else []


## Lights the board: `chosen` the picked-up piece's square, `reach` where it can go (those
## in `threat` are captures), `last` the two squares of the last move, `check` a king in
## check. Squares are rank * files + file; -1 for none.
func mark(chosen: int, reach: Array, threat: Array, last: Array, check := -1) -> void:
	for child in _marks.get_children():
		child.queue_free()
	for index: int in last:
		_square_glow(index, _last, 0.94, 0.0008)
	if check >= 0:
		_square_glow(check, _check, 0.94, 0.0012)
	if chosen >= 0:
		_square_glow(chosen, _chosen, 0.94, 0.0016)
	for index: int in reach:
		if index in threat:
			# A capture: a ring round the edge of the square, under the piece.
			for side in 4:
				var along := Vector3(square * 0.84, 0.002, square * 0.12)
				var offset := Vector3(0, 0, square * 0.36)
				if side >= 2:
					along = Vector3(along.z, along.y, along.x)
					offset = Vector3(offset.z, 0, offset.x)
				if side % 2 == 1:
					offset = -offset
				_box_mesh(_marks, _threat, square_point(index) + offset + Vector3(0, 0.001, 0), along)
		else:
			var dot := CylinderMesh.new()
			dot.top_radius = square * 0.17
			dot.bottom_radius = square * 0.17
			dot.height = 0.003
			dot.radial_segments = 8
			dot.rings = 1
			_mesh(_marks, dot, _reach, square_point(index) + Vector3(0, 0.0015, 0))


func _square_glow(index: int, material: Material, fill: float, lift: float) -> void:
	var glow := PlaneMesh.new()
	glow.size = Vector2(square * fill, square * fill)
	_mesh(_marks, glow, material, square_point(index) + Vector3(0, lift, 0))


## A piece's ability tags: one short code per ability, in its colour, floating just over the
## piece's head so it's clear whose they are. Rebuilt only when they change.
func _set_badges(holder: Node3D, badges: Array) -> void:
	var codes: Array[String] = []
	# Armored needs no tag: the piece itself is metal.
	badges = badges.filter(func(badge: Dictionary) -> bool: return badge.get("id", "") != "armored")
	for badge: Dictionary in badges:
		codes.append(String(badge["code"]))
	var key := ",".join(codes)
	if holder.get_meta("badges", "") == key:
		return
	holder.set_meta("badges", key)
	for child in holder.get_children():
		if child is Label3D:
			holder.remove_child(child)
			child.queue_free()
	var kind := maxi(KINDS.find(String(holder.get_meta("symbol")).to_lower()), 0)
	var codes_text := " ".join(codes)
	if codes_text != "":
		var first: Dictionary = badges[0]
		var label := _tag(codes_text, first.get("color", Color.WHITE) if badges.size() == 1 else Color("f4e2b8"),
			square * 0.3)
		label.position = Vector3(0, square * (PIECE_HEIGHTS[kind] + 0.2), 0)
		holder.add_child(label)


## The piece with game id `id` (InnMatch.Pieces), on the board or set aside after it was taken;
## null if the set never showed it.
func piece_holder(id: int) -> Node3D:
	if _live.has(id):
		return _live[id]
	for child in get_children():
		if child is Node3D and child.has_meta("symbol") and child.get_meta("id", -1) == id:
			return child
	return null


## A short label drawn over everything, `height` tall.
func _tag(text: String, color: Color, height: float) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 48
	label.pixel_size = height / 48.0
	label.outline_size = 14
	label.modulate = color
	label.outline_modulate = Color(0.05, 0.03, 0.02)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 2
	label.outline_render_priority = 1
	return label


## Where the next taken piece of `symbol`'s colour stands, off the board's right-hand edge on
## the side of the player who took it: light pieces by dark's home rank, dark ones by light's.
func _taken_spot(symbol: String) -> Vector3:
	var light := symbol != UNKNOWN and symbol == symbol.to_upper()
	var side := 0 if light else 1
	var n: int = _taken[side]
	_taken[side] += 1
	var half := Vector2(square * files, square * ranks) * 0.5
	var z: float = (half.y - 0.02 - n * 0.035) * (-1.0 if light else 1.0)
	return Vector3(half.x + 0.05 + 0.03 * (n % 2), 0.0, z)


func _slide(holder: Node3D, to: Vector3, hop: bool, animate: bool) -> void:
	if not animate:
		holder.position = to
		return
	var from := holder.position
	var lift := 0.05 if hop else 0.012
	var tween := holder.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(func(t: float) -> void:
		holder.position = from.lerp(to, t) + Vector3(0, lift * sin(t * PI), 0),
		0.0, 1.0, MOVE_SECONDS)


## A Bouncer knight walks its L: the long leg, then the short leg (the way its knock goes),
## hopping a little over each leg. Any other move falls back to the plain hop.
func _leap_l(holder: Node3D, to: Vector3, animate: bool) -> void:
	var from := holder.position
	var d := to - from
	if not animate or is_zero_approx(d.x) or is_zero_approx(d.z) or is_equal_approx(absf(d.x), absf(d.z)):
		_slide(holder, to, true, animate)
		return
	var corner := from + (Vector3(d.x, 0, 0) if absf(d.x) > absf(d.z) else Vector3(0, 0, d.z))
	var first := from.distance_to(corner) / (from.distance_to(corner) + corner.distance_to(to))
	var lift := 0.05
	var tween := holder.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(func(t: float) -> void:
		var leg := t / first if t < first else (t - first) / (1.0 - first)
		var at := from.lerp(corner, leg) if t < first else corner.lerp(to, leg)
		holder.position = at + Vector3(0, lift * sin(leg * PI), 0),
		0.0, 1.0, MOVE_SECONDS * 1.6)


static func _has_badge(entry: Dictionary, id: String) -> bool:
	for badge: Dictionary in entry.get("badges", []):
		if badge.get("id", "") == id:
			return true
	return false


func _make_materials() -> void:
	if _chosen:
		return
	# Candle-gold for your piece and its moves, ember red for captures and check, a dull
	# amber wash for the last move played.
	_chosen = _see_through(_glowing(Color("ffb648"), 0.9), 0.55)
	_reach = _glowing(Color("ffc860"), 1.1)
	_threat = _glowing(Color("ff5a2a"), 1.2)
	_last = _see_through(_glowing(Color("d88a34"), 0.8), 0.6)
	_check = _see_through(_glowing(Color("ff3a1a"), 1.0), 0.55)


## The playing surface's and the frame's materials for board `style`
## (assets/boards/styles/<style>.gdshader, or a BOARD_VARIANTS entry) at one board size, made once each.
static func _board_materials(style: String, board_files: int, board_ranks: int, size: float) -> Array:
	var key := "%s/%dx%d" % [style, board_files, board_ranks]
	if not _boards.has(key):
		var variant: Array = BOARD_VARIANTS.get(style, [style, {}])
		var shader: Shader = load("res://assets/boards/styles/%s.gdshader" % variant[0])
		var pair := []
		for is_frame in [false, true]:
			var material := ShaderMaterial.new()
			material.shader = shader
			for uniform: String in variant[1]:
				material.set_shader_parameter(uniform, variant[1][uniform])
			material.set_shader_parameter("frame", is_frame)
			material.set_shader_parameter("square_size", size)
			material.set_shader_parameter("board_size", Vector2(board_files, board_ranks))
			pair.append(material)
		_boards[key] = pair
	return _boards[key]


static func _see_through(material: StandardMaterial3D, alpha: float) -> StandardMaterial3D:
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color.a = alpha
	return material


## One piece standing at `at` (the board surface under its foot), built under its own node
## (returned) so it can be moved. The pieces are the high-resolution maple and walnut
## set (assets/pieces/wood_hd), scaled from its 1.45-unit squares to this board's; `fat` is
## its fat build (a Bouncer's); `armored` forges it in steel (light) or blackened iron (dark).
func _piece(parent: Node3D, at: Vector3, symbol: String, fat := false, armored := false, powered := false,
		sick := false) -> Node3D:
	var holder := Node3D.new()
	holder.position = at
	holder.set_meta("symbol", symbol)
	holder.set_meta("fat", fat)
	holder.set_meta("armored", armored)
	holder.set_meta("powered", powered)
	holder.set_meta("sick", sick and symbol != UNKNOWN)
	parent.add_child(holder)
	if symbol == UNKNOWN:
		# Fog of war: an enemy out of sight, whatever it is (wood_hd_piece.gd's unknown kind).
		var unknown := WOOD_PIECE.new() as Node3D
		unknown.set("piece_kind", "unknown")
		unknown.set("dark_wood", true)
		unknown.set("style", piece_style)
		unknown.set("empowered", powered)
		unknown.scale = Vector3.ONE * (square / WOOD_SQUARE)
		unknown.rotation.y = PI
		holder.add_child(unknown)
		return holder
	var light := symbol == symbol.to_upper()
	# Anything that isn't one of the six standard pieces stands as a pawn.
	var kind := maxi(KINDS.find(symbol.to_lower()), 0)
	var model := WOOD_PIECE.new() as Node3D
	model.set("piece_kind", WOOD_KINDS[kind])
	model.set("dark_wood", not light)
	model.set("style", piece_style)
	model.set("fat", fat)
	model.set("armored", armored)
	model.set("sick", sick)
	model.scale = Vector3.ONE * (square / WOOD_SQUARE)
	# The wood knight faces +X; turn it to look across the board at the other side.
	model.rotation.y = deg_to_rad((90.0 if kind == 1 else 0.0) + (0.0 if light else 180.0))
	holder.add_child(model)
	return holder


## The armour on `holder` (just rebuilt bare) breaks: the piece jolts and a few plates of its
## metal fly off and drop. The plates reuse the pieces' own armour material, so this adds no
## shader, and free themselves when done.
func _armour_breaks(holder: Node3D, dark: bool) -> void:
	var jolt := create_tween()
	holder.scale = Vector3(1.18, 0.82, 1.18)
	jolt.tween_property(holder, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var plate_material: Material = WOOD_PIECE._material(4 if dark else 3, false, "wood")
	var plate := BoxMesh.new()
	plate.size = Vector3(0.22, 0.05, 0.16) * square
	var count := 6
	for i in count:
		var shard := MeshInstance3D.new()
		shard.mesh = plate
		shard.material_override = plate_material
		shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var angle := TAU * (i + randf() * 0.5) / count
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var start := holder.position + Vector3(0, square * (0.25 + 0.4 * randf()), 0) + out * square * 0.15
		shard.position = start
		shard.rotation = Vector3(randf(), randf(), randf()) * TAU
		add_child(shard)
		var land := holder.position + out * square * (0.45 + 0.25 * randf()) + Vector3(0, 0.002, 0)
		var peak := square * (0.35 + 0.25 * randf())
		var spin := Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2)) * TAU
		var turn0 := shard.rotation
		var fly := create_tween()
		fly.tween_method(func(t: float) -> void:
			shard.position = start.lerp(land, t) + Vector3(0, peak * 4.0 * t * (1.0 - t), 0)
			shard.rotation = turn0 + spin * t,
			0.0, 1.0, 0.45)
		fly.tween_interval(0.35)
		fly.tween_property(shard, "scale", Vector3.ZERO, 0.25)
		fly.tween_callback(shard.queue_free)

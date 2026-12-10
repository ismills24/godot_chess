extends Node3D
## Fog of war on a board: the squares the player can't see right now are dimmed by a dark,
## faintly blue-grey murk. The dimming is strong (about 75% darker) but see-through, so a square in
## the dark still reads as a board square, and the darkness has soft edges: it thins out across the
## border into the squares that can be seen, and rounds off at the corners, so it reads as
## darkness drifting over the board rather than as black tiles. Pieces are not touched: they stand
## over it (it lies under their contact shadows and the move marks).
##
## Like common/red_hot_square.gd it works at any board scale (`square_size`), squares are keyed by
## the game's square index and placed at a point in this node's parent space: the centre of the
## square on the playing surface.
##
## - `sync(points)` darkens exactly the squares in `points` ({key: centre}): new ones fade dark,
##   ones no longer listed fade back (over FADE_SECONDS; at once with `animate` false, or
##   `sync_now`, or with `reduced_motion`).
## - `clear()` takes all the darkness away at once.
## - `board_rect` (optional, parent space XZ: position = the corner at -x/-z, size = the playing
##   field) keeps the darkness on the board: a dark square at the board's edge stays dark right out
##   to the frame instead of thinning out over it, and nothing spills onto the frame.
##
## Board mode (`board_material` set, with `board_rect`): no plane at all. The texture goes to the
## board surface's own material (assets/boards/styles/common.gdshaderinc: vision_on, vision_mask,
## vision_uv), which mixes the murk into the board's colour, so the fog costs no mesh, material or
## shader of its own. chess_set.gd uses this; the plane is for surfaces without that shader.
##
## Cost (docs/PERFORMANCE.md): no new shader and no light. The whole fog is ONE plane (one draw
## call, whatever the board size) over the board (or round the dark squares), with a material set up
## exactly like the other board effects' (unshaded, see-through, one texture, no fog: the same
## generated shader as common/red_hot_square.gd). Its texture is a small generated image,
## PIXELS per square plus a pixel of border, holding the murk and how dark each point is; it is
## rewritten (ImageTexture.update) only when the dark squares change and on each frame of a fade
## (a 10x10 board is 82x82 px), and the node only processes while fading. Nothing here touches
## the game, and nothing is random.

const FADE_SECONDS := 0.25
## How dark a fully hidden square gets: the murk's colour (linear) and its strength (0 none, 1 opaque).
const MURK := Color(0.025, 0.032, 0.055)
const DARKNESS := 0.8
## Texture pixels per square side; the soft edge is drawn with these (and linear filtering).
const PIXELS := 8
## The soft edge, in terms of the darkness blended linearly between square centres: fully dark
## above EDGE_HI, clear below EDGE_LO. (0.3, 0.8): full darkness to within 0.2 of a square of the
## border, thinning out to nothing 0.3 of a square into the visible square.
const EDGE_LO := 0.3
const EDGE_HI := 0.8
## The murk's drifting patches: noise units per square (about one patch a square), and how much
## they thin the fog.
const MURK_SCALE := 24.0
const MURK_THIN := 0.1

## The width of one board square, in parent space.
@export var square_size := 0.055
## How far above the playing surface the fog lies (under the pieces' contact shadows, ~0.0005,
## and the move marks).
@export var lift := 0.0003
## The playing field in parent space (XZ), if known; see above. Empty: the fog may thin out past
## the outermost dark squares.
@export var board_rect := Rect2()
## The board surface's material (a board style shader, which includes common.gdshaderinc): when
## set, the fog is drawn by it instead of by a plane of its own. Needs board_rect.
@export var board_material: ShaderMaterial
## No fading: squares go dark and clear at once.
@export var reduced_motion := false
## Visual layers the fog is drawn on.
@export_flags_3d_render var layers := 1:
	set(value):
		layers = value
		if _instance:
			_instance.layers = value

## Lattice cell (Vector2i) -> [shown darkness 0..1, target 0 or 1].
var _cells := {}
## The surface height the points lie at, and the lattice anchor (a square centre) when no
## board_rect is given.
var _surface := 0.0
var _anchor := Vector3.ZERO
var _anchored := false
var _instance: MeshInstance3D
var _plane: PlaneMesh
var _material: StandardMaterial3D
var _image: Image
var _texture: ImageTexture
## The area the texture covers, in cells [first, last], and its murk (per pixel, alpha factor and
## blue tint), kept while the area stays the same.
var _area_lo := Vector2i.ZERO
var _area_hi := Vector2i(-1, -1)
var _murk := PackedFloat32Array()
var _pixels := PackedByteArray()

static var _noise: FastNoiseLite


func _ready() -> void:
	set_process(false)


## Darkens exactly the squares in `points` ({key: centre in parent space}); the rest clear.
func sync(points: Dictionary, animate := true) -> void:
	_make_shared()
	var wanted := {}
	for key: int in points:
		var at: Vector3 = points[key]
		if not _anchored:
			_anchor = at
			_anchored = true
		_surface = at.y
		wanted[_cell_of(at)] = true
	for cell: Vector2i in _cells:
		(_cells[cell] as Array)[1] = 1.0 if wanted.has(cell) else 0.0
	for cell: Vector2i in wanted:
		if not _cells.has(cell):
			_cells[cell] = [0.0, 1.0]
	if not animate or reduced_motion:
		for cell: Vector2i in _cells:
			var state: Array = _cells[cell]
			state[0] = state[1]
		_settle()
		_rebuild()
		set_process(false)
		return
	_rebuild()
	set_process(true)


## `sync` without the fade.
func sync_now(points: Dictionary) -> void:
	sync(points, false)


## Takes every bit of darkness away at once.
func clear() -> void:
	_cells.clear()
	_anchored = false
	set_process(false)
	_show(false)


## The squares dark or going dark, as lattice cells (for tests and previews).
func dark_count() -> int:
	return _cells.values().filter(func(state: Array) -> bool: return state[1] > 0.5).size()


func _process(delta: float) -> void:
	var step := delta / FADE_SECONDS
	var moving := false
	for cell: Vector2i in _cells:
		var state: Array = _cells[cell]
		state[0] = move_toward(state[0], state[1], step)
		moving = moving or state[0] != state[1]
	if not moving:
		_settle()
		set_process(false)
	_rebuild()


## Drops squares that have cleared completely.
func _settle() -> void:
	for cell: Vector2i in _cells.keys():
		var state: Array = _cells[cell]
		if state[0] <= 0.0 and state[1] <= 0.0:
			_cells.erase(cell)


func _cell_of(at: Vector3) -> Vector2i:
	if board_rect.has_area():
		return Vector2i(floori((at.x - board_rect.position.x) / square_size),
			floori((at.z - board_rect.position.y) / square_size))
	return Vector2i(roundi((at.x - _anchor.x) / square_size), roundi((at.z - _anchor.z) / square_size))


## The board's cells, if board_rect is known: [first, last] inclusive.
func _board_cells() -> Array:
	var count := Vector2i(roundi(board_rect.size.x / square_size), roundi(board_rect.size.y / square_size))
	return [Vector2i.ZERO, count - Vector2i.ONE]


## Where lattice coordinate `u` (in squares; integers are square centres) lies in parent XZ.
func _place(u: Vector2) -> Vector2:
	if board_rect.has_area():
		return board_rect.position + (u + Vector2(0.5, 0.5)) * square_size
	return Vector2(_anchor.x, _anchor.z) + u * square_size


## Redraws the fog's texture from the squares' current darkness. The darkness at each pixel is the
## squares' darkness blended linearly between square centres, then sharpened by smoothstep into a
## soft edge round the border (EDGE_LO, EDGE_HI), thinned a little by the murk's patches.
func _rebuild() -> void:
	if _cells.is_empty():
		_show(false)
		return
	var clamped := board_rect.has_area()
	var board_lo := Vector2i(-(1 << 20), -(1 << 20))
	var board_hi := Vector2i(1 << 20, 1 << 20)
	var lo: Vector2i
	var hi: Vector2i
	if clamped:
		var board: Array = _board_cells()
		board_lo = board[0]
		board_hi = board[1]
		lo = board_lo
		hi = board_hi
	else:
		# Round the dark squares, with a square's margin for the edge they spill into.
		lo = Vector2i(1 << 20, 1 << 20)
		hi = -lo
		for cell: Vector2i in _cells:
			lo = Vector2i(mini(lo.x, cell.x), mini(lo.y, cell.y))
			hi = Vector2i(maxi(hi.x, cell.x), maxi(hi.y, cell.y))
		lo -= Vector2i.ONE
		hi += Vector2i.ONE
	if lo != _area_lo or hi != _area_hi:
		_resize(lo, hi)
	var cells := hi - lo + Vector2i.ONE
	var width := cells.x * PIXELS + 2
	var height := cells.y * PIXELS + 2
	# Each square's darkness in a grid one square wider all round (off the board: the nearest board
	# square's).
	var grid_w := cells.x + 2
	var grid_h := cells.y + 2
	var shown := PackedFloat32Array()
	shown.resize(grid_w * grid_h)
	for gy in grid_h:
		for gx in grid_w:
			var cell := (lo + Vector2i(gx - 1, gy - 1)).clamp(board_lo, board_hi)
			var state: Variant = _cells.get(cell)
			shown[gy * grid_w + gx] = 0.0 if state == null else (state as Array)[0]
	# For each pixel column (and row): the square centre before it, in the grid, and how far past.
	# Pixel 1 starts at the area's first cell edge (lattice lo - 0.5); pixel 0 is the border.
	var col_cell := PackedInt32Array()
	var col_t := PackedFloat32Array()
	col_cell.resize(width)
	col_t.resize(width)
	for x in width:
		var u := -0.5 + (x - 0.5) / PIXELS
		col_cell[x] = clampi(floori(u), -1, cells.x - 1) + 1
		col_t[x] = u - floorf(u)
	var row_cell := PackedInt32Array()
	var row_t := PackedFloat32Array()
	row_cell.resize(height)
	row_t.resize(height)
	for y in height:
		var v := -0.5 + (y - 0.5) / PIXELS
		row_cell[y] = clampi(floori(v), -1, cells.y - 1) + 1
		row_t[y] = v - floorf(v)
	var any := false
	var p := 0
	for y in height:
		var base := row_cell[y] * grid_w
		var ty := row_t[y]
		for x in width:
			var k := base + col_cell[x]
			var tx := col_t[x]
			var top := lerpf(shown[k], shown[k + 1], tx)
			var bottom := lerpf(shown[k + grid_w], shown[k + grid_w + 1], tx)
			var a := smoothstep(EDGE_LO, EDGE_HI, lerpf(top, bottom, ty))
			var alpha := roundi(a * DARKNESS * _murk[p] * 255.0)
			_pixels[p * 4 + 3] = alpha
			any = any or alpha > 0
			p += 1
	if not any:
		_show(false)
		return
	_image.set_data(width, height, false, Image.FORMAT_RGBA8, _pixels)
	_texture.update(_image)
	_show(true)


func _show(on: bool) -> void:
	if board_material:
		board_material.set_shader_parameter("vision_on", on)
	elif _instance:
		_instance.visible = on


func _exit_tree() -> void:
	# The board's material outlives this node (chess_set.gd shares it between boards of a size).
	if board_material:
		board_material.set_shader_parameter("vision_on", false)


## Sizes the plane and its texture to cover cells `lo`..`hi`, and paints the murk's colour.
func _resize(lo: Vector2i, hi: Vector2i) -> void:
	_area_lo = lo
	_area_hi = hi
	var cells := hi - lo + Vector2i.ONE
	var width := cells.x * PIXELS + 2
	var height := cells.y * PIXELS + 2
	# The plane's (or the board's) UVs span 0..1: draw the inner pixels over it, so the border pixel
	# (a copy of the edge) is all that the filter blends in at the edge, never the far side.
	var scale := Vector2(float(width - 2) / width, float(height - 2) / height)
	var offset := Vector2(1.0 / width, 1.0 / height)
	if board_material:
		board_material.set_shader_parameter("vision_uv", Vector4(scale.x, scale.y, offset.x, offset.y))
	else:
		_plane.size = Vector2(cells) * square_size
		var middle := _place((Vector2(lo) + Vector2(hi)) * 0.5)
		_instance.transform = transform.affine_inverse() * Transform3D(Basis.IDENTITY,
			Vector3(middle.x, _surface + lift, middle.y))
		_material.uv1_scale = Vector3(scale.x, scale.y, 1.0)
		_material.uv1_offset = Vector3(offset.x, offset.y, 0.0)
	_murk.resize(width * height)
	_pixels.resize(width * height * 4)
	var base := MURK
	var p := 0
	for y in height:
		for x in width:
			# The murk's patches, fixed to the board: the noise is read at the pixel's place in squares.
			var at := Vector2(lo) + Vector2(x - 1.5, y - 1.5) / PIXELS
			var n := _noise.get_noise_2d(at.x * MURK_SCALE, at.y * MURK_SCALE) * 0.5 + 0.5
			_murk[p] = lerpf(1.0 - MURK_THIN, 1.0, n)
			_pixels[p * 4] = roundi(base.r * lerpf(0.9, 1.0, n) * 255.0)
			_pixels[p * 4 + 1] = roundi(base.g * lerpf(0.92, 1.0, n) * 255.0)
			_pixels[p * 4 + 2] = roundi(base.b * 255.0)
			_pixels[p * 4 + 3] = 0
			p += 1
	_image = Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, _pixels)
	if _texture == null or _texture.get_width() != width or _texture.get_height() != height:
		_texture = ImageTexture.create_from_image(_image)
		if board_material:
			board_material.set_shader_parameter("vision_mask", _texture)
		else:
			_material.albedo_texture = _texture
	else:
		_texture.update(_image)


func _make_shared() -> void:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_noise.frequency = 0.045
		_noise.fractal_octaves = 3
		_noise.seed = 31
	if _instance or board_material:
		return
	# Exactly the other board effects' material (common/red_hot_square.gd), so the same generated
	# shader: unshaded, see-through, one texture, no fog. render_priority and the UV scale are
	# uniforms and don't make a new shader.
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.disable_fog = true
	# Before the pieces' contact shadows and the move marks (priority 0).
	_material.render_priority = -1
	_plane = PlaneMesh.new()
	_instance = MeshInstance3D.new()
	_instance.name = "Fog"
	_instance.mesh = _plane
	_instance.material_override = _material
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_instance.layers = layers
	_instance.visible = false
	add_child(_instance)

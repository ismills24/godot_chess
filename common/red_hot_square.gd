extends Node3D
## Red-hot squares: how a Red hot tile (the forge's hammer target, `red-hot`) is shown. The whole
## square glows like steel at forging heat, white-yellow in the middle fading to deep cherry red at
## its edges, pulsing like iron in the fire, a soft warm wash spills
## onto the squares round it, and a few embers drift up off it. Like common/forge_sparks.gd it works
## at any board scale (`square_size`), squares are keyed by the game's square index and placed at a
## point in this node's parent space: the centre of the square on the playing surface.
##
## - `heat(key, at)` brings a square up to red heat (from dark, over HEAT_SECONDS). It glows until
##   `quench(key)`.
## - `quench(key)` is the blow landing: the square flares white-hot, then cools through dull red to
##   nothing.
## - `sync(points)` shows exactly the squares in `points` ({key: centre}), heating new ones and
##   quenching the ones that went. It only quenches squares it heated itself.
##
## Cost (docs/PERFORMANCE.md): no new shader. The glow, its wash and the embers are unshaded
## see-through textured StandardMaterial3Ds, the same generated shader as the forge's fires and a
## prop's soft contact shadow; the embers are one MultiMesh, as the fires' sparks are. Each hot
## square adds two planes. The node only processes while a square is hot. The flicker and the
## embers are for show only: nothing here touches the game.

## A square has come up to full heat.
signal heated(key: int)
## A quenched square has cooled off and gone.
signal cooled(key: int)

const HEAT_SECONDS := 0.7
const FLARE_SECONDS := 0.06
const COOL_SECONDS := 1.1
const EMBERS_PER_SQUARE := 14
const MAX_EMBERS := 36
## How far over the board the embers rise, in squares, and how long one takes.
const EMBER_RISE := 1.5
const EMBER_SECONDS := 1.6
## The metal's tint at full heat, as the blow lands, and cooled.
const HOT := Color(1.15, 1.08, 1.0, 1)
const FLARE := Color(1.7, 1.55, 1.3, 1)
const DULL := Color(0.55, 0.16, 0.08, 0.0)
## The warm wash over the squares round it.
const WASH := Color(1.0, 0.42, 0.14, 1.0)

## The width of one board square.
var square_size := 1.0
## How far above the surface the glow lies (under the pieces' contact shadows).
var lift := 0.0
## Steady glow and no embers.
var reduced_motion := false

## key -> {at, plate, wash, plate_material, wash_material, heat, tween, phase, cooling}.
var _squares := {}
var _synced := {}
var _time := 0.0
var _embers: MultiMeshInstance3D
var _plate_mesh: PlaneMesh
var _wash_mesh: PlaneMesh

static var _plate_texture: ImageTexture
static var _wash_texture: ImageTexture
static var _ember_material: StandardMaterial3D


func _ready() -> void:
	set_process(false)


## Heats square `key`, centred at `at`, up to red heat; at once with `animate` false.
func heat(key: int, at: Vector3, animate := true) -> void:
	_make_shared()
	var square: Dictionary = _squares.get(key, {})
	if not square.is_empty() and square["cooling"]:
		_remove(key)
		square = {}
	if not square.is_empty():
		return
	square = _make_square(key, at)
	if not animate or reduced_motion:
		square["heat"] = 1.0
		_paint(square)
		heated.emit(key)
		set_process(true)
		return
	var tween := create_tween()
	square["tween"] = tween
	tween.tween_method(func(v: float) -> void: square["heat"] = v, 0.0, 1.0, HEAT_SECONDS) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: heated.emit(key))
	set_process(true)


## The blow lands on square `key`: it flares white-hot and cools off (at once with `animate` false).
func quench(key: int, animate := true) -> void:
	_synced.erase(key)
	var square: Dictionary = _squares.get(key, {})
	if square.is_empty() or square["cooling"]:
		return
	if not animate or reduced_motion:
		_remove(key)
		cooled.emit(key)
		return
	square["cooling"] = true
	_stop(square)
	var tween := create_tween()
	square["tween"] = tween
	tween.tween_method(func(v: float) -> void: square["flare"] = v, 0.0, 1.0, FLARE_SECONDS)
	tween.tween_method(func(v: float) -> void:
		square["flare"] = 1.0 - v
		square["heat"] = 1.0 - v, 0.0, 1.0, COOL_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void:
		if _squares.get(key) == square:
			_remove(key)
		cooled.emit(key))


func is_hot(key: int) -> bool:
	return _squares.has(key) and not _squares[key]["cooling"]


func hot_keys() -> Array:
	return _squares.keys().filter(is_hot)


## Shows exactly the squares in `points` ({key: centre}) red hot: new ones heat up, ones no longer
## listed are quenched. Squares heated by hand are kept.
func sync(points: Dictionary, animate := true) -> void:
	for key: int in _synced.keys():
		if not points.has(key):
			quench(key, animate)
	for key: int in points:
		if not is_hot(key):
			heat(key, points[key], animate)
		_synced[key] = true


func _process(delta: float) -> void:
	_time += delta
	for square: Dictionary in _squares.values():
		_paint(square)
	_draw_embers()
	if _squares.is_empty():
		_embers.visible = false
		set_process(false)


## The metal's colour this frame: its heat, a slow throb, and any flare from the blow.
func _paint(square: Dictionary) -> void:
	var heat_now: float = square["heat"]
	var throb := 1.0 if reduced_motion else 0.88 + 0.12 * sin(_time * 3.4 + square["phase"]) * sin(_time * 1.3 + square["phase"] * 0.5)
	var color := DULL.lerp(HOT, heat_now)
	color = Color(color.r * throb, color.g * throb, color.b * throb, color.a)
	color = color.lerp(FLARE, square.get("flare", 0.0))
	(square["plate_material"] as StandardMaterial3D).albedo_color = color
	(square["wash_material"] as StandardMaterial3D).albedo_color = Color(WASH, WASH.a * heat_now * throb
		+ 0.3 * square.get("flare", 0.0))


## Embers drifting up off each hot square, each on its own loop: rising, swaying and fading.
func _draw_embers() -> void:
	var multimesh := _embers.multimesh
	var count := 0
	if not reduced_motion:
		var s := square_size
		for square: Dictionary in _squares.values():
			var heat_now: float = square["heat"]
			if heat_now <= 0.05:
				continue
			var at: Vector3 = square["at"]
			for ember: Array in square["embers"]:
				if count >= MAX_EMBERS:
					break
				var t: float = fposmod(_time / EMBER_SECONDS + ember[2], 1.0)
				var offset: Vector3 = ember[0]
				var sway := Vector3(sin(_time * 2.1 + ember[3]), 0, cos(_time * 1.7 + ember[3])) * s * 0.06 * t
				var size: float = s * ember[1] * heat_now * (1.0 - t) * (1.0 - t)
				var place := at + offset * (1.0 - 0.4 * t) + sway + Vector3(0, lift + t * EMBER_RISE * s, 0)
				multimesh.set_instance_transform(count, Transform3D(Basis.from_scale(Vector3.ONE * size), place))
				count += 1
	multimesh.visible_instance_count = count
	_embers.visible = count > 0


func _make_square(key: int, at: Vector3) -> Dictionary:
	var plate_material := _effect_material(_plate_texture)
	plate_material.render_priority = -1
	var wash_material := _effect_material(_wash_texture)
	wash_material.render_priority = -2
	var plate := _plane(_plate_mesh, plate_material, at + Vector3(0, lift, 0))
	plate.name = "RedHot_%d" % key
	var wash := _plane(_wash_mesh, wash_material, at + Vector3(0, lift * 0.6, 0))
	wash.name = "HeatWash_%d" % key
	var embers: Array = []
	for i in EMBERS_PER_SQUARE:
		var angle := TAU * i / EMBERS_PER_SQUARE + randf_range(-0.3, 0.3)
		var radius := square_size * randf_range(0.05, 0.38)
		embers.append([Vector3(cos(angle) * radius, 0, sin(angle) * radius), randf_range(0.04, 0.07),
			randf(), randf() * TAU])
	var square := {"at": at, "plate": plate, "wash": wash, "plate_material": plate_material,
		"wash_material": wash_material, "heat": 0.0, "flare": 0.0, "tween": null,
		"phase": randf() * TAU, "cooling": false, "embers": embers}
	_squares[key] = square
	_paint(square)
	return square


func _plane(mesh: PlaneMesh, material: Material, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	add_child(node)
	return node


func _stop(square: Dictionary) -> void:
	var tween: Tween = square["tween"]
	if tween and tween.is_valid():
		tween.kill()
	square["tween"] = null


func _remove(key: int) -> void:
	var square: Dictionary = _squares.get(key, {})
	_squares.erase(key)
	if square.is_empty():
		return
	_stop(square)
	(square["plate"] as Node).queue_free()
	(square["wash"] as Node).queue_free()


static func _effect_material(texture: Texture2D) -> StandardMaterial3D:
	# The same features as the fires' (common/forge_sparks.gd) and a prop's contact shadow, so the
	# same generated shader: unshaded, see-through, one texture, no fog.
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = texture
	material.disable_fog = true
	return material


func _make_shared() -> void:
	if _embers:
		return
	if _plate_texture == null:
		_plate_texture = _make_plate()
		_wash_texture = _make_wash()
		var hot := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		hot.fill(Color(1.0, 0.62, 0.2))
		_ember_material = _effect_material(ImageTexture.create_from_image(hot))
	_plate_mesh = PlaneMesh.new()
	_plate_mesh.size = Vector2(square_size, square_size) * 0.99
	_wash_mesh = PlaneMesh.new()
	_wash_mesh.size = Vector2(square_size, square_size) * 2.8
	var bead := SphereMesh.new()
	bead.radius = 0.5
	bead.height = 1.0
	bead.radial_segments = 6
	bead.rings = 3
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = bead
	multimesh.instance_count = MAX_EMBERS
	multimesh.visible_instance_count = 0
	_embers = MultiMeshInstance3D.new()
	_embers.name = "Embers"
	_embers.multimesh = multimesh
	_embers.material_override = _ember_material
	_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_embers.visible = false
	# The embers move every frame anywhere over the board: never cull them on a stale box.
	_embers.custom_aabb = AABB(Vector3(-4, -1, -4) * square_size * 8.0, Vector3(8, 4, 8) * square_size * 8.0)
	add_child(_embers)


## A square of steel at forging heat, 128 px, glowing edge to edge: a radial gradient from
## white-yellow welding heat in the middle, through yellow and orange, to red and deep cherry red at
## the edges and darkest in the corners. Faintly mottled with scale so it reads as metal, and opaque
## right out to a thin soft border, so the whole square glows, not a ring round it.
static func _make_plate() -> ImageTexture:
	var size := 128
	var mottle := FastNoiseLite.new()
	mottle.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mottle.frequency = 0.07
	mottle.seed = 23
	var scale_noise := FastNoiseLite.new()
	scale_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	scale_noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	scale_noise.frequency = 0.05
	scale_noise.seed = 5
	# The heat ramp, from the edge (0) to the core (1).
	var stops: Array[float] = [0.0, 0.2, 0.42, 0.62, 0.8, 1.0]
	var ramp: Array[Color] = [Color(0.32, 0.02, 0.02), Color(0.6, 0.04, 0.02), Color(0.92, 0.2, 0.04),
		Color(1.0, 0.52, 0.1), Color(1.0, 0.82, 0.32), Color(1.0, 0.98, 0.82)]
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE
			# Half square, half round: 1 at the middle of each edge, past 1 into the corners.
			var square_r := maxf(absf(p.x), absf(p.y))
			var r := 0.5 * square_r + 0.5 * p.length()
			var n := mottle.get_noise_2d(x, y)
			# Hot out to where a piece's foot ends (about 0.6), then down quickly to the edge.
			var heat := clampf(1.0 - pow(minf(r, 1.0), 2.3) + n * 0.06, 0.0, 1.0)
			var color := ramp[0]
			for i in range(1, stops.size()):
				if heat <= stops[i]:
					color = ramp[i - 1].lerp(ramp[i], (heat - stops[i - 1]) / (stops[i] - stops[i - 1]))
					break
				color = ramp[i]
			# A little darker scale where the cells meet, fading out towards the white core.
			var seam := clampf(scale_noise.get_noise_2d(x, y) * 2.0 + 0.6, 0.0, 1.0)
			color = color.darkened((1.0 - seam) * 0.22 * (1.0 - heat))
			# Opaque right out to the square's edge, softened over the last pixel or two.
			var edge := clampf((1.0 - square_r) / 0.025, 0.0, 1.0)
			image.set_pixel(x, y, Color(color, edge))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## The warm light the hot square throws round it: a soft round wash.
static func _make_wash() -> ImageTexture:
	var size := 64
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE
			var falloff := clampf(1.0 - p.length(), 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 0.5, 0.22, pow(falloff, 1.6) * 0.95))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

extends Node3D
## Sparks off a smith's hammer, and the fires they light on board squares: a fire is how a Fire
## square is shown (the forge's sparks, or any other fire). Like common/beer_spill.gd, it works at
## any board scale (`square_size`), squares are identified by a key (the game's square index) and
## placed at a point in this node's parent space: the centre of the square on the playing surface.
##
## - `ignite(key, at)` lights a square: a shower of sparks lands on it (or, with `source`, arcs
##   onto it out of that point, e.g. where a hammer struck), and where it lands a bed of embers
##   flares up with small flames licking round its edge. It burns until `douse(key)`.
## - `douse(key)` lets a fire die: the flames sink, the embers cool to a black scorch, and the
##   scorch fades off the board.
## - `sync(points)` shows exactly the fires in `points` ({key: centre}), lighting new ones and
##   dousing the ones that went. It only ever douses fires it lit itself.
## - `burst(source)` throws a spray of sparks out of a point, landing nowhere in particular (the
##   strike itself).
##
## Cost (docs/PERFORMANCE.md): no new shader. The embers, glow and flames are unshaded
## see-through textured StandardMaterial3Ds, the same generated shader as a prop's soft contact
## shadow, and so are the sparks. Every flame is one instance of a
## MultiMesh and so is every spark; each fire adds two planes (its embers and its glow). The node
## only processes while something burns or flies. The look is randomized for show only: nothing
## here touches the game.

## A fire has flared up (its sparks have landed).
signal lit(key: int)
## A fire has died down and its scorch has faded away.
signal out(key: int)

const IGNITE_SECONDS := 0.5
const DIE_SECONDS := 0.8
## How long the scorch stays before it fades, and the fade.
const SCORCH_HOLD := 0.9
const SCORCH_FADE := 1.3
## Seconds between squares when several are lit at once.
const STAGGER := 0.08
const FLAMES_PER_FIRE := 7
const MAX_FLAMES := 112
const MAX_SPARKS := 320
## The embers' tint when burning, and once cold.
const HOT := Color(1, 1, 1, 1)
const SCORCH := Color(0.2, 0.17, 0.15, 0.8)
## The glow's tint over the squares round a fire.
const GLOW := Color(1.0, 0.55, 0.22, 1.0)

## The width of one board square.
var square_size := 1.0
## How far above the surface the embers lie (under the pieces' contact shadows).
var lift := 0.0
## Visual layers for everything drawn.
var layers := 1:
	set = set_layers
## No flying sparks and no flicker: fires just appear and go.
var reduced_motion := false

## key -> {at, bed, halo, bed_material, halo_material, heat, glow, flames, dying, tween}.
var _fires := {}
## Keys of the fires `sync` lit (and so may douse).
var _synced := {}
## Sparks in flight: {from, to, height, start, seconds, size, hop, ember}.
var _sparks: Array = []
var _time := 0.0
var _flames: MultiMeshInstance3D
var _spark_mesh: MultiMeshInstance3D
var _bed_plane: PlaneMesh
var _halo_plane: PlaneMesh

static var _ember_texture: ImageTexture
static var _halo_texture: ImageTexture
static var _flame_texture: ImageTexture
static var _flame_material: StandardMaterial3D
static var _spark_material: StandardMaterial3D


func _ready() -> void:
	set_process(false)


## Lights square `key`, centred at `at`, after `delay` seconds. With `animate` false the fire is
## simply there. With `source` (a point in this node's space) its sparks arc out of it; otherwise
## they shower down onto the square. Lighting a burning square sends more sparks into it.
func ignite(key: int, at: Vector3, delay := 0.0, animate := true, source: Variant = null) -> void:
	_make_shared()
	var fire: Dictionary = _fires.get(key, {})
	if not fire.is_empty() and fire["dying"]:
		_remove(key)
		fire = {}
	var fresh := fire.is_empty()
	if fresh:
		fire = _make_fire(key, at)
	if not animate or reduced_motion:
		_stop(fire)
		fire["heat"] = 1.0
		fire["glow"] = 1.0
		(fire["bed_material"] as StandardMaterial3D).albedo_color = HOT
		(fire["bed"] as Node3D).scale = Vector3.ONE
		_wake()
		lit.emit(key)
		return
	var land := _arc_from(source, at, delay) if source is Vector3 else _shower(at, delay)
	if not fresh:
		return
	var tween := create_tween()
	fire["tween"] = tween
	tween.tween_interval(delay + land)
	tween.tween_callback(_land_burst.bind(at))
	tween.set_parallel()
	# The embers catch: the bed spreads out from where the sparks hit, the flames leap up past
	# their height and settle, the glow flares.
	tween.tween_method(func(v: float) -> void:
		(fire["bed"] as Node3D).scale = Vector3.ONE * lerpf(0.35, 1.0, v)
		(fire["bed_material"] as StandardMaterial3D).albedo_color = Color(HOT, v),
		0.0, 1.0, IGNITE_SECONDS * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(v: float) -> void: fire["heat"] = v, 0.0, 1.0, IGNITE_SECONDS) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(v: float) -> void: fire["glow"] = v, 0.0, 1.0, IGNITE_SECONDS * 0.5)
	tween.chain().tween_callback(func() -> void: lit.emit(key))
	_wake()


## Lights several squares at once, a beat apart: `points` is {key: centre}. With `source` (a point
## in this node's space) every spark arcs out of it, and a spray bursts from it too.
func ignite_all(points: Dictionary, animate := true, source: Variant = null) -> void:
	if points.is_empty():
		return
	if animate and source is Vector3 and not reduced_motion:
		burst(source)
	var i := 0
	for key: int in points:
		ignite(key, points[key], i * STAGGER, animate, source)
		i += 1


## Lets the fire on `key` die down to a scorch that fades (or go at once with `animate` false).
func douse(key: int, animate := true) -> void:
	_synced.erase(key)
	var fire: Dictionary = _fires.get(key, {})
	if fire.is_empty() or fire["dying"]:
		return
	if not animate or reduced_motion:
		_remove(key)
		out.emit(key)
		return
	fire["dying"] = true
	_stop(fire)
	var bed := fire["bed_material"] as StandardMaterial3D
	var start := bed.albedo_color
	var heat: float = fire["heat"]
	var glow: float = fire["glow"]
	var tween := create_tween().set_parallel()
	fire["tween"] = tween
	tween.tween_method(func(v: float) -> void: fire["heat"] = v, heat, 0.0, DIE_SECONDS) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_method(func(v: float) -> void: fire["glow"] = v, glow, 0.0, DIE_SECONDS)
	tween.tween_method(func(v: float) -> void: bed.albedo_color = start.lerp(SCORCH, v),
		0.0, 1.0, DIE_SECONDS * 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.chain().tween_interval(SCORCH_HOLD)
	tween.chain().tween_method(func(v: float) -> void: bed.albedo_color = Color(SCORCH, SCORCH.a * (1.0 - v)),
		0.0, 1.0, SCORCH_FADE).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void:
		if _fires.get(key) == fire:
			_remove(key)
		out.emit(key))


## Douses every fire.
func douse_all(animate := true) -> void:
	for key: int in _fires.keys():
		douse(key, animate)


func has_fire(key: int) -> bool:
	return _fires.has(key) and not _fires[key]["dying"]


func fire_keys() -> Array:
	return _fires.keys().filter(has_fire)


## Shows a fire on exactly the squares in `points` ({key: centre}): new ones are lit (sparks
## shower in, a beat apart), ones no longer listed die down. Fires lit by hand are kept.
func sync(points: Dictionary, animate := true) -> void:
	for key: int in _synced.keys():
		if not points.has(key):
			douse(key, animate)
	var fresh := {}
	for key: int in points:
		if not has_fire(key):
			fresh[key] = points[key]
		_synced[key] = true
	ignite_all(fresh, animate)


## A spray of sparks out of `source` (this node's space): the flash of a hammer blow.
func burst(source: Vector3) -> void:
	if reduced_motion:
		return
	_make_shared()
	var s := square_size
	for i in 34:
		var angle := randf() * TAU
		var out_dir := Vector3(cos(angle), 0, sin(angle))
		var reach := s * randf_range(0.6, 2.2)
		var to := source + out_dir * reach + Vector3(0, randf_range(-0.6, 0.4) * s, 0)
		_spark(source, to, s * randf_range(0.3, 1.2), randf_range(0.18, 0.42), randf() * 0.05,
			s * randf_range(0.022, 0.04), false, true)
	_wake()


## Takes away every spark still in the air (after a burst made only to compile its shaders).
func stop_sparks() -> void:
	_sparks.clear()


func set_layers(value: int) -> void:
	layers = value
	for child in get_children():
		if child is VisualInstance3D:
			(child as VisualInstance3D).layers = value


func _process(delta: float) -> void:
	_time += delta
	var camera := get_viewport().get_camera_3d()
	var facing := Basis.IDENTITY
	if camera:
		# Flames are cards turned to the eye, standing on the board.
		facing = global_basis.inverse() * camera.global_basis
		facing = facing.orthonormalized()
	_draw_flames(facing)
	_draw_sparks()
	if _fires.is_empty() and _sparks.is_empty():
		set_process(false)


func _draw_flames(facing: Basis) -> void:
	var multimesh := _flames.multimesh
	var count := 0
	var s := square_size
	for fire: Dictionary in _fires.values():
		var heat: float = fire["heat"]
		var glow: float = fire["glow"]
		var flicker := 0.9 + 0.1 * sin(_time * 13.0 + fire["phase"]) * sin(_time * 7.3 + fire["phase"] * 2.0)
		(fire["halo_material"] as StandardMaterial3D).albedo_color = Color(GLOW, GLOW.a * glow * flicker)
		(fire["halo"] as Node3D).visible = glow > 0.001
		if heat <= 0.001:
			continue
		var at: Vector3 = fire["at"]
		for flame: Array in fire["flames"]:
			if count >= MAX_FLAMES:
				break
			var phase: float = flame[2]
			var lick := 0.75 + 0.25 * sin(_time * flame[3] + phase) + 0.12 * sin(_time * 23.0 + phase * 3.0)
			var height: float = flame[1] * s * heat * lick
			var width: float = flame[1] * s * 0.55 * lerpf(0.6, 1.0, heat) * (1.15 - 0.15 * lick)
			var sway := Basis(Vector3.BACK, 0.18 * sin(_time * 4.1 + phase * 1.7))
			var basis := facing * sway * Basis.from_scale(Vector3(width, height, 1.0))
			multimesh.set_instance_transform(count, Transform3D(basis, at + flame[0] + Vector3(0, lift, 0)))
			count += 1
		# The embers breathe with the flames.
		if not fire["dying"] and fire["heat"] >= 0.999:
			var bed := fire["bed_material"] as StandardMaterial3D
			bed.albedo_color = Color(flicker * 1.05, flicker, flicker, 1.0)
	multimesh.visible_instance_count = count
	_flames.visible = count > 0


func _draw_sparks() -> void:
	var multimesh := _spark_mesh.multimesh
	var count := 0
	var landed: Array = []
	var i := 0
	while i < _sparks.size():
		var spark: Dictionary = _sparks[i]
		var t: float = (_time - spark["start"]) / spark["seconds"]
		if t >= 1.0:
			landed.append(spark)
			_sparks.remove_at(i)
			continue
		i += 1
		if t < 0.0 or count >= MAX_SPARKS:
			continue
		var from: Vector3 = spark["from"]
		var to: Vector3 = spark["to"]
		var height: float = spark["height"]
		var at := from.lerp(to, t) + Vector3(0, height * 4.0 * t * (1.0 - t), 0)
		var velocity := (to - from) + Vector3(0, height * 4.0 * (1.0 - 2.0 * t), 0)
		var size: float = spark["size"]
		if spark["fade"]:
			size *= 1.0 - t * t
		var basis := Basis.from_scale(Vector3.ONE * size)
		if velocity.length() > 0.0001:
			var along := velocity.normalized()
			# Streaked along its flight, longer the faster it goes.
			var stretch := clampf(velocity.length() / (square_size * 3.0), 1.0, 5.0)
			basis = Basis.looking_at(along, Vector3.UP if absf(along.y) < 0.99 else Vector3.RIGHT) \
				* Basis.from_scale(Vector3(size, size, size * stretch))
		multimesh.set_instance_transform(count, Transform3D(basis, at + Vector3(0, lift, 0)))
		count += 1
	multimesh.visible_instance_count = count
	_spark_mesh.visible = count > 0
	# A spark that lands on the board may skip once across it before it dies.
	for spark: Dictionary in landed:
		if spark["hop"]:
			var to: Vector3 = spark["to"]
			var angle := randf() * TAU
			_spark(to, to + Vector3(cos(angle), 0, sin(angle)) * square_size * randf_range(0.1, 0.35),
				square_size * randf_range(0.05, 0.18), randf_range(0.1, 0.2), 0.0, spark["size"] * 0.8, false, true)


func _make_fire(key: int, at: Vector3) -> Dictionary:
	var s := square_size
	var bed_material := _effect_material(_ember_texture)
	bed_material.render_priority = -1
	bed_material.albedo_color = Color(HOT, 0.0)
	var halo_material := _effect_material(_halo_texture)
	halo_material.render_priority = -2
	halo_material.albedo_color = Color(GLOW, 0.0)
	var bed := _plane(_bed_plane, bed_material, at + Vector3(0, lift, 0))
	bed.name = "Embers_%d" % key
	bed.rotation.y = randi_range(0, 3) * PI * 0.5 + randf_range(-0.12, 0.12)
	var halo := _plane(_halo_plane, halo_material, at + Vector3(0, lift * 0.6, 0))
	halo.name = "Glow_%d" % key
	halo.visible = false
	var flames: Array = []
	# Flames round the square's edge, clear of the middle where a piece stands; one or two small
	# ones in among them.
	for i in FLAMES_PER_FIRE:
		var angle := TAU * i / FLAMES_PER_FIRE + randf_range(-0.3, 0.3)
		var radius := s * (randf_range(0.28, 0.38) if i < FLAMES_PER_FIRE - 1 else randf_range(0.0, 0.12))
		var offset := Vector3(cos(angle) * radius, 0, sin(angle) * radius)
		var height := randf_range(0.36, 0.56) if i < FLAMES_PER_FIRE - 1 else randf_range(0.25, 0.34)
		flames.append([offset, height, randf() * TAU, randf_range(9.0, 15.0)])
	var fire := {"at": at, "bed": bed, "halo": halo, "bed_material": bed_material,
		"halo_material": halo_material, "heat": 0.0, "glow": 0.0, "flames": flames,
		"dying": false, "tween": null, "phase": randf() * TAU}
	_fires[key] = fire
	return fire


func _plane(mesh: PlaneMesh, material: Material, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = layers
	node.position = at
	add_child(node)
	return node


func _stop(fire: Dictionary) -> void:
	var tween: Tween = fire["tween"]
	if tween and tween.is_valid():
		tween.kill()
	fire["tween"] = null


func _remove(key: int) -> void:
	var fire: Dictionary = _fires.get(key, {})
	_fires.erase(key)
	if fire.is_empty():
		return
	_stop(fire)
	(fire["bed"] as Node).queue_free()
	(fire["halo"] as Node).queue_free()


func _wake() -> void:
	set_process(true)


## Sparks out of `source` arcing onto the square at `at`. Returns when (after `delay`) the first
## lands.
func _arc_from(source: Vector3, at: Vector3, delay: float) -> float:
	var s := square_size
	var distance := source.distance_to(at)
	var flight := clampf(0.22 + distance / (s * 16.0), 0.3, 0.6)
	var height := maxf(distance * 0.3, s * 0.8)
	for i in 22:
		var land := at + Vector3(randf_range(-0.32, 0.32), 0, randf_range(-0.32, 0.32)) * s
		_spark(source, land, height * randf_range(0.85, 1.15), flight * randf_range(0.9, 1.15),
			delay + randf() * 0.06, s * randf_range(0.022, 0.038), randf() < 0.45, false)
	return flight


## A shower of sparks falling onto `at` from above (no hammer to come from). Returns when
## (after `delay`) the first lands.
func _shower(at: Vector3, delay: float) -> float:
	var s := square_size
	var flight := 0.3
	for i in 16:
		var from := at + Vector3(randf_range(-0.8, 0.8), randf_range(1.6, 2.2), randf_range(-0.8, 0.8)) * s
		var land := at + Vector3(randf_range(-0.32, 0.32), 0, randf_range(-0.32, 0.32)) * s
		_spark(from, land, s * 0.1, flight * randf_range(0.9, 1.2), delay + randf() * 0.08,
			s * randf_range(0.02, 0.034), randf() < 0.4, false)
	return flight


## Where the sparks hit the square: a little crown of them kicked up as it catches.
func _land_burst(at: Vector3) -> void:
	if reduced_motion:
		return
	var s := square_size
	for i in 10:
		var angle := randf() * TAU
		var from := at + Vector3(randf_range(-0.2, 0.2), 0, randf_range(-0.2, 0.2)) * s
		_spark(from, from + Vector3(cos(angle), 0, sin(angle)) * s * randf_range(0.1, 0.45) + Vector3(0, s * 0.4, 0),
			s * randf_range(0.2, 0.5), randf_range(0.3, 0.55), randf() * 0.1, s * randf_range(0.016, 0.028), false, true)
	_wake()


func _spark(from: Vector3, to: Vector3, height: float, seconds: float, delay: float, size: float,
		hop: bool, fade: bool) -> void:
	if _sparks.size() >= MAX_SPARKS:
		return
	_sparks.append({"from": from, "to": to, "height": height, "start": _time + delay,
		"seconds": seconds, "size": size, "hop": hop, "fade": fade})


func _effect_material(texture: Texture2D) -> StandardMaterial3D:
	# The same features as a prop's contact shadow (experiments/forge/forge.gd), so the same
	# generated shader: unshaded, see-through, one texture, no fog.
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = texture
	material.disable_fog = true
	return material


func _make_shared() -> void:
	if _flames:
		return
	if _ember_texture == null:
		_ember_texture = _make_embers()
		_halo_texture = _make_halo()
		_flame_texture = _make_flame()
		_flame_material = _effect_material(_flame_texture)
		# Sparks are flat orange-hot beads: unshaded, they glow whatever the light.
		var hot := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		hot.fill(Color(1.0, 0.55, 0.12))
		_spark_material = _effect_material(ImageTexture.create_from_image(hot))
	_bed_plane = PlaneMesh.new()
	_bed_plane.size = Vector2(square_size, square_size) * 0.98
	_halo_plane = PlaneMesh.new()
	_halo_plane.size = Vector2(square_size, square_size) * 2.6
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	# Standing on its foot: the card's bottom edge at its origin.
	card.center_offset = Vector3(0, 0.5, 0)
	_flames = _multimesh(card, _flame_material, MAX_FLAMES)
	_flames.name = "Flames"
	var bead := SphereMesh.new()
	bead.radius = 0.5
	bead.height = 1.0
	bead.radial_segments = 6
	bead.rings = 3
	_spark_mesh = _multimesh(bead, _spark_material, MAX_SPARKS)
	_spark_mesh.name = "Sparks"


func _multimesh(mesh: Mesh, material: Material, count: int) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = count
	multimesh.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = layers
	node.visible = false
	# The flames and sparks move every frame anywhere over the board: never cull them on a stale box.
	node.custom_aabb = AABB(Vector3(-4, -1, -4) * square_size * 8.0, Vector3(8, 4, 8) * square_size * 8.0)
	add_child(node)
	return node


## Embers on a square, 96 px: coals cracked with glowing seams over charred wood, brightest in
## the middle, fading off at a ragged edge.
static func _make_embers() -> ImageTexture:
	var size := 96
	var cells := FastNoiseLite.new()
	cells.noise_type = FastNoiseLite.TYPE_CELLULAR
	cells.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	cells.frequency = 0.11
	cells.seed = 7
	var grain := FastNoiseLite.new()
	grain.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	grain.frequency = 0.07
	grain.seed = 11
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var char_color := Color(0.09, 0.035, 0.02)
	var red := Color(0.62, 0.1, 0.02)
	var orange := Color(1.0, 0.46, 0.08)
	var yellow := Color(1.0, 0.86, 0.45)
	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE
			# A rounded square, so the fire fills the square but not to sharp corners.
			var r := pow(pow(absf(p.x), 4.0) + pow(absf(p.y), 4.0), 0.25)
			var n := grain.get_noise_2d(x, y)
			var shape := clampf((1.0 - (r + n * 0.18)) / 0.16, 0.0, 1.0)
			# Seams between the coals: small where cells meet.
			var seam := clampf(1.0 - cells.get_noise_2d(x, y) * 2.2 - 0.25, 0.0, 1.0)
			seam = seam * seam
			var heat := clampf(1.0 - r * 0.9 + n * 0.3, 0.0, 1.0)
			var glow := seam * heat
			var color := char_color.lerp(red, clampf(heat * 0.55 + n * 0.2, 0.0, 1.0))
			color = color.lerp(orange, clampf(glow * 1.6, 0.0, 1.0))
			color = color.lerp(yellow, clampf(glow * 1.8 - 1.1, 0.0, 1.0))
			image.set_pixel(x, y, Color(color, shape * lerpf(0.82, 1.0, glow)))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## The warm light thrown on the squares round a fire: a soft round wash.
static func _make_halo() -> ImageTexture:
	var size := 64
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE
			var falloff := clampf(1.0 - p.length(), 0.0, 1.0)
			image.set_pixel(x, y, Color(1.0, 0.75, 0.45, falloff * falloff * 0.75))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## One tongue of flame, 32 x 64 px, foot at the bottom: a white-gold core in orange, reddening and
## thinning to a point.
static func _make_flame() -> ImageTexture:
	var w := 32
	var h := 64
	var image := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var u := ((x + 0.5) / w) * 2.0 - 1.0
			var v := 1.0 - (y + 0.5) / h
			# Round at the foot, widest low down, drawn out to a tip.
			var width := pow(sin(minf(v / 0.28, 1.0) * PI * 0.5), 0.7) * pow(1.0 - v, 0.85) * 0.95
			var d := absf(u) / maxf(width, 0.001)
			var alpha := clampf((1.0 - d) / 0.45, 0.0, 1.0) * clampf((1.0 - v) / 0.25, 0.0, 1.0)
			var core := clampf((1.0 - d) * (1.0 - v * 0.9) * 1.4 - 0.2, 0.0, 1.0)
			var color := Color(0.85, 0.18, 0.04).lerp(Color(1.0, 0.55, 0.12), clampf(core * 1.6, 0.0, 1.0))
			color = color.lerp(Color(1.0, 0.93, 0.7), clampf(core * 1.8 - 0.9, 0.0, 1.0))
			image.set_pixel(x, y, Color(color, alpha * lerpf(0.75, 1.0, core)))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

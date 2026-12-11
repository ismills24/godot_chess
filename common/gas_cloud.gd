extends Node3D
## An Infected piece's gas: a cloud of green puffs that bursts out of the square where it was
## taken, rolls out over the squares round it, hangs there a moment, then thins away and frees
## itself. Works at any board scale (`square_size`). Points are in this node's parent space (the
## board's): `burst(origin, points)` with `origin` the centre of the taken piece's square and
## `points` the centres of the squares the gas covers (the origin's among them).
##
## All the puffs of one burst are one MultiMesh of camera-facing quads drawn by the pieces'
## contact-shadow shader in its `puff` mode (assets/pieces/wood_hd/contact_shadow.gdshader), so a
## cloud costs one draw and adds no shader; its material is made once and shared. Nothing
## processes: one tween drives the cloud, and the node goes when it's done.

const SHADER := preload("res://assets/pieces/wood_hd/contact_shadow.gdshader")
## How long a cloud lasts, from the first puff to the last fading out.
const SECONDS := 2.4
## Puffs per covered square, and round the origin.
const PER_SQUARE := 4
const AT_ORIGIN := 5
## Sickly greens, from yellowish to deep, mixed per puff.
const LIGHT := Color(0.66, 0.84, 0.28)
const DEEP := Color(0.32, 0.55, 0.16)

static var _material: ShaderMaterial
static var _quad: QuadMesh

## The width of one board square.
var square_size := 1.0
## Visual layers for the cloud.
var layers := 1

## Per puff: [start, end (where it settles), size, delay, rise, colour, seed].
var _puffs: Array = []
var _multimesh: MultiMesh


## Lets the gas out at `origin` over `points` (see the class notes); with `reduced_motion` the
## cloud just fades in and out where it settles, without rolling out.
func burst(origin: Vector3, points: Array, reduced_motion := false) -> void:
	if not _material:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("puff", true)
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_puffs.clear()
	var s := square_size
	for point: Vector3 in points:
		var count := AT_ORIGIN if point.distance_to(origin) < s * 0.1 else PER_SQUARE
		for i in count:
			var angle := TAU * (i + rng.randf() * 0.6) / count
			var reach := s * rng.randf_range(0.1, 0.32)
			var end := point + Vector3(cos(angle) * reach, s * rng.randf_range(0.12, 0.4), sin(angle) * reach)
			var start := origin + Vector3(0, s * 0.25, 0) if not reduced_motion else end
			var away := origin.distance_to(point) / s
			_puffs.append([start, end, s * rng.randf_range(0.95, 1.35), away * 0.09 + rng.randf() * 0.08,
				s * rng.randf_range(0.08, 0.22), DEEP.lerp(LIGHT, rng.randf()), rng.randf()])
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.use_custom_data = true
	_multimesh.mesh = _quad
	_multimesh.instance_count = _puffs.size()
	var cloud := MultiMeshInstance3D.new()
	cloud.name = "Puffs"
	cloud.multimesh = _multimesh
	cloud.material_override = _material
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud.layers = layers
	# The cloud's bounds: the quads face the camera in the shader, so give it room.
	cloud.custom_aabb = AABB(origin - Vector3(s, 0, s) * 2.5, Vector3(s * 5, s * 2, s * 5))
	add_child(cloud)
	for i in _puffs.size():
		_multimesh.set_instance_custom_data(i, Color(_puffs[i][6], 0, 0, 0))
	_draw(0.0)
	var tween := create_tween()
	tween.tween_method(_draw, 0.0, SECONDS, SECONDS)
	tween.tween_callback(queue_free)


## The cloud `t` seconds in: each puff shoots out from the origin (easing out), swells and
## drifts up as it hangs, then thins and spreads as it fades.
func _draw(t: float) -> void:
	for i in _puffs.size():
		var puff: Array = _puffs[i]
		var local := clampf((t - float(puff[3])) / (SECONDS - float(puff[3])), 0.0, 1.0)
		var out := 1.0 - pow(1.0 - clampf(local / 0.22, 0.0, 1.0), 3.0)
		var at: Vector3 = (puff[0] as Vector3).lerp(puff[1], out) + Vector3(0, float(puff[4]) * local, 0)
		var size: float = float(puff[2]) * (0.25 + 0.75 * out + 0.35 * local)
		var alpha := smoothstep(0.0, 0.08, local) * (1.0 - smoothstep(0.55, 1.0, local)) * 0.88
		_multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * maxf(size, 0.0001)), at))
		var color: Color = puff[5]
		_multimesh.set_instance_color(i, Color(color, alpha))

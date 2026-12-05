extends Node3D
## The shilling a passerby flips onto the urchins' board (the game's "coin" tile). It flies in
## end over end, bounces twice, spins down flat on its square with a rattle, and lies there
## gleaming until a king reaches it; then it's snatched up.
## Local space: the origin is where it lies, on the board's surface; it lies flat in XZ.
## Animated with tweens only, so it costs nothing per frame while it rests.

const Palette := preload("res://gutter/palette.gd")

## Emitted as each tween-driven sequence finishes.
signal settled
signal taken

## Thickness, as a share of the radius (a real shilling's is about 0.12).
const THICKNESS := 0.12
const FLIGHT_SECONDS := 0.75
const BOUNCES := [[0.045, 0.22], [0.016, 0.13]]
const SPIN_SECONDS := 1.1

static var _material: StandardMaterial3D
static var _clink: AudioStreamWAV

var radius := 0.025
## The disc, held at its centre so it can tip and spin about it.
var _disc: Node3D
var _sound: AudioStreamPlayer
var _tween: Tween


func build(coin_radius: float) -> void:
	radius = coin_radius
	if _material == null:
		# Silver, a little warm from the gaslight, with a faint glow so it reads on a dark square.
		_material = StandardMaterial3D.new()
		_material.albedo_color = Color("dcd8cc")
		_material.metallic = 1.0
		_material.roughness = 0.28
		_material.emission_enabled = true
		_material.emission = Color("ffe6bc")
		_material.emission_energy_multiplier = 0.16
	_disc = Node3D.new()
	add_child(_disc)
	var face := Palette.put(_disc, Palette.cylinder(radius, radius, radius * THICKNESS, 28), _material, Vector3.ZERO)
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The stamped face, a shade darker and standing proud of the rim, so it reads as a coin.
	var rim := Palette.put(_disc, Palette.cylinder(radius * 0.8, radius * 0.8, radius * THICKNESS * 1.25, 28),
		Palette.paint(Color("8d8a82"), 0.4, 1.0), Vector3.ZERO)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rest()
	if _clink == null:
		_clink = _make_clink()
	_sound = AudioStreamPlayer.new()
	_sound.stream = _clink
	_sound.max_polyphony = 3
	add_child(_sound)


## Lying flat where it is.
func _rest() -> void:
	_disc.position = Vector3(0, radius * THICKNESS * 0.5, 0)
	_disc.basis = Basis.IDENTITY


## Just there, flat (a restored game, or reduced motion).
func place() -> void:
	_stop()
	visible = true
	scale = Vector3.ONE
	_rest()


## Flies from `from` (in the parent's space: the passerby's hand) to where this node stands,
## end over end; bounces, spins down and settles. Emits `clinked` at each touch, then `settled`.
func toss(from: Vector3) -> void:
	_stop()
	visible = true
	scale = Vector3.ONE
	var to := position
	var rise := maxf(from.y - to.y, 0.0) * 0.35 + 0.18
	var drift := Vector3(radius * 0.9, 0, -radius * 0.6)
	_tween = create_tween()
	# The flight: a lob, flipping end over end, landing a little short of its square.
	_tween.tween_method(func(t: float) -> void:
		position = from.lerp(to - drift, t) + Vector3(0, rise * 4.0 * t * (1.0 - t), 0)
		_disc.position = Vector3(0, radius * THICKNESS * 0.5, 0)
		_disc.basis = Basis(Vector3.RIGHT, t * TAU * 3.25) * Basis(Vector3.FORWARD, 0.4 * t),
		0.0, 1.0, FLIGHT_SECONDS).set_trans(Tween.TRANS_LINEAR)
	# Two hops, each smaller, drifting onto the square.
	var start := to - drift
	for i in BOUNCES.size():
		var hop: Array = BOUNCES[i]
		var a := start.lerp(to, float(i) / BOUNCES.size())
		var b := start.lerp(to, float(i + 1) / BOUNCES.size())
		_tween.tween_callback(_clink_at.bind(1.0 - i * 0.35))
		_tween.tween_method(func(t: float) -> void:
			position = a.lerp(b, t) + Vector3(0, float(hop[0]) * 4.0 * t * (1.0 - t), 0)
			_disc.basis = Basis(Vector3.RIGHT, PI * (1.0 - t) * 0.6 * (1.0 - i * 0.5)),
			0.0, 1.0, float(hop[1]))
	_tween.tween_callback(_clink_at.bind(0.45))
	# Spinning down on its rim: the tilt dies away while the wobble speeds up, and it rattles.
	_tween.tween_method(func(t: float) -> void:
		var tilt := 0.55 * pow(1.0 - t, 1.6)
		var turn := TAU * (3.0 * t + 4.0 * t * t)
		_disc.basis = Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, tilt)
		# Rocking on its rim: the centre rises as it tips.
		_disc.position = Vector3(0, radius * THICKNESS * 0.5 + sin(tilt) * radius, 0),
		0.0, 1.0, SPIN_SECONDS).set_trans(Tween.TRANS_LINEAR)
	for at: float in [0.55, 0.78, 0.9, 0.97]:
		_tween.parallel().tween_callback(_clink_at.bind(0.22 * (1.0 - at) + 0.08)).set_delay(at * SPIN_SECONDS)
	_tween.tween_callback(func() -> void:
		_rest()
		settled.emit())


## Snatched up: it hops off the board, then flies to `to` (in the parent's space: a hand, or
## toward your pocket) and is gone. Emits `taken`.
func snatch(to: Vector3, seconds := 0.55) -> void:
	_stop()
	var from := position
	var up := from + Vector3(0, 0.09, 0)
	_clink_at(0.3)
	_tween = create_tween()
	_tween.tween_method(func(t: float) -> void:
		position = from.lerp(up, t)
		_disc.basis = Basis(Vector3.RIGHT, t * PI * 1.5), 0.0, 1.0, 0.16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	_tween.tween_method(func(t: float) -> void:
		position = up.lerp(to, t)
		scale = Vector3.ONE * lerpf(1.0, 0.6, t)
		_disc.basis = Basis(Vector3.RIGHT, PI * 1.5 + t * PI * 2.0), 0.0, 1.0, seconds).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_SINE)
	_tween.tween_callback(func() -> void:
		visible = false
		taken.emit())


func _stop() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null


func _clink_at(strength: float) -> void:
	if _sound:
		_sound.volume_db = linear_to_db(clampf(strength, 0.05, 1.0)) - 6.0
		_sound.pitch_scale = 0.94 + 0.12 * fposmod(Time.get_ticks_msec() * 0.0137, 1.0)
		_sound.play()


## A silver clink, made once: a few inharmonic partials ringing down, as a thin coin does.
static func _make_clink() -> AudioStreamWAV:
	var rate := 22050
	var length := int(rate * 0.4)
	var data := PackedByteArray()
	data.resize(length * 2)
	# Frequency (Hz), level, decay rate (1/s).
	var partials := [[3020.0, 1.0, 9.0], [4790.0, 0.6, 12.0], [6460.0, 0.38, 17.0], [8270.0, 0.22, 24.0], [1270.0, 0.3, 14.0]]
	for i in length:
		var t := float(i) / rate
		var v := 0.0
		for partial: Array in partials:
			v += sin(TAU * float(partial[0]) * t) * float(partial[1]) * exp(-float(partial[2]) * t)
		v *= 0.3 * minf(t * 3000.0, 1.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav

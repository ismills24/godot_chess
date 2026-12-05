extends Node3D
## The passerby: a gentleman in a top hat and a long dark greatcoat, swinging a cane, who comes
## along the pavement, stops behind Sprat to look at the game, and flips a coin onto the board.
## Only seen in the toss shot; hidden the rest of the time.
## Local space: the origin is on the ground between his feet, and he faces +Z. walk() turns him
## to face along his path.
## Built from shared primitives (palette.gd) and moved with tweens: nothing runs per frame.

const Palette := preload("res://gutter/palette.gd")

## Emitted when he has stopped, and when the coin leaves his fingers.
signal arrived
signal flicked

const HIP := 0.92
const STRIDE := 0.62
const PACE := 1.25

var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _forearms: Array[Node3D] = []
var _head: Node3D
var _tween: Tween
var _stride_tween: Tween


func build() -> void:
	var coat := Palette.paint(Color("1d1f24"), 0.85)
	var trousers := Palette.paint(Color("2b2a2c"), 0.9)
	var boots := Palette.paint(Color("0e0c0b"), 0.35)
	var skin := Palette.paint(Color("c79a7e"), 0.7)
	var hat := Palette.paint(Color("111113"), 0.45)
	var band := Palette.paint(Color("3a3230"), 0.6)
	var collar := Palette.paint(Color("d8d2c4"), 0.8)
	var whiskers := Palette.paint(Color("6a5a4c"), 0.95)
	var cane := Palette.paint(Color("2a1a10"), 0.4)
	var brass := Palette.paint(Color("b08a48"), 0.35, 0.9)

	for side: int in [-1, 1]:
		var leg := Palette.pivot(self, Vector3(side * 0.1, HIP, 0))
		Palette.put(leg, Palette.box(Vector3(0.13, 0.86, 0.14)), trousers, Vector3(0, -0.43, 0))
		Palette.put(leg, Palette.box(Vector3(0.11, 0.07, 0.27)), boots, Vector3(0, -0.885, 0.05))
		_legs.append(leg)
	# The greatcoat: shoulders to below the knee, flaring.
	Palette.put(self, Palette.box(Vector3(0.44, 0.66, 0.26)), coat, Vector3(0, 1.24, 0))
	Palette.put(self, Palette.box(Vector3(0.48, 0.5, 0.3)), coat, Vector3(0, 0.68, -0.01))
	for side: int in [-1, 1]:
		Palette.put(self, Palette.box(Vector3(0.12, 0.3, 0.02)), coat, Vector3(side * 0.08, 1.38, 0.14), Vector3(0, 0, side * 0.35))
	Palette.put(self, Palette.box(Vector3(0.11, 0.08, 0.1)), collar, Vector3(0, 1.58, 0.06))
	for i in 2:
		var side := -1 if i == 0 else 1  # i 0: his right arm (-X)
		var arm := Palette.pivot(self, Vector3(side * 0.27, 1.52, 0))
		Palette.put(arm, Palette.box(Vector3(0.11, 0.32, 0.12)), coat, Vector3(0, -0.16, 0))
		var forearm := Palette.pivot(arm, Vector3(0, -0.31, 0))
		Palette.put(forearm, Palette.box(Vector3(0.1, 0.3, 0.11)), coat, Vector3(0, -0.15, 0))
		Palette.put(forearm, Palette.box(Vector3(0.07, 0.09, 0.05)), skin, Vector3(0, -0.34, 0))
		if i == 1:
			# The cane, in the left hand.
			Palette.put(forearm, Palette.cylinder(0.012, 0.012, 0.95, 6), cane, Vector3(0, -0.72, 0.04))
			Palette.put(forearm, Palette.sphere(0.022), brass, Vector3(0, -0.3, 0.04))
		arm.rotation.z = side * 0.06
		forearm.rotation.x = -0.15
		_arms.append(arm)
		_forearms.append(forearm)
	_head = Palette.pivot(self, Vector3(0, 1.62, 0.01))
	Palette.put(_head, Palette.sphere(0.1, 0.24), skin, Vector3(0, 0.11, 0))
	for side: int in [-1, 1]:
		Palette.put(_head, Palette.box(Vector3(0.05, 0.1, 0.06)), whiskers, Vector3(side * 0.085, 0.06, 0.03))
	Palette.put(_head, Palette.box(Vector3(0.025, 0.035, 0.03)), skin, Vector3(0, 0.1, 0.1))
	# A tall silk hat with a band and a curled brim.
	Palette.put(_head, Palette.cylinder(0.17, 0.17, 0.012, 18), hat, Vector3(0, 0.205, 0))
	Palette.put(_head, Palette.cylinder(0.105, 0.098, 0.2, 18), hat, Vector3(0, 0.31, 0))
	Palette.put(_head, Palette.cylinder(0.1, 0.1, 0.035, 18), band, Vector3(0, 0.23, 0))
	# He never stands where his shadow could fall on the board (docs/PERFORMANCE.md, section 3):
	# a caster walking through the gas lamp's light would redraw its shadow map every frame.
	for mesh: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


## Walks along the ground from `from` to `to` (in the parent's space) at a stroll, then emits
## `arrived`.
func walk(from: Vector3, to: Vector3) -> void:
	_stop()
	visible = true
	position = from
	var heading := Vector3(to.x - from.x, 0, to.z - from.z)
	if heading.length() > 0.001:
		basis = Basis.looking_at(heading.normalized(), Vector3.UP, true)
	var seconds := from.distance_to(to) / PACE
	_stride(seconds)
	_tween = create_tween()
	_tween.tween_property(self, "position", to, seconds)
	_tween.tween_callback(func() -> void:
		_still()
		arrived.emit())


## Stopped: turns to the board at `toward` (in the parent's space), looks down at the game and
## flicks a coin to it with his right hand. Emits `flicked` as it leaves his fingers.
func flick(toward: Vector3) -> void:
	_stop()
	var face := position.direction_to(Vector3(toward.x, position.y, toward.z))
	var from_basis := basis.get_rotation_quaternion()
	var to_basis := Basis.looking_at(face, Vector3.UP, true).get_rotation_quaternion()
	var arm := _arms[0]
	var forearm := _forearms[0]
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_method(func(t: float) -> void:
		basis = Basis(from_basis.slerp(to_basis, t * 0.55))
		_head.rotation = Vector3(0.45 * t, 0, 0), 0.0, 1.0, 0.45)
	# Draws the hand up and back by his shoulder, then flicks it forward and down.
	_tween.tween_property(arm, "rotation", Vector3(-1.3, 0, -0.2), 0.3)
	_tween.parallel().tween_property(forearm, "rotation", Vector3(-1.4, 0, 0), 0.3)
	_tween.tween_property(arm, "rotation", Vector3(-0.85, 0, -0.1), 0.12).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(forearm, "rotation", Vector3(-0.2, 0, 0), 0.12)
	_tween.tween_callback(func() -> void: flicked.emit())
	_tween.tween_property(arm, "rotation", Vector3(0, 0, -0.06), 0.4).set_delay(0.25)
	_tween.parallel().tween_property(forearm, "rotation", Vector3(-0.15, 0, 0), 0.4).set_delay(0.25)


## Where his right hand is (world space).
func hand_position() -> Vector3:
	return _forearms[0].global_transform * Vector3(0, -0.36, 0.03)


## Where his head is (world space).
func head_position() -> Vector3:
	return _head.global_transform * Vector3(0, 0.15, 0)


## Walks on and out of sight, then hides.
func walk_off(to: Vector3) -> void:
	walk(position, to)
	await arrived
	_stop()
	visible = false


func _stop() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	if _stride_tween and _stride_tween.is_valid():
		_stride_tween.kill()


## Legs and the cane arm swinging for `seconds` of walking.
func _stride(seconds: float) -> void:
	var steps := maxf(1.0, round(seconds * PACE / STRIDE))
	_stride_tween = create_tween()
	_stride_tween.tween_method(func(t: float) -> void:
		var swing := sin(t * PI * steps) * 0.42 * minf(1.0, minf(t, 1.0 - t) * 8.0)
		_legs[0].rotation.x = swing
		_legs[1].rotation.x = -swing
		_arms[0].rotation.x = -swing * 0.5
		_arms[1].rotation.x = swing * 0.35, 0.0, 1.0, seconds)


func _still() -> void:
	for leg in _legs:
		leg.rotation.x = 0.0

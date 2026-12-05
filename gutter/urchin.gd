extends Node3D
## Sprat, the street urchin across the board: a skinny lad of ten or so in a man's cut-down
## jacket, a flat cap and a red rag of a scarf, sitting on the kerb with his boots in the gutter
## and his elbows on his knees, hunched over the game.
## Local space: the origin is on the kerb top under where he sits, and he faces +Z (the board).
## Built from shared primitives (palette.gd) and posed with tweens: nothing runs per frame.
## He keeps still between moves except for a fidget now and then: anything that moves inside
## the gas lamp's reach redraws its shadow, so a figure that breathed all the time would cost a
## shadow pass every frame.

const Palette := preload("res://gutter/palette.gd")

## His hand gets to the piece this long after reach() starts.
const REACH_SECONDS := 0.3
## Resting posture: hunched forward over the board.
const HUNCH := 0.38

var _hips: Node3D
var _torso: Node3D
var _chest: Node3D
var _head: Node3D
## [right, left] arm pivots; their resting local rotations.
var _shoulders: Array[Node3D] = []
var _elbows: Array[Node3D] = []
var _rest_shoulders: Array[Basis] = []
var _rest_elbows: Array[Vector3] = []
var _rest_head: Basis
var _pose_tween: Tween
var _head_tween: Tween
var _fidget: Tween
var _reduced_motion := false


func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	if _fidget:
		_fidget.kill()
		_fidget = null
	if not enabled and _chest:
		_fidgets()


func build() -> void:
	var skin := Palette.paint(Color("b48a6c"), 0.75)
	var grime := Palette.paint(Color("7d5f4b"), 0.85)
	var jacket := Palette.paint(Color("3b3129"), 0.95)
	var patch := Palette.paint(Color("5a4a34"), 0.95)
	var shirt := Palette.paint(Color("8a8070"), 0.95)
	var trousers := Palette.paint(Color("2d2c2e"), 0.95)
	var scarf := Palette.paint(Color("8c2a1e"), 0.95)
	var cap := Palette.paint(Color("2a2725"), 0.9)
	var boots := Palette.paint(Color("1b1512"), 0.65)
	var hair := Palette.paint(Color("4a2e1a"), 0.95)
	var dark := Palette.paint(Color("120c0a"), 0.5)

	# Seated on the kerb: thighs up to the knees (the kerb is low), shins down into the gutter.
	_hips = Palette.pivot(self, Vector3(0, 0.06, 0))
	for side: int in [-1, 1]:
		var x := side * 0.075
		var knee := Vector3(x + side * 0.02, 0.21, 0.2)
		var ankle := Vector3(x + side * 0.035, -0.11, 0.22)
		Palette.limb(_hips, Vector3(x, 0, 0), knee, Vector2(0.1, 0.1), trousers)
		Palette.limb(_hips, knee, ankle, Vector2(0.085, 0.085), trousers)
		# Too-big boots, one sole flapping.
		Palette.put(_hips, Palette.box(Vector3(0.1, 0.075, 0.19)), boots, ankle + Vector3(0, -0.07, 0.04))
		if side == 1:
			Palette.put(_hips, Palette.box(Vector3(0.09, 0.012, 0.07)), boots, ankle + Vector3(0, -0.11, 0.14), Vector3(0.35, 0, 0))
	# A patch on the left knee.
	Palette.put(_hips, Palette.box(Vector3(0.07, 0.012, 0.07)), patch, Vector3(-0.098, 0.255, 0.195), Vector3(-0.6, 0, 0))

	_torso = Palette.pivot(_hips, Vector3.ZERO)
	_torso.rotation.x = HUNCH
	_chest = Palette.pivot(_torso, Vector3.ZERO)
	Palette.put(_chest, Palette.box(Vector3(0.22, 0.34, 0.14)), shirt, Vector3(0, 0.18, 0))
	# The jacket, a man's, cut down and still too big: hangs open over the shirt, sleeves long.
	for side: int in [-1, 1]:
		Palette.put(_chest, Palette.box(Vector3(0.12, 0.36, 0.165)), jacket, Vector3(side * 0.07, 0.17, -0.005))
	Palette.put(_chest, Palette.box(Vector3(0.26, 0.36, 0.05)), jacket, Vector3(0, 0.17, -0.07))
	Palette.put(_chest, Palette.box(Vector3(0.06, 0.07, 0.01)), patch, Vector3(-0.09, 0.27, 0.085))
	# Tails of the jacket on the kerb behind him.
	Palette.put(_chest, Palette.box(Vector3(0.27, 0.08, 0.17)), jacket, Vector3(0, -0.005, -0.01))
	# Scarf: wound round the neck, one end hanging down his front.
	Palette.put(_chest, Palette.box(Vector3(0.16, 0.06, 0.15)), scarf, Vector3(0, 0.35, 0.005))
	Palette.put(_chest, Palette.box(Vector3(0.05, 0.16, 0.025)), scarf, Vector3(0.045, 0.27, 0.085), Vector3(0.1, 0, 0.12))

	for i in 2:
		var side := -1 if i == 0 else 1  # i 0: his right hand (-X, facing +Z), i 1: his left
		var shoulder := Palette.pivot(_chest, Vector3(side * 0.135, 0.31, 0))
		Palette.put(shoulder, Palette.box(Vector3(0.075, 0.2, 0.08)), jacket, Vector3(0, -0.095, 0))
		var elbow := Palette.pivot(shoulder, Vector3(0, -0.19, 0))
		Palette.put(elbow, Palette.box(Vector3(0.07, 0.17, 0.075)), jacket, Vector3(0, -0.085, 0))
		# Sleeve rolled back once; a grubby hand.
		Palette.put(elbow, Palette.box(Vector3(0.078, 0.03, 0.083)), patch, Vector3(0, -0.16, 0))
		Palette.put(elbow, Palette.box(Vector3(0.05, 0.065, 0.035)), grime if i == 1 else skin, Vector3(0, -0.205, 0))
		# Elbows on the knees, hands hanging between them.
		shoulder.rotation = Vector3(-0.95, 0, side * 0.12)
		elbow.rotation = Vector3(-0.85, 0, 0)
		_shoulders.append(shoulder)
		_elbows.append(elbow)
		_rest_shoulders.append(shoulder.basis)
		_rest_elbows.append(elbow.rotation)

	# Head: thin neck, round grubby face, flat cap pulled down, hair sticking out under it.
	_head = Palette.pivot(_chest, Vector3(0, 0.37, 0.01))
	_head.rotation.x = -0.32  # chin up a little against the hunch, eyes on the board
	_rest_head = _head.basis
	Palette.put(_head, Palette.box(Vector3(0.055, 0.06, 0.055)), skin, Vector3(0, 0.02, 0))
	Palette.put(_head, Palette.sphere(0.078, 0.17), skin, Vector3(0, 0.1, 0.005))
	Palette.put(_head, Palette.box(Vector3(0.04, 0.03, 0.012)), grime, Vector3(0.04, 0.075, 0.07), Vector3(0, 0.4, 0))
	for side: int in [-1, 1]:
		Palette.put(_head, Palette.box(Vector3(0.018, 0.016, 0.01)), dark, Vector3(side * 0.03, 0.115, 0.074))
		Palette.put(_head, Palette.box(Vector3(0.022, 0.04, 0.03)), skin, Vector3(side * 0.08, 0.1, 0.0))
	Palette.put(_head, Palette.box(Vector3(0.018, 0.028, 0.02)), skin, Vector3(0, 0.094, 0.084))
	Palette.put(_head, Palette.box(Vector3(0.035, 0.008, 0.008)), dark, Vector3(0, 0.06, 0.077))
	for tuft in 5:
		var angle := -1.1 + tuft * 0.55
		Palette.put(_head, Palette.box(Vector3(0.04, 0.045, 0.03)), hair,
			Vector3(sin(angle) * 0.07, 0.14, -cos(angle) * 0.055), Vector3(0.3, angle, 0.2 * (tuft % 2)))
	var crown := Palette.pivot(_head, Vector3(0, 0.168, 0.0))
	crown.rotation = Vector3(0.12, 0, -0.08)
	Palette.put(crown, Palette.cylinder(0.088, 0.086, 0.038, 14), cap, Vector3(0, 0, -0.005))
	Palette.put(crown, Palette.cylinder(0.07, 0.088, 0.02, 14), cap, Vector3(0.0, 0.025, 0.01))
	Palette.put(crown, Palette.box(Vector3(0.13, 0.01, 0.07)), cap, Vector3(0, -0.014, 0.1), Vector3(0.18, 0, 0))
	if not _reduced_motion:
		_fidgets()


## Where his head is (world space), for the camera to find him.
func head_position() -> Vector3:
	return _head.global_position + _head.global_basis.y * 0.1


## Where his right hand is (world space): what he plays and snatches with.
func hand_position() -> Vector3:
	return _elbows[0].global_transform * Vector3(0, -0.21, 0)


## Reaches out over the board to `target` (world space) and back: his move. The piece should
## move REACH_SECONDS after this starts.
func reach(target: Vector3) -> void:
	_arm_to(0, target, REACH_SECONDS, 0.68, 0.35)


## Lunges for the coin at `target` (world space) and keeps the hand there a moment.
func snatch(target: Vector3) -> void:
	_arm_to(0, target, 0.22, 0.78, 0.55)


## Turns his head to look at `target` (world space) for `hold` seconds, then back to the board.
## Returns the seconds until his head is back at rest (-1: it stays on `target`).
func look_at_point(target: Vector3, hold: float, turn := 0.35) -> float:
	_stir()
	if _head_tween:
		_head_tween.kill()
	var from := _head.basis.get_rotation_quaternion()
	var parent := (_head.get_parent() as Node3D).global_basis
	var aim := parent.inverse() * Basis.looking_at(target - _head.global_position, Vector3.UP, true)
	var to := aim.get_rotation_quaternion()
	var rest := _rest_head.get_rotation_quaternion()
	_head_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_head_tween.tween_method(func(t: float) -> void: _head.basis = Basis(from.slerp(to, t)), 0.0, 1.0, turn)
	if hold < 0.0:
		return -1.0
	_head_tween.tween_interval(hold)
	_head_tween.tween_method(func(t: float) -> void: _head.basis = Basis(to.slerp(rest, t)), 0.0, 1.0, turn * 1.4)
	return turn + hold + turn * 1.4


## He won: sits up straight, both fists up.
func cheer() -> void:
	_pose(-0.1, [Vector3(-2.9, 0, -0.25), Vector3(-2.9, 0, 0.25)], [Vector3(-0.5, 0, 0), Vector3(-0.5, 0, 0)], -0.25)


## He lost: slumps, head down, arms hanging.
func sulk() -> void:
	_pose(0.62, [Vector3(-0.25, 0, -0.1), Vector3(-0.25, 0, 0.1)], [Vector3(-0.15, 0, 0), Vector3(-0.15, 0, 0)], 0.45)


## Back to the board, hunched over it.
func settle() -> void:
	var shoulders: Array[Vector3] = []
	for basis in _rest_shoulders:
		shoulders.append(basis.get_euler())
	_pose(HUNCH, shoulders, _rest_elbows, _rest_head.get_euler().x)


func _pose(hunch: float, shoulders: Array, elbows: Array, head_pitch: float, seconds := 0.45) -> void:
	_stir()
	if _pose_tween:
		_pose_tween.kill()
	_pose_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_pose_tween.tween_property(_torso, "rotation:x", hunch, seconds)
	for i in 2:
		_pose_tween.tween_property(_shoulders[i], "rotation", shoulders[i], seconds)
		_pose_tween.tween_property(_elbows[i], "rotation", elbows[i], seconds)
	_pose_tween.tween_property(_head, "rotation", Vector3(head_pitch, 0, 0), seconds)


## Leans in and points arm `i` straight at `target`, holds a beat, and comes back.
func _arm_to(i: int, target: Vector3, out_seconds: float, lean: float, hold: float) -> void:
	_stir()
	if _pose_tween:
		_pose_tween.kill()
	var shoulder := _shoulders[i]
	var elbow := _elbows[i]
	# Where the shoulder will be once he has leant in, to aim from there.
	var before := _torso.rotation.x
	_torso.rotation.x = lean
	var parent := (shoulder.get_parent() as Node3D).global_basis
	var down := (target - shoulder.global_position).normalized()
	_torso.rotation.x = before
	# Point the arm's -Y at the target.
	var y := -down
	var x := Vector3.UP.cross(y)
	x = x.normalized() if x.length() > 0.01 else Vector3.RIGHT
	var aim := parent.inverse() * Basis(x, y, x.cross(y).normalized())
	var from := shoulder.basis.get_rotation_quaternion()
	var to := aim.orthonormalized().get_rotation_quaternion()
	var rest := _rest_shoulders[i].get_rotation_quaternion()
	var bent := elbow.rotation
	_pose_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_pose_tween.tween_method(func(t: float) -> void:
		_torso.rotation.x = lerpf(before, lean, t)
		shoulder.basis = Basis(from.slerp(to, t))
		elbow.rotation = bent.lerp(Vector3(-0.08, 0, 0), t), 0.0, 1.0, out_seconds)
	_pose_tween.tween_interval(hold)
	_pose_tween.tween_method(func(t: float) -> void:
		_torso.rotation.x = lerpf(lean, HUNCH, t)
		shoulder.basis = Basis(to.slerp(rest, t))
		elbow.rotation = Vector3(-0.08, 0, 0).lerp(_rest_elbows[i], t), 0.0, 1.0, out_seconds * 1.3)


## He does something on purpose: no fidget mid-way, and the next one a full wait after it. He
## only fidgets when idle, so moving casters (and their shadow redraws) come one thing at a time.
func _stir() -> void:
	if _fidget == null:
		return
	_fidget.kill()
	_chest.scale = Vector3.ONE
	_chest.rotation = Vector3.ZERO
	_fidgets()


## Every few seconds a short fidget (a sniff and a shrug, a scratch under the cap's edge with a
## tilt of the head), then still again; a looping tween, not a per-frame script.
func _fidgets() -> void:
	_fidget = create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_fidget.tween_interval(6.5)
	_fidget.tween_property(_chest, "scale", Vector3(1.03, 1.04, 1.04), 0.35)
	_fidget.tween_property(_chest, "scale", Vector3.ONE, 0.5)
	_fidget.tween_interval(8.0)
	_fidget.tween_property(_chest, "rotation", Vector3(0, 0.08, 0.06), 0.5)
	_fidget.tween_interval(1.2)
	_fidget.tween_property(_chest, "rotation", Vector3.ZERO, 0.6)

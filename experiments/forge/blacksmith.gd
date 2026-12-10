extends "res://common/scene_kit.gd"
## The forge's blacksmith, built from boxes the way the inn's bartender and the sewer's guard are:
## old, short and stocky, bald on top with a crown of white hair round the sides and back, a thick
## white beard down onto his chest, a black leather apron over brown shirt and trousers soiled with
## sweat, oil and scorch marks, sleeves rolled to the elbow over bare forearms.
## Seated. Local space: origin on the ground under his seat, facing +Z (the board and you).
## Every joint's boxes are merged into one mesh per material (docs/PERFORMANCE.md, section 5).
## Motion, as the guard's: he studies the board, breathing; look_at_target() turns his head to
## something (you); nod() greets you; settle() puts his eyes back on the board; reach(point)
## stretches his hand out to a point on the board and back. Now and then he strokes his beard.
## His other hand holds a hammer: with set_work(point) its face rests flat on his work there (head
## upright, handle level), and smash(point) lifts it off the work, cocks it back high over a point on
## the board, leaning in over the anvil, and brings it down there in an arc, face first (struck fires at the blow, strike_done once the hammer is back
## at rest on the work).

## The hammer has come down: the sparks fly now.
signal struck
## The hammer is back at rest after a strike.
signal strike_done

## How long reach() takes to get its hand to the piece.
const REACH_SECONDS := 0.32
const REST_ARM := Vector2(-0.6, -1.0)
## Shoulder to elbow, and elbow to fingertips, for the reach.
const UPPER_ARM := 0.26
const FOREARM := 0.35
## The hammer: elbow to wrist, and wrist to the middle of the hammer's head along its handle.
const ELBOW_TO_WRIST := 0.21
const HAMMER_LENGTH := 0.46
## The hammer's head lies across the end of the handle along the wrist's Z axis: its striking face is
## its -Z end, this far from the handle (the peen end is shorter, toward +Z).
const HAMMER_FACE := 0.057
## The arm that holds the hammer (index into _shoulders: 1, his right, toward the anvil's horn).
const HAMMER_ARM := 1
## How long smash() takes to swing the hammer up over its target, to hold it there, to bring it
## down, to rest on the blow, and to carry it back to the work.
const RAISE_SECONDS := 0.55
const HOLD_SECONDS := 0.18
const BLOW_SECONDS := 0.09
const REST_SECONDS := 0.3
const RETURN_SECONDS := 0.6
## How high his fist is raised over where it holds the hammer for the blow, and how far back
## toward him; and how far the hammer is cocked back (radians: its handle swings from level, face
## down, up past upright, face forward), so the blow brings the head down in an arc, face first.
const RAISE_HEIGHT := 0.2
const RAISE_BACK := 0.15
const RAISE_SWING := 2.3
## How far he leans in over the anvil to bring the hammer down on the far side of the board.
const SMASH_LEAN := 0.76

var _shirt := _paint(Color("5e4129"), 0.97)
var _shirt_roll := _paint(Color("6c4c30"), 0.97)
var _trousers := _paint(Color("4a3422"), 0.97)
var _apron := _paint(Color("1a1614"), 0.6)
var _skin := _paint(Color("b08a72"), 0.7)
var _flush := _paint(Color("a86e5c"), 0.7)
var _hair := _paint(Color("d8d2c8"), 0.9)
var _hair_shade := _paint(Color("b5ada2"), 0.9)
var _eyes := _paint(Color("1a1210"), 0.4)
var _boots := _paint(Color("221a14"), 0.7)
## The grime: sweat darkening the shirt, oil smeared glossy, the apron scorched.
var _sweat := _paint(Color("4f3622"), 0.97)
var _oil := _paint(Color("1c1916"), 0.35)
var _scorch := _paint(Color("0f0b09"), 1.0)
var _handle := _paint(Color("5a3d24"), 0.8)
var _iron := _paint(Color("2e2b29"), 0.45, 0.7)

var _phase := 2.3
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _shoulders: Array[Node3D] = []
var _elbows: Array[Node3D] = []
var _wrists: Array[Node3D] = []
var _torso_pitch := 0.16
var _study_pitch := 0.32
var _look := 0.0
var _look_target: Node3D
var _nod := 0.0
var _reach := 0.0
var _reach_point := Vector3.ZERO
## Where the hammer's head rests (world space), and how far it is raised off it (0 resting, 1 high).
var _work := Vector3.ZERO
var _has_work := false
var _raise := 0.0
## Where a smash lands (world space), and how far the hammer has gone from the work toward it (0 on
## the work, 1 over the target).
var _target := Vector3.ZERO
var _toward := 0.0
var _striking := false
## Boxes waiting to be merged: joint -> material -> [Transform3D].
var _parts := {}


## `feet_at`: the height his boots rest on (a short man on a tall stool props his feet up).
func build(seat_height: float, feet_at := 0.0) -> void:
	var hip_y := seat_height + 0.06
	_hips = _pivot(self, Vector3(0, hip_y, -0.02))
	_build_legs(hip_y - feet_at)
	_torso = _pivot(_hips, Vector3.ZERO)
	_build_torso()
	_head = _pivot(_torso, Vector3(0, 0.47, 0.01))
	_build_head()
	_build_arms()
	_merge()
	_animate()


## A box of `size` at `at` in `joint`'s space, turned by `angles`, merged later.
func _part(joint: Node3D, material: Material, at: Vector3, size: Vector3, angles := Vector3.ZERO) -> void:
	if not _parts.has(joint):
		_parts[joint] = {}
	if not _parts[joint].has(material):
		_parts[joint][material] = []
	_parts[joint][material].append(Transform3D(Basis.from_euler(angles) * Basis.from_scale(size), at))


func _merge() -> void:
	var unit := BoxMesh.new()
	for joint: Node3D in _parts:
		for material: Material in _parts[joint]:
			var tool := SurfaceTool.new()
			for place: Transform3D in _parts[joint][material]:
				tool.append_from(unit, 0, place)
			var node := MeshInstance3D.new()
			node.mesh = tool.commit()
			node.material_override = material
			joint.add_child(node)
	_parts.clear()


## Thick thighs along the seat, shins down to heavy boots, the apron's skirt over his lap and
## hanging off his knees, scorched along its hem; oil wiped down the trousers.
## `hip_y`: the hips' height over what his feet rest on.
func _build_legs(hip_y: float) -> void:
	_part(_hips, _trousers, Vector3.ZERO, Vector3(0.4, 0.16, 0.3))
	# Shins slant back from the knee so his boots tuck under him onto the stool's rung.
	var knee := Vector2(0.38, -0.06)
	var ankle := Vector2(0.1, -hip_y + 0.24)
	var shin := knee - ankle
	var shin_angle := atan2(shin.x, shin.y)
	for side: int in [-1, 1]:
		var x := side * 0.11
		_part(_hips, _trousers, Vector3(x, -0.005, 0.19), Vector3(0.165, 0.165, 0.4))
		var middle := (knee + ankle) * 0.5
		_part(_hips, _trousers, Vector3(x, middle.y, middle.x), Vector3(0.145, shin.length() + 0.08, 0.145), Vector3(shin_angle, 0, 0))
		_part(_hips, _boots, Vector3(x, -hip_y + 0.15, ankle.x), Vector3(0.16, 0.2, 0.17))
		_part(_hips, _boots, Vector3(x, -hip_y + 0.05, ankle.x + 0.04), Vector3(0.155, 0.1, 0.24))
		# Oil wiped on the trousers where he dries his hands, down the thigh's outside.
		_part(_hips, _oil, Vector3(side * 0.194, -0.01, 0.2), Vector3(0.002, 0.07, 0.12))
	# The apron's skirt over the thighs, then hanging off the knees almost to the boots.
	_part(_hips, _apron, Vector3(0, 0.09, 0.19), Vector3(0.42, 0.012, 0.42))
	var drop := minf(0.42, hip_y - 0.36)
	_part(_hips, _apron, Vector3(0, 0.09 - drop * 0.5, 0.405), Vector3(0.42, drop, 0.012))
	# Scorch along the hem and a few burnt holes, where sparks off the anvil land.
	for burn: Array in [[-0.13, 0.05, 0.08], [0.04, 0.03, 0.12], [0.15, 0.06, 0.06]]:
		_part(_hips, _scorch, Vector3(burn[0], 0.09 - drop + burn[1] * 0.5, 0.4115), Vector3(burn[2], burn[1], 0.002))
	_part(_hips, _scorch, Vector3(-0.05, 0.09 - drop * 0.45, 0.4115), Vector3(0.02, 0.018, 0.002))
	_part(_hips, _scorch, Vector3(0.1, 0.09 - drop * 0.65, 0.4115), Vector3(0.015, 0.015, 0.002))


## A broad barrel of a body in a brown shirt dark with sweat under the arms, down the chest and
## the back; the apron's bib on its front, its strap over the shoulders and ties round the waist.
func _build_torso() -> void:
	_part(_torso, _shirt, Vector3(0, 0.14, 0), Vector3(0.43, 0.28, 0.31))
	_part(_torso, _shirt, Vector3(0, 0.34, 0), Vector3(0.46, 0.18, 0.28))
	_part(_torso, _shirt, Vector3(0, 0.43, 0), Vector3(0.5, 0.06, 0.26))
	_part(_torso, _skin, Vector3(0, 0.47, 0.01), Vector3(0.13, 0.05, 0.13))
	# Sweat: under each arm, a dark patch down the chest between the straps, and down the back.
	for side: int in [-1, 1]:
		_part(_torso, _sweat, Vector3(side * 0.231, 0.33, 0), Vector3(0.002, 0.11, 0.13))
	_part(_torso, _sweat, Vector3(0, 0.41, 0.141), Vector3(0.12, 0.07, 0.002))
	_part(_torso, _sweat, Vector3(0, 0.3, -0.141), Vector3(0.2, 0.22, 0.002))
	# The apron: bib over the chest, a lower panel over the belly, oil smeared on both.
	_part(_torso, _apron, Vector3(0, 0.29, 0.15), Vector3(0.3, 0.26, 0.012))
	_part(_torso, _apron, Vector3(0, 0.09, 0.161), Vector3(0.42, 0.18, 0.012))
	_part(_torso, _oil, Vector3(0.07, 0.25, 0.157), Vector3(0.07, 0.025, 0.002), Vector3(0, 0, 0.3))
	_part(_torso, _oil, Vector3(-0.1, 0.07, 0.168), Vector3(0.08, 0.05, 0.002))
	_part(_torso, _scorch, Vector3(-0.04, 0.33, 0.157), Vector3(0.025, 0.02, 0.002))
	for side: int in [-1, 1]:
		# The neck strap, up from the bib's corners and over the shoulders.
		_part(_torso, _apron, Vector3(side * 0.12, 0.43, 0.1), Vector3(0.03, 0.08, 0.04))
		_part(_torso, _apron, Vector3(side * 0.12, 0.461, -0.02), Vector3(0.03, 0.006, 0.24))
		# The waist ties round the sides.
		_part(_torso, _apron, Vector3(side * 0.217, 0.07, 0.0), Vector3(0.006, 0.03, 0.32))
	_part(_torso, _apron, Vector3(0, 0.07, -0.158), Vector3(0.44, 0.03, 0.006))
	_part(_torso, _apron, Vector3(0, 0.06, -0.165), Vector3(0.06, 0.045, 0.02))
	_part(_torso, _apron, Vector3(0.025, 0.01, -0.165), Vector3(0.02, 0.08, 0.006), Vector3(0, 0, 0.2))


## Bald on top, a crown of white hair round the sides and back, bushy white brows, a broad
## flushed nose and a thick white beard from ear to ear, down onto his chest.
func _build_head() -> void:
	_part(_head, _skin, Vector3(0, 0.11, 0), Vector3(0.19, 0.2, 0.21))
	_part(_head, _skin, Vector3(0, 0.215, -0.005), Vector3(0.155, 0.04, 0.18))
	for side: int in [-1, 1]:
		_part(_head, _skin, Vector3(side * 0.1, 0.09, 0.015), Vector3(0.02, 0.05, 0.04))
		# The crown of hair: thick over the ears and round the back, wisps standing off it.
		_part(_head, _hair, Vector3(side * 0.099, 0.115, -0.055), Vector3(0.03, 0.09, 0.1))
		_part(_head, _hair, Vector3(side * 0.112, 0.15, -0.03), Vector3(0.02, 0.03, 0.05), Vector3(0, 0, side * 0.5))
		_part(_head, _hair_shade, Vector3(side * 0.1, 0.075, -0.06), Vector3(0.028, 0.03, 0.08))
		# Bushy brows.
		_part(_head, _hair, Vector3(side * 0.047, 0.145, 0.107), Vector3(0.07, 0.024, 0.03), Vector3(0, 0, side * -0.15))
		_part(_head, _eyes, Vector3(side * 0.043, 0.118, 0.106), Vector3(0.03, 0.014, 0.004))
		_part(_head, _flush, Vector3(side * 0.06, 0.085, 0.104), Vector3(0.045, 0.03, 0.006))
		# The beard down each side of the jaw from the ears.
		_part(_head, _hair, Vector3(side * 0.088, 0.035, 0.035), Vector3(0.035, 0.11, 0.13))
	_part(_head, _hair, Vector3(0, 0.11, -0.11), Vector3(0.18, 0.09, 0.025))
	_part(_head, _hair_shade, Vector3(0, 0.07, -0.112), Vector3(0.15, 0.03, 0.022))
	_part(_head, _flush, Vector3(0, 0.088, 0.118), Vector3(0.045, 0.06, 0.04))
	# Moustache, the beard's mass round the chin, and its fall onto the chest in tufts.
	_part(_head, _hair, Vector3(0, 0.048, 0.113), Vector3(0.13, 0.032, 0.03))
	_part(_head, _hair, Vector3(0, -0.01, 0.07), Vector3(0.2, 0.13, 0.11))
	_part(_head, _hair, Vector3(0, -0.07, 0.09), Vector3(0.18, 0.08, 0.09))
	# The beard's fall rests on his chest: it hangs from the torso, so it stays on his front
	# however far he bows his head over the board.
	_part(_torso, _hair, Vector3(0, 0.39, 0.185), Vector3(0.2, 0.14, 0.08))
	_part(_torso, _hair, Vector3(0, 0.28, 0.18), Vector3(0.17, 0.12, 0.06))
	_part(_torso, _hair_shade, Vector3(0, 0.33, 0.2115), Vector3(0.02, 0.16, 0.003))
	_part(_torso, _hair_shade, Vector3(0.05, 0.3, 0.2115), Vector3(0.015, 0.12, 0.003))
	_part(_torso, _hair_shade, Vector3(-0.055, 0.32, 0.2115), Vector3(0.015, 0.1, 0.003))
	for tuft: Array in [[-0.055, 0.05], [0.0, 0.08], [0.055, 0.04]]:
		_part(_torso, _hair, Vector3(tuft[0], 0.22 - tuft[1] * 0.5, 0.175), Vector3(0.05, tuft[1], 0.05))


## Brown sleeves rolled to the elbow, sweat at the shoulder, bare forearms with a burn scar, and big
## hands.
func _build_arms() -> void:
	for side: int in [1, -1]:
		var shoulder := _pivot(_torso, Vector3(side * 0.255, 0.42, 0))
		_part(shoulder, _shirt, Vector3(0, -0.11, 0), Vector3(0.125, 0.22, 0.125))
		_part(shoulder, _oil, Vector3(side * 0.0635, -0.13, 0.02), Vector3(0.002, 0.06, 0.05))
		_part(shoulder, _shirt_roll, Vector3(0, -0.235, 0), Vector3(0.135, 0.05, 0.135))
		var elbow := _pivot(shoulder, Vector3(0, -0.26, 0))
		_part(elbow, _skin, Vector3(0, -0.1, 0), Vector3(0.095, 0.2, 0.095))
		_part(elbow, _flush, Vector3(side * 0.048, -0.12, 0.01), Vector3(0.002, 0.04, 0.03))
		var wrist := _pivot(elbow, Vector3(0, -0.21, 0))
		# Palm toward -Z (down on the anvil when the forearm comes forward), fingers curled.
		_part(wrist, _skin, Vector3(0, -0.05, 0), Vector3(0.1, 0.1, 0.048))
		_part(wrist, _skin, Vector3(0, -0.12, -0.012), Vector3(0.095, 0.05, 0.038))
		_part(wrist, _skin, Vector3(-side * 0.058, -0.055, -0.012), Vector3(0.03, 0.06, 0.034))
		if side == -1:
			# The hammer in his fist: its handle runs on from the forearm, its head across the end.
			_part(wrist, _handle, Vector3(0, -0.02 - HAMMER_LENGTH * 0.5, 0), Vector3(0.02, HAMMER_LENGTH - 0.02, 0.022))
			# Its striking face is the -Z end of the head (HAMMER_FACE).
			_part(wrist, _iron, Vector3(0, -HAMMER_LENGTH, -0.008), Vector3(0.036, 0.036, 0.085))
			_part(wrist, _iron, Vector3(0, -HAMMER_LENGTH, 0.005 - HAMMER_FACE), Vector3(0.042, 0.042, 0.01))
		_shoulders.append(shoulder)
		_elbows.append(elbow)
		_wrists.append(wrist)


## Where his eyes are, for you to look at.
func head_position() -> Vector3:
	return _head.global_position + Vector3(0, 0.12, 0)


## Looks up from the board and follows `target` with his eyes.
func look_at_target(target: Node3D) -> void:
	_look_target = target
	create_tween().tween_property(self, "_look", 1.0, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## A slow nod: sit down, then.
func nod() -> void:
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_interval(0.15)
	tween.tween_property(self, "_nod", 1.0, 0.3)
	tween.tween_property(self, "_nod", 0.0, 0.4)


## Eyes back down on the board, to play.
func settle() -> void:
	create_tween().tween_property(self, "_look", 0.0, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Reaches out to `point` (a piece on the board) and back.
func reach(point: Vector3) -> void:
	_reach_point = point
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "_reach", 1.0, REACH_SECONDS)
	tween.tween_interval(0.3)
	tween.tween_property(self, "_reach", 0.0, 0.5)


## Rests the hammer's head on his work at `point` (world space).
func set_work(point: Vector3) -> void:
	_work = point
	_has_work = true


## Lifts the hammer off the work, swings it up high over `point` (world space: a square on the
## board), leaning in over the anvil, and brings it down there: `struck` at the blow, `strike_done`
## once it's back at rest on the work. A smash already under way carries on (and still signals).
func smash(point: Vector3) -> void:
	if _striking:
		return
	_striking = true
	_target = point
	var tween := create_tween()
	tween.set_parallel()
	tween.tween_property(self, "_toward", 1.0, RAISE_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "_raise", 1.0, RAISE_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.chain().tween_interval(HOLD_SECONDS)
	tween.chain().tween_property(self, "_raise", 0.0, BLOW_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void: struck.emit())
	# The hammer jumps off the blow, rests, then he carries it back to the work.
	tween.chain().tween_property(self, "_raise", 0.08, 0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(self, "_raise", 0.0, 0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.chain().tween_interval(REST_SECONDS)
	tween.chain().tween_property(self, "_raise", 0.35, RETURN_SECONDS * 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "_toward", 0.0, RETURN_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.chain().tween_property(self, "_raise", 0.0, RETURN_SECONDS * 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(func() -> void:
		_striking = false
		strike_done.emit())


## Points arm `side` so the end of a forearm `forearm` long lands on `point` (world space),
## blended `weight` from its resting pose: a two-bone reach, the elbow bent so the end comes down
## onto the point, elbow up; out of arm's length the arm points at it, straight.
func _aim_arm(side: int, point: Vector3, weight: float, forearm: float) -> void:
	var shoulder := _shoulders[side]
	var rest := Quaternion(Basis.from_euler(Vector3(REST_ARM.x, 0, (0.14 if side == 0 else -0.14))))
	var toward: Vector3 = (shoulder.get_parent() as Node3D).global_basis.inverse() * (point - shoulder.global_position)
	var span := clampf(toward.length(), absf(UPPER_ARM - forearm) + 0.02, UPPER_ARM + forearm - 0.001)
	var bend := PI - acos(clampf((UPPER_ARM * UPPER_ARM + forearm * forearm - span * span) / (2.0 * UPPER_ARM * forearm), -1.0, 1.0))
	var raise := acos(clampf((UPPER_ARM * UPPER_ARM + span * span - forearm * forearm) / (2.0 * UPPER_ARM * span), -1.0, 1.0))
	var arm_aim := Quaternion(Vector3.DOWN, toward.normalized()) * Quaternion(Vector3.UP, PI) * Quaternion(Vector3.RIGHT, raise)
	shoulder.quaternion = rest.slerp(arm_aim, weight)
	_elbows[side].rotation.x = lerpf(REST_ARM.y, -bend, weight)
	_wrists[side].rotation.x = 0.0


## Where the hammer's face comes down: on the work or on a smash's target (or on the way between).
func _hammer_point() -> Vector3:
	return _work.lerp(_target, _toward)


## Holds the hammer for a blow on `point` (world space), raised off it by _raise: at 0 its face is
## flat on the point, the head upright and the handle level, running back from it to his fist; raised,
## his fist comes up and back and the hammer is cocked back over it, so the head swings down in an
## arc face first. The arm reaches the fist there (two bones), and the wrist turns the hammer.
func _hold_hammer(point: Vector3) -> void:
	# Level, from his shoulder out toward the point: the fist comes as close to him as it can.
	var away := point - _shoulders[HAMMER_ARM].global_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.001 else Vector3.BACK
	var swing := RAISE_SWING * _raise
	# The handle, from his fist to the head, and the face's outward normal.
	var handle := away * cos(swing) + Vector3.UP * sin(swing)
	var face := Vector3.DOWN * cos(swing) + away * sin(swing)
	var fist := point + Vector3(0, HAMMER_FACE + 0.002, 0) - away * HAMMER_LENGTH
	fist += (Vector3.UP * RAISE_HEIGHT - away * RAISE_BACK) * _raise
	_aim_arm(HAMMER_ARM, fist, 1.0, ELBOW_TO_WRIST)
	# The wrist's -Y runs down the handle, its -Z out of the face.
	var y := -handle
	var z := -face
	var want := Basis(y.cross(z), y, z)
	var elbow := _elbows[HAMMER_ARM]
	_wrists[HAMMER_ARM].quaternion = (elbow.global_basis.orthonormalized().inverse() * want).get_rotation_quaternion()


func _animate() -> void:
	super()
	if not _torso:
		return
	var t := _elapsed + _phase
	# Slow, heavy breathing.
	_torso.scale = Vector3(1.0 + 0.014 * sin(t * 1.2), 1.0, 1.0 + 0.018 * sin(t * 1.2))
	# He leans in hard to reach across the anvil: his arms are short for it.
	_torso.rotation.x = _torso_pitch + 0.03 * sin(t * 0.35) + 0.4 * _reach - 0.1 * _look - 0.08 * _raise + SMASH_LEAN * _toward
	_torso.rotation.z = 0.02 * sin(t * 0.3)
	var study := Vector2(0.16 * sin(t * 0.33) + 0.07 * sin(t * 0.87), _study_pitch + 0.05 * sin(t * 0.55))
	var looking := study
	if _look_target:
		var seen := _torso.global_basis.inverse() * (_look_target.global_position - _head.global_position)
		var across := Vector2(seen.x, seen.z).length()
		looking = Vector2(clampf(atan2(seen.x, seen.z), -1.2, 1.2), clampf(atan2(-seen.y, across), -0.6, 0.8))
	var aim := study.lerp(looking, _look)
	_head.rotation = Vector3(aim.y + 0.35 * _nod - 0.25 * _reach, aim.x, 0.0)
	for side in 2:
		var shoulder := _shoulders[side]
		var rest := Quaternion(Basis.from_euler(Vector3(REST_ARM.x, 0, (0.14 if side == 0 else -0.14))))
		if side == 0 and _reach > 0.0:
			_aim_arm(side, _reach_point, _reach, FOREARM)
		elif side == HAMMER_ARM and _has_work:
			# The hammer's face on the work, or raised for a blow.
			_hold_hammer(_hammer_point())
		else:
			# Now and then his free hand comes up to stroke his beard.
			var stroke := 0.0
			if side == (1 - HAMMER_ARM if _has_work else 1):
				var into := fposmod(t + _phase * 2.0, 10.0)
				stroke = (sin(into / 2.8 * PI) if into < 2.8 else 0.0) * (1.0 - _look)
			shoulder.quaternion = rest.slerp(Quaternion(Basis.from_euler(Vector3(-0.7, 0.4, -0.1))), stroke)
			_elbows[side].rotation.x = lerpf(REST_ARM.y, -2.1 + 0.15 * sin(t * 3.0) * stroke, stroke)
			_wrists[side].quaternion = Quaternion.IDENTITY

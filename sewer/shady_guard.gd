extends "res://common/scene_kit.gd"
## The shady guard who keeps the sewer gate, built from boxes the way the inn's bartender is:
## a dark hood pulled down over a barred iron face guard, its cloak hanging open over a ragged
## purple tabard and scale armour, a dagger at his belt and his sword leaning beside him.
## Seated. Local space: origin on the ground under his seat, facing +Z (the board and you).
## Every joint's boxes are merged into one mesh per material (docs/PERFORMANCE.md, section 5),
## so the whole figure is a few dozen draws however many boxes it's made of.
## Motion: he studies the board, breathing; look_at_target() turns his head to something (you);
## nod() greets you; settle() puts his eyes back on the board; reach(point) stretches his right
## hand out to a point on the board and back.

## How long reach() takes to get its hand to the piece.
const REACH_SECONDS := 0.32

var _scale_mail := _paint(Color("6c7074"), 0.42, 0.7)
var _scale_shade := _paint(Color("44484c"), 0.5, 0.6)
var _helm_iron := _paint(Color("62666a"), 0.4, 0.8)
var _helm_dark := _paint(Color("3c3e42"), 0.45, 0.7)
var _bronze := _paint(Color("7a5634"), 0.4, 0.65)
var _void := _paint(Color("050405"), 1.0)
var _tabard := _paint(Color("43384a"), 0.97)
var _faded := _paint(Color("3b3129"), 1.0)
var _hood := _paint(Color("17151a"), 1.0)
var _hood_lining := _paint(Color("0a080b"), 0.97)
var _sleeve := _paint(Color("27232a"), 1.0)
var _trousers := _paint(Color("25211f"), 1.0)
var _leather := _paint(Color("3a2618"), 0.65)
var _boots := _paint(Color("191412"), 0.7)
var _hands := _paint(Color("8e7466"), 0.65)

var _phase := 4.1
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _shoulders: Array[Node3D] = []
var _elbows: Array[Node3D] = []
var _wrists: Array[Node3D] = []
var _torso_pitch := 0.18
var _study_pitch := 0.45
var _look := 0.0
var _look_target: Node3D
var _nod := 0.0
var _reach := 0.0
var _reach_point := Vector3.ZERO
## Boxes waiting to be merged: joint -> material -> [Transform3D].
var _parts := {}

const REST_ARM := Vector2(-0.55, -0.95)


func build(seat_height: float) -> void:
	_hips = _pivot(self, Vector3(0, seat_height + 0.06, -0.02))
	_build_legs(seat_height + 0.06)
	_torso = _pivot(_hips, Vector3.ZERO)
	_build_torso()
	_head = _pivot(_torso, Vector3(0, 0.6, 0.01))
	_build_helm()
	_build_arms()
	_build_sword()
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


## Thighs forward along the seat, shins down to the ground, the ragged tabard over the lap.
func _build_legs(hip_y: float) -> void:
	_part(_hips, _trousers, Vector3(0, 0.0, 0.0), Vector3(0.38, 0.16, 0.28))
	for side: int in [-1, 1]:
		var x := side * 0.1
		_part(_hips, _trousers, Vector3(x, -0.005, 0.21), Vector3(0.15, 0.15, 0.44))
		_part(_hips, _trousers, Vector3(x, -0.17, 0.41), Vector3(0.13, 0.3, 0.13))
		_part(_hips, _boots, Vector3(x, -hip_y + 0.17, 0.41), Vector3(0.145, 0.22, 0.15))
		_part(_hips, _boots, Vector3(x, -hip_y + 0.05, 0.46), Vector3(0.14, 0.1, 0.26))
	# The tabard's skirt over the thighs, hanging off the knees in rags that fade at the ends.
	_part(_hips, _tabard, Vector3(0, 0.085, 0.2), Vector3(0.26, 0.015, 0.4))
	var rags := [0.14, 0.2, 0.11, 0.23, 0.16, 0.12]
	for k in rags.size():
		var length: float = rags[k]
		var x := -0.11 + k * 0.044
		_part(_hips, _tabard, Vector3(x, 0.08 - length * 0.35, 0.405), Vector3(0.046, length * 0.7, 0.014))
		_part(_hips, _faded, Vector3(x, 0.08 - length * 0.85, 0.405), Vector3(0.04, length * 0.3, 0.012))


## Scale armour under a purple tabard, the cloak over it all, and a belt.
func _build_torso() -> void:
	_part(_torso, _scale_mail, Vector3(0, 0.15, 0), Vector3(0.36, 0.26, 0.24))
	_part(_torso, _scale_mail, Vector3(0, 0.38, 0), Vector3(0.42, 0.24, 0.26))
	_part(_torso, _scale_mail, Vector3(0, 0.52, 0), Vector3(0.46, 0.06, 0.24))
	# The scales: overlapping rows, each a ridge with a shadow under it, round the chest.
	for row in 7:
		var y := 0.07 + row * 0.064
		var half := 0.18 if row < 3 else 0.21
		for side: int in [-1, 1]:
			_part(_torso, _scale_shade, Vector3(side * (half + 0.004), y - 0.012, 0), Vector3(0.008, 0.014, 0.25))
		_part(_torso, _scale_shade, Vector3(0, y - 0.012, 0.004 - (0.12 if row < 3 else 0.13)), Vector3(half * 2.0, 0.014, 0.008))
	# The tabard, front and back, narrower than the chest so the scales show either side.
	for face: int in [-1, 1]:
		_part(_torso, _tabard, Vector3(0, 0.28, face * 0.137), Vector3(0.24, 0.5, 0.014))
	# Years of wear on the tabard: a rent at the chest the scales show through, a frayed hole
	# low on the left, a crude leather patch, and mud and grease down its front.
	_part(_torso, _scale_mail, Vector3(0.045, 0.43, 0.1448), Vector3(0.05, 0.075, 0.002), Vector3(0, 0, 0.3))
	_part(_torso, _scale_shade, Vector3(0.045, 0.43, 0.1452), Vector3(0.035, 0.008, 0.002), Vector3(0, 0, 0.3))
	_part(_torso, _scale_mail, Vector3(-0.07, 0.14, 0.1448), Vector3(0.035, 0.03, 0.002))
	_part(_torso, _leather, Vector3(0.06, 0.2, 0.1448), Vector3(0.06, 0.055, 0.002), Vector3(0, 0, -0.12))
	for stain: Array in [[Vector3(-0.05, 0.31, 0.1446), Vector3(0.045, 0.03, 0.002)],
			[Vector3(0.01, 0.1, 0.1446), Vector3(0.1, 0.04, 0.002)],
			[Vector3(-0.02, 0.24, -0.1446), Vector3(0.08, 0.05, 0.002)]]:
		_part(_torso, _leather, stain[0], stain[1])
	# The belt.
	_part(_torso, _leather, Vector3(0, 0.05, 0), Vector3(0.4, 0.06, 0.28))
	_part(_torso, _helm_dark, Vector3(-0.07, 0.05, 0.142), Vector3(0.06, 0.05, 0.01))
	# A dagger in its sheath, hanging at his left hip.
	_part(_torso, _leather, Vector3(0.2, -0.01, 0.12), Vector3(0.04, 0.17, 0.025), Vector3(0, 0, 0.2))
	_part(_torso, _helm_iron, Vector3(0.185, 0.1, 0.12), Vector3(0.07, 0.016, 0.03))
	_part(_torso, _leather, Vector3(0.183, 0.135, 0.12), Vector3(0.022, 0.05, 0.022))
	# The cloak, all of a piece with his hood: a mantle round the neck where the hood falls
	# into it, hanging open down his front either side of the tabard, and long behind.
	_part(_torso, _hood, Vector3(0, 0.575, -0.01), Vector3(0.38, 0.09, 0.31))
	_part(_torso, _hood, Vector3(0, 0.52, 0.03), Vector3(0.5, 0.07, 0.26))
	for side: int in [-1, 1]:
		_part(_torso, _hood, Vector3(side * 0.18, 0.27, 0.138), Vector3(0.11, 0.58, 0.022), Vector3(0, 0, side * 0.04))
		# Its edges turned back along the opening.
		_part(_torso, _hood_lining, Vector3(side * 0.127, 0.27, 0.15), Vector3(0.014, 0.56, 0.006), Vector3(0, 0, side * 0.04))
		_part(_torso, _hood, Vector3(side * 0.265, 0.3, -0.1), Vector3(0.025, 0.56, 0.1))
	_part(_torso, _hood, Vector3(0, 0.27, -0.155), Vector3(0.56, 0.64, 0.03))
	_part(_torso, _hood, Vector3(0, 0.575, -0.07), Vector3(0.52, 0.035, 0.18))
	# The front hems worn to rags: uneven tatters hanging below each side of the opening.
	var tatters := [0.07, 0.12, 0.05, 0.1, 0.08, 0.13, 0.06, 0.09]
	for k in tatters.size():
		var side := -1 if k < 4 else 1
		var x := side * (0.14 + (k % 4) * 0.026)
		var length: float = tatters[k]
		_part(_torso, _hood, Vector3(x, -0.02 - length * 0.5, 0.138), Vector3(0.022, length, 0.018), Vector3(0, 0, (k % 3 - 1) * 0.08))
	# A tear in the left front, the darker lining showing through, and mud dried on its hem.
	_part(_torso, _hood_lining, Vector3(-0.2, 0.18, 0.1502), Vector3(0.022, 0.07, 0.002), Vector3(0, 0, 0.35))
	for side: int in [-1, 1]:
		_part(_torso, _leather, Vector3(side * 0.18, 0.02, 0.1502), Vector3(0.1, 0.04, 0.002))
	# The cloak's skirt, down over the back and sides of his seat.
	_part(_torso, _hood, Vector3(0, -0.16, -0.17), Vector3(0.56, 0.36, 0.03))
	for side: int in [-1, 1]:
		_part(_torso, _hood, Vector3(side * 0.27, -0.12, -0.03), Vector3(0.025, 0.3, 0.28))
		# Its side hems in tatters too.
		for k in 4:
			var length: float = [0.08, 0.13, 0.06, 0.1][(k + (side + 1)) % 4]
			_part(_torso, _hood, Vector3(side * 0.27, -0.27 - length * 0.5, -0.12 + k * 0.07), Vector3(0.022, length, 0.05))


## His head: a dark hood pulled down over an iron face guard. The hood's peak shadows the eye
## plate with its two dark holes, and the bars run down to the chin; nothing of him shows inside.
func _build_helm() -> void:
	_part(_head, _void, Vector3(0, 0.12, 0.0), Vector3(0.2, 0.22, 0.22))
	# The face guard: cheek plates, an eye plate with two dark holes, then bars down to the chin.
	for side: int in [-1, 1]:
		_part(_head, _helm_iron, Vector3(side * 0.112, 0.1, 0.03), Vector3(0.02, 0.2, 0.18))
	_part(_head, _helm_iron, Vector3(0, 0.17, 0.118), Vector3(0.21, 0.06, 0.018))
	for side: int in [-1, 1]:
		_part(_head, _void, Vector3(side * 0.048, 0.168, 0.128), Vector3(0.052, 0.024, 0.004))
	_part(_head, _helm_iron, Vector3(0, 0.13, 0.124), Vector3(0.024, 0.16, 0.024))
	for x: float in [-0.075, -0.04, 0.04, 0.075]:
		_part(_head, _helm_iron, Vector3(x, 0.075, 0.12), Vector3(0.013, 0.12, 0.013))
	for y: float in [0.05, 0.1]:
		_part(_head, _helm_iron, Vector3(0, y, 0.121), Vector3(0.2, 0.012, 0.013))
	_part(_head, _helm_dark, Vector3(0, 0.012, 0.11), Vector3(0.21, 0.025, 0.04))
	_part(_head, _helm_dark, Vector3(0, 0.2, 0.12), Vector3(0.22, 0.02, 0.022))
	# The hood: crown, sides and back round the head, a peak drooping over the face guard, its
	# point fallen back, and its skirt spreading onto the shoulders.
	_part(_head, _hood, Vector3(0, 0.27, -0.02), Vector3(0.24, 0.08, 0.28))
	_part(_head, _hood, Vector3(0, 0.25, 0.15), Vector3(0.25, 0.045, 0.1), Vector3(0.45, 0, 0))
	for side: int in [-1, 1]:
		# Sides drawn in toward the crown, so the hood narrows over the head.
		_part(_head, _hood, Vector3(side * 0.14, 0.12, 0.0), Vector3(0.035, 0.34, 0.28), Vector3(0, 0, side * 0.1))
		# The hood's edge turned back either side of the face.
		_part(_head, _hood_lining, Vector3(side * 0.12, 0.13, 0.142), Vector3(0.014, 0.24, 0.012), Vector3(0, 0, side * 0.1))
	# The peak's edge frayed into uneven tongues, and a moth hole in the left side.
	for tongue: Vector3 in [Vector3(-0.085, 0.022, 0.05), Vector3(0.005, 0.014, 0.03), Vector3(0.07, 0.03, 0.04)]:
		_part(_head, _hood, Vector3(tongue.x, 0.215 - tongue.y * 0.5, 0.195), Vector3(tongue.z, tongue.y, 0.012), Vector3(0.2, 0, tongue.x))
	_part(_head, _void, Vector3(-0.16, 0.06, 0.03), Vector3(0.004, 0.03, 0.025), Vector3(0, 0, -0.1))
	_part(_head, _hood, Vector3(0, 0.12, -0.152), Vector3(0.27, 0.34, 0.035))
	# Its point, fallen back down the nape.
	_part(_head, _hood, Vector3(0, 0.24, -0.18), Vector3(0.1, 0.1, 0.14), Vector3(-0.7, 0, 0))
	_part(_head, _hood, Vector3(0, -0.02, -0.03), Vector3(0.34, 0.08, 0.3))


## Scale on the upper arms, dark sleeves below, leather bracers and bare, weathered hands.
func _build_arms() -> void:
	for side: int in [1, -1]:
		var shoulder := _pivot(_torso, Vector3(side * 0.265, 0.5, 0))
		# The cloak over the shoulder, falling over the top of the arm.
		_part(shoulder, _hood, Vector3(0, -0.02, 0), Vector3(0.16, 0.1, 0.18))
		_part(shoulder, _hood, Vector3(side * 0.07, -0.1, 0), Vector3(0.025, 0.16, 0.17))
		_part(shoulder, _scale_mail, Vector3(0, -0.13, 0), Vector3(0.11, 0.18, 0.12))
		_part(shoulder, _sleeve, Vector3(0, -0.25, 0), Vector3(0.105, 0.08, 0.115))
		var elbow := _pivot(shoulder, Vector3(0, -0.28, 0))
		_part(elbow, _sleeve, Vector3(0, -0.06, 0), Vector3(0.1, 0.13, 0.1))
		_part(elbow, _leather, Vector3(0, -0.16, 0), Vector3(0.105, 0.1, 0.105))
		_part(elbow, _helm_dark, Vector3(0, -0.16, 0.054), Vector3(0.02, 0.02, 0.006))
		var wrist := _pivot(elbow, Vector3(0, -0.22, 0))
		# Palm toward -Z (down on the table when the forearm comes forward), fingers curled.
		_part(wrist, _hands, Vector3(0, -0.045, 0), Vector3(0.085, 0.09, 0.04))
		_part(wrist, _hands, Vector3(0, -0.11, -0.012), Vector3(0.08, 0.05, 0.034))
		_part(wrist, _hands, Vector3(-side * 0.05, -0.05, -0.012), Vector3(0.025, 0.055, 0.03))
		_shoulders.append(shoulder)
		_elbows.append(elbow)
		_wrists.append(wrist)


## His sword in its scabbard, leaning against the seat at his right hand.
func _build_sword() -> void:
	var sword := _pivot(self, Vector3(-0.34, 0.0, 0.08))
	sword.rotation = Vector3(-0.08, 0.0, -0.16)
	_part(sword, _leather, Vector3(0, 0.36, 0), Vector3(0.05, 0.72, 0.026))
	_part(sword, _helm_dark, Vector3(0, 0.02, 0), Vector3(0.056, 0.04, 0.03))
	_part(sword, _helm_iron, Vector3(0, 0.735, 0), Vector3(0.17, 0.024, 0.034))
	_part(sword, _leather, Vector3(0, 0.8, 0), Vector3(0.03, 0.11, 0.03))
	_part(sword, _helm_iron, Vector3(0, 0.87, 0), Vector3(0.045, 0.04, 0.045))


## Where his eyes are, for you to look at.
func head_position() -> Vector3:
	return _head.global_position + Vector3(0, 0.15, 0)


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


func _animate() -> void:
	super()
	if not _torso:
		return
	var t := _elapsed + _phase
	_torso.scale = Vector3(1.0 + 0.012 * sin(t * 1.5), 1.0, 1.0 + 0.016 * sin(t * 1.5))
	_torso.rotation.x = _torso_pitch + 0.03 * sin(t * 0.4) + 0.22 * _reach - 0.1 * _look
	_torso.rotation.z = 0.02 * sin(t * 0.33)
	# Studying the board, eyes wandering over it.
	var study := Vector2(0.18 * sin(t * 0.37) + 0.08 * sin(t * 0.91), _study_pitch + 0.06 * sin(t * 0.6))
	var looking := study
	if _look_target:
		var seen := _torso.global_basis.inverse() * (_look_target.global_position - _head.global_position)
		var across := Vector2(seen.x, seen.z).length()
		looking = Vector2(clampf(atan2(seen.x, seen.z), -1.2, 1.2), clampf(atan2(-seen.y, across), -0.6, 0.8))
	var aim := study.lerp(looking, _look)
	_head.rotation = Vector3(aim.y + 0.35 * _nod, aim.x, 0.0)
	for side in 2:
		var shoulder := _shoulders[side]
		var rest := Quaternion(Basis.from_euler(Vector3(REST_ARM.x, 0, (0.12 if side == 0 else -0.12))))
		if side == 0 and _reach > 0.0:
			# Hang the arm straight from the shoulder toward the piece.
			var toward: Vector3 = (shoulder.get_parent() as Node3D).global_basis.inverse() * (_reach_point - shoulder.global_position)
			shoulder.quaternion = rest.slerp(Quaternion(Vector3.DOWN, toward.normalized()), _reach)
			_elbows[side].rotation.x = lerpf(REST_ARM.y, -0.12, _reach)
			# The wrist lifts so the fingers point at the piece.
			_wrists[side].rotation.x = -0.7 * _reach
		else:
			# Now and then a hand comes up to rub his chin through the cage.
			var chin := 0.0
			if side == 1:
				var into := fposmod(t + _phase * 2.0, 9.0)
				chin = (sin(into / 2.6 * PI) if into < 2.6 else 0.0) * (1.0 - _look)
			shoulder.quaternion = rest.slerp(Quaternion(Basis.from_euler(Vector3(-0.75, 0.35, -0.1))), chin)
			_elbows[side].rotation.x = lerpf(REST_ARM.y, -2.2, chin)
			_wrists[side].rotation.x = 0.0

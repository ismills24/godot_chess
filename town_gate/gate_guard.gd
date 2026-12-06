extends "res://common/scene_kit.gd"
## The guard who keeps the town gate, the sewer guard's brother in arms and built from boxes the
## same way: scale armour, a barred iron face guard, dark sleeves, leather bracers, a dagger at
## his belt and his sword leaning beside him. But no hood or cloak: a rounded iron kettle helm
## with a broad brim sits over the face guard, and over the scales he wears the town's golden
## tabard, clean and whole, edged in crimson with the town's tower on the chest.
## Seated. Local space: origin on the ground under his seat, facing +Z (the board and you).
## Every joint's boxes are merged into one mesh per material (docs/PERFORMANCE.md, section 5),
## so the whole figure is a few dozen draws however many boxes it's made of.

const REACH_SECONDS := 0.32

var _scale_mail := _paint(Color("767a7e"), 0.4, 0.72)
var _scale_shade := _paint(Color("484c50"), 0.5, 0.6)
var _helm_iron := _paint(Color("72767a"), 0.34, 0.85)
var _helm_dark := _paint(Color("3e4044"), 0.42, 0.75)
var _gorget := _paint(Color("5c6064"), 0.5, 0.45)
var _brass := _paint(Color("b08a3a"), 0.32, 0.85)
var _void := _paint(Color("050405"), 1.0)
var _tabard := _paint(Color("c08414"), 0.8)
var _tabard_shade := _paint(Color("8a5e0c"), 0.85)
var _trim := _paint(Color("7c1a16"), 0.85)
var _sleeve := _paint(Color("4a1c1a"), 0.95)
var _trousers := _paint(Color("2a2624"), 0.95)
var _leather := _paint(Color("4a2e1a"), 0.6)
var _boots := _paint(Color("1c1613"), 0.6)
var _hands := _paint(Color("9a7a68"), 0.65)

var _phase := 1.2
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
## His arms at rest: shoulder and elbow pitch (REST_ARM by default, his hands on a crate as low as
## the sewer's), and the wrist's. Set before build() for a table of another height.
var rest_arm := REST_ARM
var rest_wrist := 0.0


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


## Thighs forward along the seat, shins down to the ground, the tabard's skirt over the lap,
## hanging square off the knees with a crimson hem.
func _build_legs(hip_y: float) -> void:
	_part(_hips, _trousers, Vector3(0, 0.0, 0.0), Vector3(0.38, 0.16, 0.28))
	for side: int in [-1, 1]:
		var x := side * 0.1
		_part(_hips, _trousers, Vector3(x, -0.005, 0.21), Vector3(0.15, 0.15, 0.44))
		_part(_hips, _trousers, Vector3(x, -0.17, 0.41), Vector3(0.13, 0.3, 0.13))
		_part(_hips, _boots, Vector3(x, -hip_y + 0.17, 0.41), Vector3(0.145, 0.22, 0.15))
		_part(_hips, _boots, Vector3(x, -hip_y + 0.05, 0.46), Vector3(0.14, 0.1, 0.26))
		# Turned-down boot cuffs.
		_part(_hips, _leather, Vector3(x, -hip_y + 0.285, 0.41), Vector3(0.155, 0.035, 0.16))
	_part(_hips, _tabard, Vector3(0, 0.085, 0.2), Vector3(0.28, 0.015, 0.4))
	_part(_hips, _tabard, Vector3(0, 0.0, 0.405), Vector3(0.28, 0.16, 0.014))
	_part(_hips, _trim, Vector3(0, -0.07, 0.408), Vector3(0.284, 0.024, 0.016))
	for side: int in [-1, 1]:
		_part(_hips, _trim, Vector3(side * 0.13, 0.0, 0.409), Vector3(0.018, 0.16, 0.014))
		_part(_hips, _trim, Vector3(side * 0.13, 0.087, 0.2), Vector3(0.018, 0.015, 0.4))


## Scale armour under the golden tabard, an iron gorget at the neck, and a belt.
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
	# The tabard, front and back, joined over the shoulders, narrower than the chest so the
	# scales show either side. Edged in crimson all round.
	for face: int in [-1, 1]:
		var z := face * 0.138
		_part(_torso, _tabard, Vector3(0, 0.29, z), Vector3(0.26, 0.52, 0.014))
		for side: int in [-1, 1]:
			_part(_torso, _trim, Vector3(side * 0.122, 0.29, z + face * 0.002), Vector3(0.018, 0.52, 0.014))
		# A shallow fold down each side of the front, the cloth hanging true.
		for x: float in [-0.065, 0.065]:
			_part(_torso, _tabard_shade, Vector3(x, 0.18, z + face * 0.0075), Vector3(0.006, 0.2, 0.002))
	_part(_torso, _tabard, Vector3(0, 0.553, 0), Vector3(0.26, 0.012, 0.29))
	# The town's tower on the chest, in crimson: a body, three merlons and a dark gateway.
	var badge := 0.1475
	_part(_torso, _trim, Vector3(0, 0.36, badge), Vector3(0.09, 0.11, 0.004))
	for merlon: int in [-1, 0, 1]:
		_part(_torso, _trim, Vector3(merlon * 0.032, 0.43, badge), Vector3(0.02, 0.03, 0.004))
	_part(_torso, _void, Vector3(0, 0.33, badge + 0.002), Vector3(0.026, 0.05, 0.002))
	_part(_torso, _void, Vector3(0, 0.355, badge + 0.002), Vector3(0.014, 0.01, 0.002))
	# The belt over the tabard, a brass buckle.
	_part(_torso, _leather, Vector3(0, 0.05, 0), Vector3(0.4, 0.06, 0.3))
	_part(_torso, _brass, Vector3(0, 0.05, 0.153), Vector3(0.055, 0.048, 0.008))
	_part(_torso, _leather, Vector3(0, 0.05, 0.158), Vector3(0.03, 0.02, 0.004))
	# A dagger in its sheath, hanging at his left hip.
	_part(_torso, _leather, Vector3(0.2, -0.01, 0.12), Vector3(0.04, 0.17, 0.025), Vector3(0, 0, 0.2))
	_part(_torso, _brass, Vector3(0.18, -0.09, 0.12), Vector3(0.045, 0.02, 0.03), Vector3(0, 0, 0.2))
	_part(_torso, _helm_iron, Vector3(0.185, 0.1, 0.12), Vector3(0.07, 0.016, 0.03))
	_part(_torso, _leather, Vector3(0.183, 0.135, 0.12), Vector3(0.022, 0.05, 0.022))
	# An iron gorget round the neck, the helm's mail falling onto it.
	_part(_torso, _gorget, Vector3(0, 0.575, -0.005), Vector3(0.3, 0.06, 0.27))
	_part(_torso, _helm_dark, Vector3(0, 0.548, -0.005), Vector3(0.31, 0.012, 0.28))
	_part(_torso, _gorget, Vector3(0, 0.61, -0.005), Vector3(0.22, 0.03, 0.22))


## His head: a rounded iron kettle helm with a broad sloping brim, worn over the barred iron
## face guard. The eye plate has two dark holes and the bars run down to the chin; nothing of
## him shows inside. Mail hangs from the helm round the back of the neck.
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
	# Mail hanging round the sides and back of the neck, under the brim.
	for side: int in [-1, 1]:
		_part(_head, _scale_mail, Vector3(side * 0.118, 0.07, -0.05), Vector3(0.02, 0.2, 0.13))
	_part(_head, _scale_mail, Vector3(0, 0.08, -0.125), Vector3(0.24, 0.22, 0.02))
	for y: float in [0.02, 0.07, 0.12]:
		_part(_head, _scale_shade, Vector3(0, y, -0.1365), Vector3(0.242, 0.01, 0.004))
	# The kettle helm's skull: stepped up into a rounded dome, a ridge over the crown.
	_part(_head, _helm_iron, Vector3(0, 0.245, -0.005), Vector3(0.24, 0.07, 0.25))
	_part(_head, _helm_iron, Vector3(0, 0.295, -0.005), Vector3(0.22, 0.04, 0.23))
	_part(_head, _helm_iron, Vector3(0, 0.328, -0.005), Vector3(0.185, 0.03, 0.195))
	_part(_head, _helm_iron, Vector3(0, 0.352, -0.005), Vector3(0.135, 0.022, 0.145))
	_part(_head, _helm_iron, Vector3(0, 0.368, -0.005), Vector3(0.07, 0.014, 0.08))
	_part(_head, _helm_dark, Vector3(0, 0.31, -0.005), Vector3(0.022, 0.13, 0.252))
	# A riveted band round the skull where it meets the brim.
	_part(_head, _helm_dark, Vector3(0, 0.226, -0.005), Vector3(0.248, 0.03, 0.258))
	for k in 5:
		_part(_head, _brass, Vector3(-0.08 + k * 0.04, 0.226, 0.125), Vector3(0.013, 0.013, 0.006))
	# The brim: flat round the skull, its outer edge sloping down all round.
	_part(_head, _helm_iron, Vector3(0, 0.215, -0.005), Vector3(0.32, 0.014, 0.34))
	_part(_head, _helm_iron, Vector3(0, 0.2, 0.19), Vector3(0.36, 0.012, 0.06), Vector3(0.38, 0, 0))
	_part(_head, _helm_iron, Vector3(0, 0.2, -0.2), Vector3(0.36, 0.012, 0.06), Vector3(-0.38, 0, 0))
	for side: int in [-1, 1]:
		_part(_head, _helm_iron, Vector3(side * 0.18, 0.2, -0.005), Vector3(0.06, 0.012, 0.36), Vector3(0, 0, -side * 0.38))
	# A rolled lip along the front edge, catching the light.
	_part(_head, _helm_dark, Vector3(0, 0.187, 0.217), Vector3(0.36, 0.012, 0.012))


## Scale pauldrons and upper arms, crimson sleeves below, leather bracers and bare hands.
func _build_arms() -> void:
	for side: int in [1, -1]:
		var shoulder := _pivot(_torso, Vector3(side * 0.265, 0.5, 0))
		_part(shoulder, _scale_mail, Vector3(0, -0.005, 0), Vector3(0.135, 0.075, 0.15))
		_part(shoulder, _scale_shade, Vector3(0, -0.047, 0), Vector3(0.14, 0.012, 0.155))
		_part(shoulder, _scale_mail, Vector3(0, -0.072, 0), Vector3(0.125, 0.04, 0.135))
		_part(shoulder, _scale_shade, Vector3(0, -0.094, 0), Vector3(0.13, 0.01, 0.14))
		_part(shoulder, _scale_mail, Vector3(0, -0.15, 0), Vector3(0.11, 0.16, 0.12))
		_part(shoulder, _sleeve, Vector3(0, -0.25, 0), Vector3(0.105, 0.08, 0.115))
		var elbow := _pivot(shoulder, Vector3(0, -0.28, 0))
		_part(elbow, _sleeve, Vector3(0, -0.06, 0), Vector3(0.1, 0.13, 0.1))
		_part(elbow, _leather, Vector3(0, -0.16, 0), Vector3(0.105, 0.1, 0.105))
		_part(elbow, _brass, Vector3(0, -0.16, 0.054), Vector3(0.02, 0.02, 0.006))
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
	_part(sword, _brass, Vector3(0, 0.02, 0), Vector3(0.056, 0.04, 0.03))
	_part(sword, _brass, Vector3(0, 0.66, 0), Vector3(0.056, 0.03, 0.03))
	_part(sword, _helm_iron, Vector3(0, 0.735, 0), Vector3(0.17, 0.024, 0.034))
	_part(sword, _leather, Vector3(0, 0.8, 0), Vector3(0.03, 0.11, 0.03))
	_part(sword, _brass, Vector3(0, 0.87, 0), Vector3(0.045, 0.04, 0.045))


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
		var rest := Quaternion(Basis.from_euler(Vector3(rest_arm.x, 0, (0.12 if side == 0 else -0.12))))
		if side == 0 and _reach > 0.0:
			# Hang the arm straight from the shoulder toward the piece.
			var toward: Vector3 = (shoulder.get_parent() as Node3D).global_basis.inverse() * (_reach_point - shoulder.global_position)
			shoulder.quaternion = rest.slerp(Quaternion(Vector3.DOWN, toward.normalized()), _reach)
			_elbows[side].rotation.x = lerpf(rest_arm.y, -0.12, _reach)
			# The wrist lifts so the fingers point at the piece.
			_wrists[side].rotation.x = lerpf(rest_wrist, -0.7, _reach)
		else:
			# Now and then a hand comes up to rub his chin through the cage.
			var chin := 0.0
			if side == 1:
				var into := fposmod(t + _phase * 2.0, 9.0)
				chin = (sin(into / 2.6 * PI) if into < 2.6 else 0.0) * (1.0 - _look)
			shoulder.quaternion = rest.slerp(Quaternion(Basis.from_euler(Vector3(-0.75, 0.35, -0.1))), chin)
			_elbows[side].rotation.x = lerpf(rest_arm.y, -2.2, chin)
			_wrists[side].rotation.x = lerpf(rest_wrist, 0.0, chin)

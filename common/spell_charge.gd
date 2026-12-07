extends Control
## A small circle over each of your spell generators, filling as its next spell comes: a third
## after the first of three turns, two thirds after the second, then the spell is banked (the
## slot shows it) and the circle starts empty again. Drawn in the HUD, following the piece on
## screen every frame (moves, board inspection).

const RADIUS := 13.0
const FILL := Color(0.55, 0.9, 0.95)

var _board: Node3D
var _camera: Camera3D
## [{square, filled, interval}] from InnMatch.SpellCharges().
var _charges: Array = []
var _points: Array[Vector2] = []


func setup(board: Node3D, camera: Camera3D) -> void:
	_board = board
	_camera = camera
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_charges(charges: Array) -> void:
	_charges = charges


func _process(_delta: float) -> void:
	_points.clear()
	if _board and _camera:
		var window := get_viewport_rect().size
		var stage := _camera.get_viewport().get_visible_rect().size
		for charge: Dictionary in _charges:
			var holder: Node3D = _board.piece_at(charge["square"])
			if not holder:
				_points.append(Vector2(-1000, -1000))
				continue
			# Just above the piece's ability tag (or the piece, if it has none).
			var anchor := holder.global_position + Vector3.UP * 0.1
			for child in holder.get_children():
				if child is Label3D:
					anchor = child.global_position
			if _camera.is_position_behind(anchor):
				_points.append(Vector2(-1000, -1000))
				continue
			_points.append(_camera.unproject_position(anchor) * window / stage + Vector2(0, -34))
	queue_redraw()


func _draw() -> void:
	for i in mini(_points.size(), _charges.size()):
		var c: Vector2 = _points[i]
		var charge: Dictionary = _charges[i]
		var fraction := clampf(float(charge["filled"]) / maxf(float(charge["interval"]), 1.0), 0.0, 1.0)
		draw_circle(c, RADIUS + 2.5, Color(0.04, 0.03, 0.02, 0.85))
		draw_circle(c, RADIUS, Color(0.16, 0.2, 0.22, 0.9))
		if fraction > 0.0:
			var pie := PackedVector2Array([c])
			var steps := maxi(3, int(40 * fraction))
			for k in steps + 1:
				pie.append(c + Vector2.from_angle(-PI / 2 + TAU * fraction * k / steps) * RADIUS)
			draw_colored_polygon(pie, FILL)
		# One tick per turn, so "2 of 3" reads at a glance.
		var n: int = charge["interval"]
		for k in n:
			var dir := Vector2.from_angle(-PI / 2 + TAU * k / n)
			draw_line(c + dir * (RADIUS - 4), c + dir * RADIUS, Color(0.04, 0.03, 0.02, 0.9), 1.5, true)
		draw_arc(c, RADIUS, 0, TAU, 32, Color(0.9, 0.95, 0.95), 1.6, true)

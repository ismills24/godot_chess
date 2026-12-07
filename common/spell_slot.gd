extends Control
## Your spell slot, in the bottom-left of an encounter's HUD. An empty box means no spell is
## banked; a banked spell shows its icon (Throw Net: a net; Raise Wall: a brick wall). Click it to pick a target.

signal pressed

const SIZE := 84.0
const ROPE := Color(0.86, 0.76, 0.55)
const ROPE_DARK := Color(0.32, 0.24, 0.14)

## Id of the banked spell ("throw-net"), or "" for none.
var spell_id := "":
	set(value):
		spell_id = value
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if value != "" else CURSOR_ARROW
		queue_redraw()
## Picking a target: the box is lit.
var casting := false:
	set(value):
		casting = value
		queue_redraw()
## Usable right now (your move, nothing playing out).
var usable := true:
	set(value):
		usable = value
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if spell_id != "" and usable:
			pressed.emit()


func _draw() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.04, 0.03, 0.72)
	box.set_corner_radius_all(10)
	box.set_border_width_all(3)
	box.border_color = Color(1.0, 0.85, 0.45) if casting else Color(0.78, 0.7, 0.55, 0.85)
	draw_style_box(box, Rect2(Vector2.ZERO, size))
	if spell_id == "throw-net":
		_draw_net(size * 0.5, size.x * 0.34, 1.0 if usable else 0.45)
	elif spell_id == "raise-wall":
		_draw_wall(size * 0.5, size.x * 0.62, 1.0 if usable else 0.45)


## A short stretch of brick wall: four courses, alternate courses offset by half a brick.
func _draw_wall(center: Vector2, width: float, alpha: float) -> void:
	var brick := Color(0.66, 0.38, 0.27, alpha)
	var mortar := Color(0.2, 0.15, 0.11, alpha)
	var courses := 4
	var h := width * 0.62 / courses
	var w := width / 3.0
	var top_left := center - Vector2(width, h * courses) * 0.5
	draw_rect(Rect2(top_left - Vector2(2, 2), Vector2(width, h * courses) + Vector2(4, 4)), mortar)
	for row in courses:
		var y := top_left.y + row * h
		var x := top_left.x - (w * 0.5 if row % 2 == 1 else 0.0)
		while x < top_left.x + width:
			var x0 := maxf(x, top_left.x)
			var x1 := minf(x + w, top_left.x + width)
			draw_rect(Rect2(Vector2(x0 + 1.5, y + 1.5), Vector2(x1 - x0 - 3.0, h - 3.0)), brick)
			x += w


## A round fishing net: a diamond mesh inside a rope ring, knots where the strands cross.
func _draw_net(center: Vector2, radius: float, alpha: float) -> void:
	var rope := Color(ROPE, alpha)
	var dark := Color(ROPE_DARK, alpha)
	var step := radius * 0.42
	var knots: Array[Vector2] = []
	for direction in [Vector2(1, 1).normalized(), Vector2(1, -1).normalized()]:
		var across := Vector2(-direction.y, direction.x)
		for i in range(-3, 4):
			var offset := across * step * i
			var d := offset.length()
			if d >= radius:
				continue
			var half := sqrt(radius * radius - d * d)
			var a: Vector2 = center + offset - direction * half
			var b: Vector2 = center + offset + direction * half
			draw_line(a, b, dark, 4.0, true)
			draw_line(a, b, rope, 2.0, true)
	for i in range(-3, 4):
		for j in range(-3, 4):
			# Where strand i of one direction crosses strand j of the other.
			var p := center + Vector2(j - i, i + j) * step / sqrt(2.0)
			if p.distance_to(center) < radius - 3.0:
				knots.append(p)
	for p in knots:
		draw_circle(p, 2.6, dark)
		draw_circle(p, 1.6, rope)
	draw_arc(center, radius, 0, TAU, 40, dark, 7.0, true)
	draw_arc(center, radius, 0, TAU, 40, rope, 4.0, true)
	# Lead weights round the rim.
	for k in 8:
		var p := center + Vector2.from_angle(TAU * k / 8.0 + PI / 8.0) * radius
		draw_circle(p, 3.6, dark)
		draw_circle(p, 2.4, Color(0.55, 0.57, 0.6, alpha))

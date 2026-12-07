extends SceneTree
## Bake-time painter for the rooftop city's PS1-style texture atlas (256x256, 4x4 tiles of 64).
## Deterministic: same seed, same pixels. Run, then import, then build_rooftop_set.gd:
##   <godot> --path . --headless --script res://experiments/chimney_corner/paint_city_atlas.gd
## Tiles (column, row) are listed in CityAtlas in build_rooftop_set.gd.

const OUT := "res://experiments/chimney_corner/textures/city_atlas.png"
const T := 64
var rng := RandomNumberGenerator.new()
var image := Image.create(256, 256, false, Image.FORMAT_RGB8)

func _init() -> void:
	rng.seed = 1888
	# Row 0: facade bays, one window each (window opening x 22..41, y 12..49).
	_brick(0, 0, Color8(92, 52, 40), Color8(46, 40, 38))
	_window(0, 0, false)
	_brick(1, 0, Color8(52, 44, 42), Color8(30, 28, 30))
	_window(1, 0, false)
	_stucco(2, 0, Color8(96, 98, 100))
	_window(2, 0, false)
	_brick(3, 0, Color8(104, 74, 52), Color8(52, 46, 40))
	_window(3, 0, false)
	# Row 1: roofs, chimney brick, terracotta pots.
	_slate(0, 1, Color8(58, 64, 78))
	_slate(1, 1, Color8(48, 54, 56))
	_brick(2, 1, Color8(110, 58, 42), Color8(60, 50, 46))
	_pot(3, 1)
	# Row 2: lit windows on the same openings, stone, lead.
	_brick(0, 2, Color8(92, 52, 40), Color8(46, 40, 38))
	_window(0, 2, true)
	_stucco(1, 2, Color8(96, 98, 100))
	_window(1, 2, true, Color8(255, 150, 60))
	_stone(2, 2, Color8(112, 108, 98))
	_stone(3, 2, Color8(42, 46, 50))
	# Row 3: arched window bays (dark and lit) for the tall building, plain side wall.
	_stone(0, 3, Color8(86, 70, 60))
	_arch(0, 3, false)
	_stone(1, 3, Color8(86, 70, 60))
	_arch(1, 3, true)
	_brick(2, 3, Color8(70, 46, 40), Color8(40, 36, 36))
	_slate(3, 3, Color8(40, 44, 52))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	image.save_png(OUT)
	print("painted ", OUT)
	_coping()
	quit()

## Weathered sandstone for the parapet coping: no joints (the blocks are separate boxes),
## mottled, with soot streaks and lichen, 64 px for about a block's width.
func _coping() -> void:
	var stone := Image.create(64, 64, false, Image.FORMAT_RGB8)
	var base := Color8(150, 138, 118)
	var blotch := FastNoiseLite.new()
	blotch.seed = 7
	blotch.frequency = 0.045
	for y in 64:
		for x in 64:
			var n := blotch.get_noise_2d(x, y) * 0.5 + 0.5
			var c := base.darkened(0.38 * n)
			c = _jitter(c, 0.035)
			if blotch.get_noise_2d(x * 3.1 + 40.0, y * 3.1) > 0.48:
				c = c.lerp(Color8(112, 120, 74), 0.55)
			if rng.randf() < 0.012:
				c = c.darkened(0.35)
			stone.set_pixel(x, y, c.clamp())
	stone.save_png(OUT.get_base_dir() + "/coping.png")
	print("painted coping")

func _put(col: int, row: int, x: int, y: int, c: Color) -> void:
	image.set_pixel(col * T + posmod(x, T), row * T + posmod(y, T), c.clamp())

func _jitter(c: Color, amount: float) -> Color:
	var k := 1.0 + rng.randf_range(-amount, amount)
	return Color(c.r * k, c.g * k, c.b * k)

func _brick(col: int, row: int, base: Color, mortar: Color) -> void:
	# 8x4 px bricks in running bond; each brick one flat color, PS1-style, with a darker lower edge.
	for course in T / 4:
		var shift := 4 if course % 2 == 1 else 0
		for b in T / 8 + 1:
			var c := _jitter(base, 0.22)
			if rng.randf() < 0.08:
				c = c.darkened(0.35)
			for y in 4:
				for x in 8:
					var px := b * 8 + x - shift
					var py := course * 4 + y
					var col_px := mortar if (y == 3 or x == 7) else (c.darkened(0.12) if y == 2 else c)
					_put(col, row, px, py, col_px)

func _stucco(col: int, row: int, base: Color) -> void:
	for y in T:
		for x in T:
			var c := _jitter(base, 0.06)
			if y % 16 == 15:
				c = base.darkened(0.3)
			_put(col, row, x, y, c.darkened(float(y) / T * 0.25))

func _stone(col: int, row: int, base: Color) -> void:
	for y in T:
		for x in T:
			var c := _jitter(base, 0.07)
			if y % 16 == 15 or (x + (8 if (y / 16) % 2 else 0)) % 32 == 31:
				c = base.darkened(0.35)
			_put(col, row, x, y, c)

func _slate(col: int, row: int, base: Color) -> void:
	# Overlapping slate courses: 6px tall, 8px wide, staggered, dark shadow line under each.
	for course in T / 6 + 1:
		var shift := 4 if course % 2 == 1 else 0
		for s in T / 8 + 1:
			var c := _jitter(base, 0.16)
			for y in 6:
				for x in 8:
					var tone := c
					if y >= 4:
						tone = c.darkened(0.45)
					elif x == 0:
						tone = c.darkened(0.25)
					elif y == 0:
						tone = c.lightened(0.10)
					_put(col, row, s * 8 + x - shift, course * 6 + y, tone)

func _pot(col: int, row: int) -> void:
	for y in T:
		for x in T:
			var c := Color8(150, 78, 48).darkened(0.35 * abs(float(x % 16) - 7.5) / 7.5)
			if y % 32 < 4:
				c = c.lightened(0.15)
			_put(col, row, x, y, _jitter(c, 0.05))

func _window(col: int, row: int, lit: bool, warm := Color8(255, 182, 84)) -> void:
	# Stone lintel and sill, a four-pane sash. Dark panes reflect a little cold sky at the top.
	for x in range(19, 45):
		for y in range(8, 12):
			_put(col, row, x, y, _jitter(Color8(130, 122, 108), 0.06))
		for y in range(50, 53):
			_put(col, row, x, y, _jitter(Color8(120, 112, 100), 0.06))
	for y in range(12, 50):
		for x in range(22, 42):
			var frame := x == 22 or x == 41 or x == 31 or x == 32 or y == 12 or y == 30 or y == 31 or y == 49
			var c: Color
			if frame:
				c = Color8(40, 34, 30) if lit else Color8(26, 24, 26)
			elif lit:
				# Warm glow, brighter toward the centre, a curtain edge on one side.
				var glow: float = 1.0 - 0.35 * abs(float(y) - 30.0) / 18.0
				c = warm * glow
				if x < 25 or x > 38:
					c = warm.darkened(0.45)
			else:
				c = Color8(22, 30, 38).lerp(Color8(54, 66, 80), clampf(1.0 - (y - 12) / 14.0, 0.0, 1.0) * 0.6)
			_put(col, row, x, y, c)

func _arch(col: int, row: int, lit: bool) -> void:
	# Tall round-headed window, as on the reference's ornate building at the right.
	for y in range(6, 58):
		for x in range(16, 48):
			var dx := float(x) - 31.5
			var inside := y >= 22 or dx * dx + pow(22.0 - y, 2.0) <= 15.5 * 15.5
			var rim := y >= 20 or dx * dx + pow(22.0 - y, 2.0) <= 17.5 * 17.5
			if not rim:
				continue
			var c := Color8(140, 128, 110)
			if inside and abs(dx) < 14.5 and y < 56:
				var frame: bool = abs(dx) < 1.0 or y == 34 or y == 46
				if lit:
					c = Color8(52, 36, 24) if frame else Color8(255, 170, 72) * (1.0 - 0.3 * float(y - 6) / 50.0)
				else:
					c = Color8(24, 26, 30) if frame else Color8(26, 34, 44)
			_put(col, row, x, y, _jitter(c, 0.04))

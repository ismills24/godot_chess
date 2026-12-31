extends Label
## The run clock in a battle's HUD, top centre: time left for the whole run (it carries over from game to game and
## only runs on your turn). Reads the live time from the match (InnMatch.TimeLeftMs) every frame; turns red when
## it's nearly out, and flashes "+0:05" / "-0:05" when something gives or takes time (InnMatch.TimerChanged).
## Hidden when the run has no clock (the scenes' standalone previews).
##
##   var clock := RunClock.new()
##   clock.track(_match)
##   _hud.add_child(clock)

## Under this many ms left, the clock goes red.
const LOW_MS := 30000
const NORMAL := Color("f0d6a0")
const LOW := Color("ff6a50")
const GAIN := Color("8fe08a")

var _match: Node
var _flash: Label


func track(match: Node) -> void:
	_match = match
	_match.connect("TimerChanged", _on_timer_changed)


func _ready() -> void:
	_style(self, 34, 16)
	# The "+0:05" under the clock (a plain Label: duplicating this one would copy its script too).
	_flash = Label.new()
	_style(_flash, 24, 62)
	_flash.modulate.a = 0.0
	add_sibling.call_deferred(_flash)


static func _style(label: Label, size: int, top: int) -> void:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Georgia", "Liberation Serif", "Noto Serif", "DejaVu Serif"])
	font.font_weight = 700
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_outline_color", Color("140c08"))
	label.add_theme_constant_override("outline_size", 8)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	label.offset_left = -130
	label.offset_right = 130
	label.offset_top = top
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if not _match:
		return
	var left: int = _match.TimeLeftMs()
	visible = left >= 0
	if left < 0:
		return
	text = format(left)
	add_theme_color_override("font_color", LOW if left < LOW_MS else NORMAL)
	# A tick of pulse while it's running, so you can tell it's your time going.
	modulate.a = 1.0 if not _match.ClockRunning() else 0.85 + 0.15 * cos(Time.get_ticks_msec() * 0.00628)


## m:ss, rounded up, so it only reads 0:00 once time is really out.
static func format(ms: int) -> String:
	var seconds := int(ceil(maxi(ms, 0) / 1000.0))
	return "%d:%02d" % [seconds / 60, seconds % 60]


func _on_timer_changed(delta_ms: int, _cause: String) -> void:
	if not _flash:
		return
	_flash.text = ("+" if delta_ms > 0 else "-") + format(absi(delta_ms))
	_flash.add_theme_color_override("font_color", GAIN if delta_ms > 0 else LOW)
	var tween := create_tween()
	_flash.modulate.a = 1.0
	tween.tween_interval(1.2)
	tween.tween_property(_flash, "modulate:a", 0.0, 0.6)

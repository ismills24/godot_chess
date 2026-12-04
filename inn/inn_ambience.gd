extends Node
## The inn's room sound: two recordings layered and looped together. The fire and room bed
## plays on the Ambience bus; the crowd and its laughter plays on the Crowd bus, which feeds
## Ambience through a low-pass filter. Each layer crossfades into itself where it loops, so
## there's no seam to hear.
##
## Stages: start() fades the room in once the loading card lifts; focus() muffles and ducks
## the crowd as you lean in over the board (the fire stays close); release() brings the crowd
## back up when the game ends. The buses are shared, so they're put back when the inn leaves.

const FIRE := preload("res://inn/sounds/tavern_fire.mp3")
const CROWD := preload("res://inn/sounds/tavern_crowd.mp3")
const AMBIENCE_BUS := &"Ambience"
const CROWD_BUS := &"Crowd"
const FIRE_DB := -4.0
const CROWD_DB := -9.0
## How long each layer overlaps itself where it loops back to the start.
const SEAM := 3.0
## The crowd while you're bent over the board: muffled, and this much quieter.
const FOCUS_CUTOFF := 900.0
const FOCUS_DUCK_DB := -7.0
const OPEN_CUTOFF := 20000.0
const SILENT_DB := -60.0


## One recording, looped with a crossfade over SEAM seconds by two players taking turns.
class Layer extends Node:
	var _players: Array[AudioStreamPlayer] = []
	var _current := 0
	var _crossing := false
	var _level := 1.0
	var _length := 0.0

	func _init(stream: AudioStream, bus: StringName, level_db: float) -> void:
		_level = db_to_linear(level_db)
		_length = stream.get_length()
		for i in 2:
			var player := AudioStreamPlayer.new()
			player.stream = stream
			player.bus = bus if AudioServer.get_bus_index(bus) >= 0 else &"Master"
			player.volume_linear = 0.0
			add_child(player)
			_players.append(player)

	## Starts somewhere in the recording, so a short one doesn't open the same way each visit.
	func play(from: float) -> void:
		var player := _players[_current]
		player.volume_linear = _level
		player.play(clampf(from, 0.0, maxf(_length - SEAM * 2.0, 0.0)))

	func _process(_delta: float) -> void:
		var player := _players[_current]
		if _crossing or not player.playing:
			return
		if _length - player.get_playback_position() > SEAM:
			return
		_crossing = true
		var next := _players[1 - _current]
		next.volume_linear = 0.0
		next.play(0.0)
		var tween := create_tween().set_parallel()
		tween.tween_property(player, "volume_linear", 0.0, SEAM)
		tween.tween_property(next, "volume_linear", _level, SEAM)
		tween.chain().tween_callback(func() -> void:
			player.stop()
			_current = 1 - _current
			_crossing = false)


var _fire: Layer
var _crowd: Layer
var _ambience_bus := -1
var _crowd_bus := -1
var _filter: AudioEffectLowPassFilter
var _fade: Tween
var _crowd_tween: Tween


func _ready() -> void:
	_ambience_bus = AudioServer.get_bus_index(AMBIENCE_BUS)
	_crowd_bus = AudioServer.get_bus_index(CROWD_BUS)
	if _crowd_bus >= 0 and AudioServer.get_bus_effect_count(_crowd_bus) > 0:
		_filter = AudioServer.get_bus_effect(_crowd_bus, 0) as AudioEffectLowPassFilter
	_reset_buses()
	_fire = Layer.new(FIRE, AMBIENCE_BUS, FIRE_DB)
	_crowd = Layer.new(CROWD, CROWD_BUS, CROWD_DB)
	add_child(_fire)
	add_child(_crowd)


func _exit_tree() -> void:
	_reset_buses()


## The room fades in over `seconds`: the fire from its start, the crowd from anywhere.
func start(seconds: float = 1.5) -> void:
	_set_ambience_db(SILENT_DB)
	_fire.play(0.0)
	_crowd.play(randf() * CROWD.get_length())
	if _fade:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_method(_set_ambience_db, SILENT_DB, 0.0, seconds).set_ease(Tween.EASE_OUT)


## Leaning in over the board: the crowd goes muffled and quieter over `seconds`.
func focus(seconds: float) -> void:
	_tween_crowd(FOCUS_CUTOFF, FOCUS_DUCK_DB, seconds)


## The game's over: the room comes back.
func release(seconds: float = 1.5) -> void:
	_tween_crowd(OPEN_CUTOFF, 0.0, seconds)


func _tween_crowd(cutoff: float, volume_db: float, seconds: float) -> void:
	if _crowd_tween:
		_crowd_tween.kill()
	var from_cutoff := _filter.cutoff_hz if _filter else OPEN_CUTOFF
	var from_db := AudioServer.get_bus_volume_db(_crowd_bus) if _crowd_bus >= 0 else 0.0
	var apply := func(t: float) -> void:
		# The cutoff moves evenly in pitch, not in hertz, so the muffling sounds even.
		if _filter:
			_filter.cutoff_hz = exp(lerpf(log(from_cutoff), log(cutoff), t))
		if _crowd_bus >= 0:
			AudioServer.set_bus_volume_db(_crowd_bus, lerpf(from_db, volume_db, t))
	if seconds <= 0.0:
		apply.call(1.0)
		return
	_crowd_tween = create_tween()
	_crowd_tween.tween_method(apply, 0.0, 1.0, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _set_ambience_db(volume_db: float) -> void:
	if _ambience_bus >= 0:
		AudioServer.set_bus_volume_db(_ambience_bus, volume_db)


func _reset_buses() -> void:
	_set_ambience_db(0.0)
	if _crowd_bus >= 0:
		AudioServer.set_bus_volume_db(_crowd_bus, 0.0)
	if _filter:
		_filter.cutoff_hz = OPEN_CUTOFF

extends SceneTree
## The run lobby remembers the mode, rank and class you picked: pick Blitz / the last rank / the last class, open
## a second lobby, and it shows the same choice. Uses a scratch save path. Prints CHECK lines; exits 1 if one fails.
## Godot --path . --headless --script res://experiments/blitz/check_lobby_memory.gd

const STORE := "user://check_lobby_memory/current.json"
var _failed := false


func _init() -> void:
	call_deferred("_go")


func _check(ok: bool, what: String) -> void:
	print("CHECK %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failed = true


func _lobby() -> Node:
	var host: Node = load("res://run/Run.tscn").instantiate()
	host.StoragePath = STORE
	root.add_child(host)
	for i in 5:
		await process_frame
	return host


func _go() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE).get_base_dir())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(STORE + ".settings.cfg"))
	var first: Node = await _lobby()
	var mode := first.find_child("Mode", true, false) as OptionButton
	var rank := first.find_child("Rank", true, false) as OptionButton
	var cls := first.find_child("Class", true, false) as OptionButton
	_check(mode.selected == 0 and not rank.visible, "a fresh lobby starts on Board")
	mode.select(1)
	mode.item_selected.emit(1)
	rank.select(rank.item_count - 1)
	rank.item_selected.emit(rank.item_count - 1)
	cls.select(cls.item_count - 1)
	cls.item_selected.emit(cls.item_count - 1)
	var picked := [rank.get_item_text(rank.selected), cls.get_item_text(cls.selected)]
	first.queue_free()
	await process_frame
	var second: Node = await _lobby()
	mode = second.find_child("Mode", true, false) as OptionButton
	rank = second.find_child("Rank", true, false) as OptionButton
	cls = second.find_child("Class", true, false) as OptionButton
	_check(mode.selected == 1 and rank.visible and cls.visible, "the next lobby opens on Blitz")
	_check(rank.get_item_text(rank.selected) == picked[0], "it remembers the rank %s" % picked[0])
	_check(cls.get_item_text(cls.selected) == picked[1], "it remembers the class %s" % picked[1])
	mode.select(0)
	mode.item_selected.emit(0)
	second.queue_free()
	await process_frame
	var third: Node = await _lobby()
	_check((third.find_child("Mode", true, false) as OptionButton).selected == 0, "switching back to Board is remembered")
	quit(1 if _failed else 0)

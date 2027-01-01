extends SceneTree
## Drives a Protagonist Blitz run through the real UI and saves stills: the army draft page, the ladder after
## picking, the first fight after uncorking a Pawn in a Bottle from the HUD, and (optional 4th) the map after conceding,
## then presses Play again. Prints CHECK lines; exits 1 if one
## fails. Run (not headless):
## Godot --path . --resolution 1600x900 --script res://experiments/blitz/check_classes.gd -- <draft.png> <ladder.png> <fight.png> [conceded.png] --run-blitz=novice --run-seed=7 --run-class=protagonist

var _failed := false


func _init() -> void:
	call_deferred("_go")


func _check(ok: bool, what: String) -> void:
	print("CHECK %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failed = true


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _encounter(node: Node) -> Node:
	if node.get("_match") != null and node.get("_playing") != null:
		return node
	for child in node.get_children():
		var found := _encounter(child)
		if found:
			return found
	return null


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a: String) -> bool: return not a.begins_with("--"))
	root.size = Vector2i(1600, 900)
	var host: Node = load("res://run/Run.tscn").instantiate()
	root.add_child(host)
	await _frames(20)
	var offers := []
	for i in 5:
		var b := host.find_child("Offer_%d" % i, true, false)
		if b:
			offers.append(b)
	_check(offers.size() == 3, "the run opens on the draft with 3 offers (%d)" % offers.size())
	for b in offers:
		print("  offer: ", (b as Button).tooltip_text)
	await _shot(args[0])
	if offers.is_empty():
		quit(1)
		return
	(offers[0] as Button).pressed.emit()
	await _frames(10)
	await _shot(args[1])
	var next := host.find_child("Stop_2", true, false) as Button
	_check(next != null and not next.disabled, "the first fight is the next stop")
	next.pressed.emit()
	var enc: Node = null
	for i in 3000:
		await process_frame
		enc = _encounter(root)
		if enc and enc.get("_playing") and enc._match.IsPlayerTurn():
			break
	_check(enc != null and enc.get("_playing"), "the first fight starts")
	if enc == null or not enc.get("_playing"):
		quit(1)
		return
	var m: Node = enc._match
	var width: int = m.Width
	var targets: Array = Array(m.ConsumableTargets(0))
	_check(targets.size() > 0, "the bottle card offers %d squares" % targets.size())
	var target := -1
	for t: int in targets:
		if t / width == 2:
			target = t
			break
	_check(not m.CanUndo(), "nothing to undo at the start")
	enc._on_consumable_pressed(0)
	_check(enc._reach.size() == targets.size(), "clicking the card highlights the targets")
	enc._click(target)
	for i in 600:
		await process_frame
		if m.IsPlayerTurn() and not m.Busy:
			break
	await _frames(30)
	_check(m.IsMine(target), "a white pawn stands on the chosen square")
	_check(Array(m.Targets(target)).is_empty(), "the new pawn can't move this turn")
	_check(Array(m.ConsumableTargets(0)).is_empty(), "the bottle is spent")
	_check(m.IsPlayerTurn(), "it's still your move")
	_check(not m.CanUndo(), "undo can't take the bottle back")
	await _shot(args[2])
	# Conceding in Blitz ends the run: the map must say so and offer a way on, not sit there unclickable.
	m.Leave()
	var result: Label = null
	for i in 600:
		await process_frame
		result = host.find_child("Result", true, false) as Label
		if result:
			break
	_check(result != null and result.text.contains("lost"), "after conceding, the map opens its menu saying the run is lost")
	_check(host.find_child("LadderMenu", true, false) != null, "the end-of-run menu offers New run and the main menu")
	if args.size() > 3:
		await _frames(5)
		await _shot(args[3])
	# Play again starts a fresh run in the same mode, rank and class: a Protagonist opens on the draft again.
	var again := host.find_child("PlayAgain", true, false) as Button
	_check(again != null, "the end-of-run menu offers Play again")
	if again:
		again.pressed.emit()
		await _frames(10)
		var offer := host.find_child("Offer_0", true, false) as Button
		_check(offer != null, "Play again starts a new Protagonist Blitz run on the army draft")
		if offer:
			offer.pressed.emit()
			await _frames(10)
			var rank := host.find_child("Rank", true, false) as Label
			_check(rank != null and rank.text == "Novice", "the new run keeps the rank (%s)" % (rank.text if rank else "none"))
			_check(host.find_child("Result", true, false) == null, "the new run is still going")
	quit(1 if _failed else 0)

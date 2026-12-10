extends SceneTree
## Checks the Armored look on chess_set.gd: two pawns built armored, then one loses the badge
## (its armour breaks) and must come back in its normal finish, with the break beat run through.
## Run: Godot --headless --path . --script res://experiments/armor/check_armour_break.gd


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var board: Node3D = load("res://inn/chess_set.gd").new()
	root.add_child(board)
	board.build("8/8/8/8/8/8/8/8")
	var armor := [{"id": "armored", "code": "Ar", "color": Color.WHITE}]
	board.show_pieces([{"id": 1, "square": 9, "symbol": "p", "badges": armor},
		{"id": 2, "square": 10, "symbol": "P", "badges": armor}], false)
	var ok := _armored(board, 9) and _armored(board, 10)
	var boxes := _boxes(board)
	board.show_pieces([{"id": 1, "square": 9, "symbol": "p", "badges": []},
		{"id": 2, "square": 10, "symbol": "P", "badges": armor}], true)
	await process_frame
	var flying := _boxes(board) - boxes
	await create_timer(1.5).timeout
	ok = ok and not _armored(board, 9) and _armored(board, 10)
	# The plates flew off and have cleared away again.
	ok = ok and flying > 0 and _boxes(board) == boxes
	print("plates flew: %d, left: %d" % [flying, _boxes(board) - boxes])
	print("ARMOUR CHECK ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _armored(board: Node3D, square: int) -> bool:
	var holder: Node3D = board.piece_at(square)
	var model: Node = holder.get_child(0)
	return holder.get_meta("armored", false) and model.get("armored") and model.finish_index() >= 3


func _boxes(board: Node3D) -> int:
	return board.get_children().filter(func(n: Node) -> bool: return n is MeshInstance3D and n.mesh is BoxMesh).size()

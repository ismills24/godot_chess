extends Node3D
## The Armored look up close: the same HD pawn, normal and forged (wood_hd_piece.gd's `armored`),
## for both sides, under a warm forge key and a cool fill. Left to right: maple, steel (light
## side armored), blackened iron (dark side armored), walnut.
## Still: Godot --path . --resolution 1600x900 --script res://tools/demos/capture_scene.gd --
##   res://experiments/armor/ArmoredPawnPreview.tscn <out.png> 30

const HdPiece = preload("res://assets/pieces/wood_hd/wood_hd_piece.gd")
## [dark side, armored, caption]
const LINEUP = [[false, false, "light"], [false, true, "light, Armored"], [true, true, "dark, Armored"], [true, false, "dark"]]


func _ready() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("1c1714")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("6c6470")
	environment.environment.ambient_light_energy = 0.5
	add_child(environment)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, 30, 0)
	fill.light_color = Color("c8d4ff")
	fill.light_energy = 0.45
	add_child(fill)
	var forge := OmniLight3D.new()
	forge.position = Vector3(-3.0, 2.2, 2.4)
	forge.light_color = Color("ff9a4a")
	forge.light_energy = 2.4
	forge.omni_range = 12.0
	forge.shadow_enabled = true
	add_child(forge)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(14, 10)
	floor_mesh.mesh = plane
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("3a3230")
	floor_mesh.material_override = stone
	add_child(floor_mesh)
	for i in LINEUP.size():
		var piece := HdPiece.new()
		piece.piece_kind = "pawn"
		piece.dark_wood = LINEUP[i][0]
		piece.armored = LINEUP[i][1]
		piece.position = Vector3((i - 1.5) * 1.55, 0, 0)
		piece.rotation.y = -0.4
		add_child(piece)
		var caption := Label3D.new()
		caption.text = LINEUP[i][2]
		caption.font_size = 32
		caption.pixel_size = 0.004
		caption.outline_size = 10
		caption.position = Vector3((i - 1.5) * 1.55, 0.02, 0.75)
		caption.rotation_degrees = Vector3(-70, 0, 0)
		add_child(caption)
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(0, 2.0, 4.6)
	camera.look_at(Vector3(0, 0.65, 0))
	camera.fov = 40
	camera.current = true

extends "res://common/encounter.gd"
## Presentation only. The shared encounter owns commands, undo, clock and inspection.
## Fixed seated camera: inspection rotates the board, never the distant environment.
##
## One honest camera for everything, play set and city alike: a raised seat looking down about
## 26 degrees through a wide lens (scene FOV 60), so the board reads at a playable angle and the
## skyline still sits in the top of the frame. build_rooftop_set.gd bakes its camera-facing faces
## for this eye, so keep SEAT in step with its CAMERA constant.
const SEAT := [Vector3(0, 0.66, 0.80), Vector3(0, 0.084, -0.14)]
## The play set (parapet, board, chimney, lantern and its lights) stands this much nearer the
## seat than authored, for a steeper look at the board; the seat tilts ~5.5 degrees further
## down to keep the board's front edge in frame. build_rooftop_set.gd's LIP_Z matches.
const LIP := Vector3(0, 0, 0.08)
const LIP_NODES := ["Chimney", "Lantern", "LanternFill", "BoardFill"]
## The painted sky plate, its plumes and the fog banks were composed for this view. They stay
## put in the world (as everything 20-260 m out would) rather than following the seat's tilt.
const BACKDROP_VIEW := [Vector3(0, 0.66, 0.80), Vector3(0, 0.20, -0.14)]
var _view: Transform3D

var _mist_materials: Array[ShaderMaterial] = []
var _elapsed := 0.0
var _sharp_mask: Node
var _lantern_light: OmniLight3D
var _lantern_glow: Array[StandardMaterial3D] = []
var _flame: ShaderMaterial
var _halo: ShaderMaterial
## One noise field drives every flame and window here, sampled at well-separated offsets.
var _noise := FastNoiseLite.new()
var _windows: ShaderMaterial
## The hero roofs' big windows: [material, firelight?]. Left is a hearth, middle a gas lamp.
var _roof_windows: Array = []
## Where the wick sits inside the globe; the light, flame card and halo hang off it.
const WICK := Vector3(-0.47, 0.118, -0.035) + LIP
## The globe and its wire guard reach ~6.5 cm out from the wick axis; seen from 30° above, cards
## must sit this far along the view axis to clear them.
const GLASS_REACH := 0.095
var _glass: ShaderMaterial
## The painted sky and far skyline sit beyond the 3D city and its fog.
const PLATE_DEPTH := 260.0
## Fog banks lying between the roof rows: view distance, angle below the horizon, phase.
const BANKS := [["Haze", 26.0, 20.0, 0.0], ["NearHaze", 58.0, 14.5, 4.0], ["FarHaze", 115.0, 11.2, 8.5]]

func _board_ready() -> void:
	_sharp_mask = preload("res://common/gameplay_silhouette.gd").new()
	add_child(_sharp_mask)
	_sharp_mask.setup(_board, _camera, _stage, $Display.material)
# Anchors are measured in the clean city plate's UVs, not window pixels.
const PLUMES := [
	["PlumeA", Vector2(0.070, 0.056), Vector2(0.20, 0.26)],
	["PlumeB", Vector2(0.347, 0.107), Vector2(0.17, 0.25)],
	["PlumeC", Vector2(0.498, 0.193), Vector2(0.13, 0.20)],
	["PlumeD", Vector2(0.939, 0.152), Vector2(0.17, 0.25)],
]

func _build_encounter() -> void:
	super._build_encounter()
	_board.scale = Vector3.ONE * 1.18
	_board.position += LIP
	for node in LIP_NODES:
		(get_node("Stage/World/" + node) as Node3D).position += LIP
	# Material tuning stays in presentation; preserve the generated maps and mesh.
	for mesh in $Stage/World/Lantern.find_children("*", "MeshInstance3D"):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface).duplicate() as StandardMaterial3D
			material.metallic = 0.32
			material.roughness = 0.72
			material.emission_energy_multiplier = 0.42
			mesh.set_surface_override_material(surface, material)
			_lantern_glow.append(material)
	_lantern_light = $Stage/World/LanternFill
	for mesh in $Stage/World/Chimney.find_children("*", "MeshInstance3D"):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface).duplicate() as StandardMaterial3D
			material.metallic = 0.0
			material.roughness = 0.95
			material.albedo_color = Color(0.78, 0.68, 0.59)
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			mesh.set_surface_override_material(surface, material)
	_camera.transform = _shot(SEAT[0], SEAT[1])
	_view = _shot(BACKDROP_VIEW[0], BACKDROP_VIEW[1])
	# This neighboring roof cannot cast onto our play ledge; keep it out of shadow passes.
	for mesh in ($Stage/World/LeftRoof.find_children("*", "MeshInstance3D") + $Stage/World/MiddleRoof.find_children("*", "MeshInstance3D")):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Both sit 17-26 m out in fog under the scenery pixel grid: a coarser LOD is invisible.
		mesh.lod_bias = 0.6 if $Stage/World/LeftRoof.is_ancestor_of(mesh) else 0.35
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface).duplicate() as StandardMaterial3D
			material.metallic = 0.0
			material.roughness = 0.95
			material.albedo_color = Color(0.62, 0.68, 0.72)
			material.emission_energy_multiplier = 1.0
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
			mesh.set_surface_override_material(surface, material)
			_roof_windows.append([material, $Stage/World/LeftRoof.is_ancestor_of(mesh)])
	# Real-scale exhaust on the hero roofs' stacks (they were authored at 1/8 scale).
	_add_roof_plume(Vector3(-0.56, -0.14, -16.56), Vector2(5.2, 6.8), 1.3)
	_add_roof_plume(Vector3(9.6, -6.54, -25.76), Vector2(4.8, 6.8), 5.7)
	_add_bank("FarHaze")
	_add_lantern_halo()
	_add_flame()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = 1888
	var city := $Stage/World/RoofStructure/City as MeshInstance3D
	_windows = city.mesh.surface_get_material(1) as ShaderMaterial
	get_viewport().size_changed.connect(_fit_backdrop.call_deferred)
	_fit_backdrop.call_deferred()
	for path in ["Stage/World/Haze", "Stage/World/NearHaze", "Stage/World/FarHaze", "Stage/World/PlumeA", "Stage/World/PlumeB", "Stage/World/PlumeC", "Stage/World/PlumeD", "Stage/World/LanternHalo", "Stage/World/LanternGlass", "Stage/World/LanternFlame", "Stage/World/RoofStructure/LampHalos"]:
		var sheet := get_node(path) as MeshInstance3D
		_mist_materials.append(sheet.material_override as ShaderMaterial)
	for material in _mist_materials:
		for sheet in $Stage/World.find_children("*", "MeshInstance3D", true, false):
			if (sheet as MeshInstance3D).material_override == material:
				sheet.add_to_group(BoardInspect.SELF_DIMMING)

func _fit_backdrop() -> void:
	# The backdrop follows the *authored fixed camera*, not board inspection.
	# Overscan covers every window aspect supported by the shared FOV framing.
	var size := Vector2(_stage.size)
	for spec in [["City", PLATE_DEPTH]]:
		var depth: float = spec[1]
		var height := 2.0 * depth * tan(deg_to_rad(_camera.fov * 0.5)) * 1.04
		var layer := $Stage/World.get_node(spec[0]) as MeshInstance3D
		layer.transform = _view * Transform3D(Basis.IDENTITY, Vector3(0, 0, -depth))
		# Cover, rather than stretch: portrait crops the sides of the artwork.
		var cover := maxf(height / 6.75, height * size.x / size.y / 12.0)
		layer.scale = Vector3(cover, cover, 1)
	var city := $Stage/World.get_node("City") as MeshInstance3D
	for spec in PLUMES:
		var plume := $Stage/World.get_node(spec[0]) as MeshInstance3D
		var anchor: Vector2 = spec[1]
		var extent: Vector2 = spec[2]
		var dimensions := Vector2(12, 6.75) * extent
		var center := Vector3((anchor.x - 0.5) * 12.0 + dimensions.x * 0.35,
			(0.5 - anchor.y) * 6.75 + dimensions.y * 0.48, 0)
		# Same view ray as the stack, slightly closer than the city card.
		var depth_ratio := 0.96
		var target := city.transform * center
		plume.transform = Transform3D(_view.basis, _view.origin + (target - _view.origin) * depth_ratio)
		plume.scale = Vector3(dimensions.x, dimensions.y, 1) * city.scale.x * depth_ratio
	# Banks face the camera and lie level with the horizon, so they read as fog between rows.
	var level := Basis(Vector3.UP, _view.basis.get_euler().y)
	for spec in BANKS:
		var bank := $Stage/World.get_node(spec[0]) as MeshInstance3D
		var reach: float = spec[1]
		var drop: float = reach * tan(deg_to_rad(spec[2]))
		bank.transform = Transform3D(level.scaled(Vector3(reach * 0.26, reach * 0.11, 1.0)),
			_view.origin + level * Vector3(0, -drop, -reach))

func _set_zoom(zoom: float) -> void:
	super._set_zoom(zoom)
	_fit_backdrop()

func _process(delta: float) -> void:
	_elapsed += delta
	var fade := 1.0 - 0.94 * (_inspect.dim_amount() if _inspect else 0.0)
	for material in _mist_materials:
		material.set_shader_parameter("elapsed", _elapsed)
		material.set_shader_parameter("fade", fade)
	_windows.set_shader_parameter("elapsed", _elapsed)
	_flicker_flame()
	_play_roof_windows()

## Oil flame, presentation only. A flame doesn't pulse on a beat: it breathes slowly, flutters a
## little all the time, and when a draught finds the globe it shrinks, leans and gutters, going
## redder as it dims. Light, glass, halo and the flame card all follow the same value.
func _flicker_flame() -> void:
	var t := _elapsed
	var draught := smoothstep(0.35, 0.85, _noise.get_noise_1d(t * 0.12 + 200.0))
	var flame := 1.0 + 0.05 * _noise.get_noise_1d(t * 0.35)
	flame += (0.025 * _noise.get_noise_1d(t * 2.6 + 50.0) + 0.012 * _noise.get_noise_1d(t * 5.5 + 90.0)) * (1.0 + 1.5 * draught)
	flame -= draught * (0.24 + 0.08 * _noise.get_noise_1d(t * 3.0 + 300.0))
	var warmth := clampf((flame - 0.70) / 0.35, 0.0, 1.0)
	_lantern_light.light_energy = 0.75 * flame * flame
	_lantern_light.light_color = Color(1.0, 0.46, 0.17).lerp(Color(1.0, 0.62, 0.32), warmth)
	# A few millimetres of sway: the falloff on the brick and the board moves with the flame.
	var lean := 0.10 * _noise.get_noise_1d(t * 0.25 + 500.0) + draught * 0.35 * _noise.get_noise_1d(t * 1.2 + 600.0)
	_lantern_light.position = WICK + Vector3(0, 0.03, 0) + _camera.basis.x * lean * 0.02
	for material in _lantern_glow:
		material.emission_energy_multiplier = 0.42 * flame
	_halo.set_shader_parameter("intensity", flame * flame)
	_glass.set_shader_parameter("intensity", flame)
	_flame.set_shader_parameter("intensity", flame)
	_flame.set_shader_parameter("lean", lean)

## The two big windows next door: a hearth flickering in the left dormer, a gas lamp swelling
## in the middle one, with someone passing in front of it now and then.
func _play_roof_windows() -> void:
	var t := _elapsed
	var hearth := 0.88 + 0.08 * _noise.get_noise_1d(t * 0.45 + 700.0) + 0.03 * _noise.get_noise_1d(t * 1.4 + 750.0)
	var passing := fmod(t + 20.0, 75.0)
	var gas := 0.98 + 0.02 * _noise.get_noise_1d(t * 0.15 + 800.0)
	gas *= 1.0 - 0.35 * smoothstep(0.0, 1.2, passing) * (1.0 - smoothstep(2.6, 4.0, passing))
	for entry in _roof_windows:
		(entry[0] as StandardMaterial3D).emission_energy_multiplier = hearth if entry[1] else gas





## A soft warm glow around the globe: the PS1-era stand-in for bloom, a camera-facing sprite.
func _add_lantern_halo() -> void:
	var halo := MeshInstance3D.new()
	halo.name = "LanternHalo"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	halo.mesh = quad
	var material := ($Stage/World/Haze.material_override as ShaderMaterial).duplicate() as ShaderMaterial
	material.set_shader_parameter("halo", true)
	material.set_shader_parameter("opacity", 0.30)
	material.set_shader_parameter("mist_color", Color(1.0, 0.62, 0.30))
	halo.material_override = material
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	$Stage/World.add_child(halo)
	halo.basis = _camera.basis
	# Just in front of the globe, so it lies over the glass rather than behind it.
	halo.position = WICK + Vector3(0, 0.035, 0) + _toward_eye() * 0.12
	_halo = material
	# The glass lit from within: warm, brightest around the flame, laid over the globe's face.
	var glass := MeshInstance3D.new()
	glass.name = "LanternGlass"
	var pane := QuadMesh.new()
	pane.size = Vector2(0.21, 0.23)
	glass.mesh = pane
	_glass = material.duplicate() as ShaderMaterial
	_glass.set_shader_parameter("opacity", 0.90)
	_glass.set_shader_parameter("mist_color", Color(1.0, 0.64, 0.30))
	glass.material_override = _glass
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	$Stage/World.add_child(glass)
	glass.basis = _camera.basis
	glass.position = WICK + Vector3(0, 0.040, 0) + _toward_eye() * GLASS_REACH

## Cards over the globe slide along the eye's ray to the wick, so they stay on the wick on screen.
func _toward_eye() -> Vector3:
	return (_camera.position - WICK).normalized()

## The flame itself, seen through the glass: a small card standing upright on the wick,
## drawn just in front of the globe's near wall (the glass is opaque) and behind its wire guard.
func _add_flame() -> void:
	var card := MeshInstance3D.new()
	card.name = "LanternFlame"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.042, 0.062)
	card.mesh = quad
	_flame = ($Stage/World/Haze.material_override as ShaderMaterial).duplicate() as ShaderMaterial
	_flame.set_shader_parameter("flame", true)
	_flame.set_shader_parameter("opacity", 1.0)
	# Over the glass glow (their centres are too close for depth sorting to settle it).
	_flame.render_priority = 1
	card.material_override = _flame
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	$Stage/World.add_child(card)
	# A flame rises along world vertical, so it turns to face the eye about the vertical axis
	# only: seen from above and off-centre, it then leans on screen exactly as the lantern does.
	# Built standing on the wick, then scaled toward the eye until it clears the glass: every
	# point keeps its place on screen, so it reads as the true flame inside the globe.
	var eye := _camera.position
	var flat := Vector3(eye.x - WICK.x, 0, eye.z - WICK.z).normalized()
	var shrink := 1.0 - (GLASS_REACH + 0.006) / eye.distance_to(WICK)
	card.basis = Basis(Vector3.UP.cross(flat), Vector3.UP, flat).scaled(Vector3.ONE * shrink)
	# The card's foot (8% up) on the wick.
	card.position = eye + (WICK + Vector3.UP * quad.size.y * 0.42 - eye) * shrink

func _add_bank(node_name: String) -> void:
	var bank := MeshInstance3D.new()
	bank.name = node_name
	bank.mesh = ($Stage/World/Haze as MeshInstance3D).mesh
	var material := ($Stage/World/Haze.material_override as ShaderMaterial).duplicate() as ShaderMaterial
	bank.material_override = material
	bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	$Stage/World.add_child(bank)
	for spec in BANKS:
		if spec[0] == node_name:
			material.set_shader_parameter("phase", spec[3])

func _add_roof_plume(origin: Vector3, size: Vector2, phase: float) -> void:
	var plume := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	plume.mesh = quad
	var material := ($Stage/World/PlumeA.material_override as ShaderMaterial).duplicate() as ShaderMaterial
	material.set_shader_parameter("phase", phase)
	material.set_shader_parameter("opacity", 0.42)
	plume.material_override = material
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	$Stage/World.add_child(plume)
	plume.basis = _view.basis
	plume.position = origin + _view.basis * Vector3(size.x * 0.35, size.y * 0.48, 0)
	_mist_materials.append(material)





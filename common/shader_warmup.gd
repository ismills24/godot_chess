extends RefCounted
## Compiles a scene's shaders before it's shown, a few at a time, so it never hitches later.
##
## The Compatibility (OpenGL) renderer compiles each shader variant the first time something
## using it is drawn, and it does so on the spot: the frame stalls until it's done. A scene full
## of materials and lights (the inn takes over 30 s on an RX 7900 XT, and again every launch:
## Godot's GL shader cache doesn't spare it) would otherwise stall frame after frame as
## each new thing comes into view: through an intro, then again when the play view starts.
##
## `warm` hides every visible mesh under `root`, then shows them back a few new materials per
## frame, so each frame compiles only a little and the window keeps responding (and a progress
## bar can move). Cover the screen while it runs. Lights stay on throughout, since which lights
## reach a mesh picks its variants.
##
## Use: await ShaderWarmup.warm(stage, func(done: float) -> void: bar.value = done)

## New materials let in per frame.
const MATERIALS_PER_FRAME := 6
## Measurement only (experiments/inn_load): camera transforms the scene is ever seen from. When
## set, meshes outside all of them are hidden for good before warming, to time what they cost.
static var measure_views: Array[Transform3D] = []
static var measure_hidden := 0


static func _hide_unseen(root: Node) -> void:
	var camera := root.get_viewport().get_camera_3d()
	var shot := camera.transform
	var fov := camera.fov
	# A little wider than the real shots, for the eyes following him as he moves.
	camera.fov = minf(fov * 1.3, 120.0)
	var frustums := []
	for view in measure_views + [shot]:
		camera.transform = view
		frustums.append(camera.get_frustum())
	camera.transform = shot
	camera.fov = fov
	for found in root.find_children("*", "GeometryInstance3D", true, false):
		var mesh := found as GeometryInstance3D
		if not mesh.is_visible_in_tree():
			continue
		var box := mesh.global_transform * mesh.get_aabb()
		var seen := false
		for planes: Array[Plane] in frustums:
			if _box_in(box, planes):
				seen = true
				break
		if not seen:
			mesh.visible = false
			measure_hidden += 1


static func _box_in(box: AABB, planes: Array[Plane]) -> bool:
	for plane in planes:
		var outside := true
		for corner in 8:
			if not plane.is_point_over(box.get_endpoint(corner)):
				outside = false
				break
		if outside:
			return false
	return true


## Shows `root`'s meshes back a few new materials per frame, calling `progress` with 0..1 as it
## goes. Returns (await it) once every mesh is back and has been drawn.
static func warm(root: Node, progress := Callable()) -> void:
	var tree := root.get_tree()
	if not measure_views.is_empty():
		_hide_unseen(root)
	# No frame cap while it runs: the frames between compiles needn't wait on the clock.
	var cap := Engine.max_fps
	Engine.max_fps = 0
	var hidden: Array[GeometryInstance3D] = []
	for found in root.find_children("*", "GeometryInstance3D", true, false):
		var mesh := found as GeometryInstance3D
		if mesh.visible:
			mesh.visible = false
			hidden.append(mesh)
	# Meshes grouped by the materials they need; a group goes back once all of them are let in.
	var seen := {}
	var waiting := hidden.duplicate()
	var total := maxi(waiting.size(), 1)
	while not waiting.is_empty():
		var let_in := 0
		var still: Array[GeometryInstance3D] = []
		for mesh in waiting:
			if not is_instance_valid(mesh):
				continue
			var keys := _materials_of(mesh)
			var fresh := keys.filter(func(key: Variant) -> bool: return not seen.has(key))
			if fresh.size() + let_in > MATERIALS_PER_FRAME and let_in > 0:
				still.append(mesh)
				continue
			for key: Variant in fresh:
				seen[key] = true
			let_in += fresh.size()
			mesh.visible = true
		waiting = still
		if progress.is_valid():
			progress.call(1.0 - float(waiting.size()) / total)
		await tree.process_frame
	await RenderingServer.frame_post_draw
	Engine.max_fps = cap


## What decides a mesh's shaders: its materials (or its class, for meshes with none of their own).
static func _materials_of(mesh: GeometryInstance3D) -> Array:
	if mesh.material_override:
		return [mesh.material_override]
	var keys := []
	var surfaces: Mesh = null
	if mesh is MeshInstance3D:
		var instance := mesh as MeshInstance3D
		if instance.mesh:
			for surface in instance.mesh.get_surface_count():
				var material := instance.get_active_material(surface)
				if material:
					keys.append(material)
	elif mesh is MultiMeshInstance3D:
		var multimesh := (mesh as MultiMeshInstance3D).multimesh
		surfaces = multimesh.mesh if multimesh else null
	if surfaces:
		for surface in surfaces.get_surface_count():
			var material := surfaces.surface_get_material(surface)
			if material:
				keys.append(material)
	if keys.is_empty():
		keys.append(mesh.get_class())
	return keys

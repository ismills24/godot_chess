extends RefCounted
## Compiles a scene's shaders before it's shown, a few at a time, so it never hitches later.
##
## The Compatibility (OpenGL) renderer compiles each shader variant the first time something
## using it is drawn, and it does so on the spot: the frame stalls until it's done. A scene full
## of materials and lights (the inn takes over 30 s on an RX 7900 XT, and again every launch:
## Godot's GL shader cache doesn't spare it) would otherwise stall frame after frame as
## each new thing comes into view: through an intro, then again when the play view starts.
##
## `warm` hides every visible mesh under `root`, then shows them back group by group. A group is
## every mesh that compiles the same variants: the same shaders under the same lights (which
## lights reach a mesh picks its variants, so lights stay on throughout). Many materials share a
## shader, so there are far fewer groups than materials. Each frame lets in as many new groups as
## the last frame's time allows (docs/PERFORMANCE.md, section 4): with the shaders already
## compiled or cached, a scene comes back in a few frames; when they really compile, the window
## keeps responding and a progress bar can move. Cover the screen while it runs.
##
## Use: await ShaderWarmup.warm(stage, func(done: float) -> void: bar.value = done)

## A frame slower than this lets in fewer new groups next time; one under half of it, more.
const FRAME_BUDGET_MSEC := 30
## New groups let in on the first frame.
const FIRST_GROUPS := 4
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


## Shows `root`'s meshes back group by group, calling `progress` with 0..1 as it goes. Returns
## (await it) once every mesh is back and has been drawn.
static func warm(root: Node, progress := Callable()) -> void:
	var tree := root.get_tree()
	if not measure_views.is_empty():
		_hide_unseen(root)
	# No frame cap while it runs: the frames between compiles needn't wait on the clock.
	var cap := Engine.max_fps
	Engine.max_fps = 0
	var lights: Array[Light3D] = []
	for found in root.find_children("*", "Light3D", true, false):
		if (found as Light3D).is_visible_in_tree():
			lights.append(found)
	var groups := {}
	var total := 0
	var shader_keys := {}
	for found in root.find_children("*", "GeometryInstance3D", true, false):
		var mesh := found as GeometryInstance3D
		if mesh.visible:
			mesh.visible = false
			var key := _signature(mesh, lights, shader_keys)
			if not groups.has(key):
				groups[key] = []
			groups[key].append(mesh)
			total += 1
	var waiting: Array = groups.values()
	var shown := 0
	var per_frame := FIRST_GROUPS
	var last := Time.get_ticks_msec()
	while not waiting.is_empty():
		for group: Array in waiting.slice(0, per_frame):
			for mesh: Variant in group:
				if is_instance_valid(mesh):
					(mesh as GeometryInstance3D).visible = true
			shown += group.size()
		waiting = waiting.slice(per_frame)
		if progress.is_valid():
			progress.call(float(shown) / maxi(total, 1))
		await tree.process_frame
		var took := Time.get_ticks_msec() - last
		last = Time.get_ticks_msec()
		if took > FRAME_BUDGET_MSEC:
			per_frame = maxi(per_frame >> 1, 1)
		elif took * 2 < FRAME_BUDGET_MSEC:
			per_frame *= 2
	await RenderingServer.frame_post_draw
	Engine.max_fps = cap


## What picks a mesh's shader variants: the shaders of its materials, whether it is instanced
## or casts a shadow, and how many lights of each kind reach it (and which of those cast shadows).
static func _signature(mesh: GeometryInstance3D, lights: Array[Light3D], shader_keys: Dictionary) -> String:
	var key := "%s|%d|%d|" % [mesh.get_class(), int(mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF), int(mesh.transparency > 0.0)]
	for material: Variant in _materials_of(mesh) + [mesh.material_overlay]:
		while material is Material:
			if not shader_keys.has(material):
				shader_keys[material] = _shader_key(material)
			key += shader_keys[material] + ";"
			material = (material as Material).next_pass
	var box := mesh.global_transform * mesh.get_aabb()
	var counts := {}
	for light in lights:
		if not (light.light_cull_mask & mesh.layers):
			continue
		if light is OmniLight3D or light is SpotLight3D:
			var reach := (light as OmniLight3D).omni_range if light is OmniLight3D else (light as SpotLight3D).spot_range
			var nearest := light.global_position.clamp(box.position, box.end)
			if nearest.distance_to(light.global_position) > reach:
				continue
		var kind := "%s%d" % [light.get_class(), int(light.shadow_enabled)]
		counts[kind] = counts.get(kind, 0) + 1
	var kinds := counts.keys()
	kinds.sort()
	for kind: String in kinds:
		key += "%s=%d," % [kind, counts[kind]]
	return key


## What picks the shader a material compiles to: a ShaderMaterial's shader, or for a
## StandardMaterial3D (whose generated shader can't be asked for) every flag, mode and texture
## slot in use, which together decide it.
static func _shader_key(material: Material) -> String:
	if material is ShaderMaterial:
		var shader := (material as ShaderMaterial).shader
		return "shader#%d" % (shader.get_instance_id() if shader else 0)
	var key := material.get_class() + ":"
	for property in material.get_property_list():
		if not (property.usage & PROPERTY_USAGE_STORAGE) or property.name == "render_priority":
			continue
		match property.type:
			TYPE_BOOL, TYPE_INT:
				key += str(int(material.get(property.name)))
			TYPE_OBJECT:
				key += "1" if material.get(property.name) is Texture else "0"
	return key


## Every material a warmed scene drew with, held for the rest of the session.
static var _kept := {}
## Names of the scenes kept so far.
static var _warmed := {}


## Whether the scene called `name` was warmed and kept earlier this session, so its shaders are
## still compiled and a new build of it can be shown straight away.
static func warmed(name: String) -> bool:
	return _warmed.has(name)


## Holds on to every material under `root` (3D and 2D) for the rest of the session. The
## Compatibility renderer frees a shader's compiled programs as soon as the last material using
## it goes, so without this every visit to a scene compiles them all over again; with it, the
## next build of the scene finds its shaders already compiled. Call once it has been drawn;
## warmed(name) then answers true.
static func keep(root: Node, name: String) -> void:
	_warmed[name] = true
	var window := root.get_tree().root
	if not window.tree_exiting.is_connected(_release):
		# Let go at quit, so Godot doesn't report them as leaked.
		window.tree_exiting.connect(_release)
	for node in [root] + root.find_children("*", "", true, false):
		if node is GeometryInstance3D:
			var mesh := node as GeometryInstance3D
			for material: Material in [mesh.material_override, mesh.material_overlay]:
				_hold(material)
			for key: Variant in _materials_of(mesh):
				if key is Material:
					_hold(key)
		elif node is CanvasItem:
			_hold((node as CanvasItem).material)
		elif node is WorldEnvironment:
			var environment := (node as WorldEnvironment).environment
			if environment and environment.sky:
				_hold(environment.sky.sky_material)
		if node is GPUParticles3D:
			_hold((node as GPUParticles3D).process_material)


static func _release() -> void:
	_kept.clear()
	_warmed.clear()


static func _hold(material: Material) -> void:
	while material and not _kept.has(material):
		_kept[material] = true
		material = material.next_pass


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

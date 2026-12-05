extends SceneTree
## Measures what a 3D scene costs to open and to draw, and what's in it, as one JSON line
## starting "PERF " (docs/PERFORMANCE.md, which sets the budgets these are checked against).
##
## Opens the scene as play would (skip_intro, so a place or the inn goes straight to the board),
## times loading, building (_ready) and every frame until play begins (the shader warm-up
## included), then draws 300 frames with no frame cap and no vsync and reports frame times,
## draw calls, shadow passes and memory, plus a census: meshes, triangles, materials, distinct
## shaders, lights, SubViewports and the scripts processing every frame.
## Frame times read the frame clock; a driver that forces vsync caps them at the refresh rate, so
## compare the per-viewport gpu_ms and the counts, which don't depend on it.
##
## Run (not headless: it has to draw):
##   <godot> --path . --resolution 1600x900 --script res://tools/perf/profile_scene.gd -- <scene.tscn> [--twice]
## or tools/perf/profile_all.sh for every scene. Add --rendering-method forward_plus (before --script)
## to compare renderers. --twice frees the scene and opens it again in the same session.

const SLOW_US := 50000
const SETTLE_FRAMES := 30
const MEASURE_FRAMES := 300
## Per-viewport figures averaged over the measured frames: name -> [info type, info].
const VIEWPORT_INFO := {
	"draws": [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME],
	"objects": [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME],
	"primitives": [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME],
	"shadow_draws": [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME],
	"shadow_primitives": [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME],
}
## Longest a scene may take to start playing before the measurement gives up waiting.
const OPEN_TIMEOUT_US := 180_000_000

var _report := {}


func _init() -> void:
	call_deferred("_go")


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var path: String = args.filter(func(a: String) -> bool: return not a.begins_with("--"))[0]
	root.size = Vector2i(1600, 900)
	_report["scene"] = path
	_report["renderer"] = RenderingServer.get_current_rendering_method()
	_report["gpu"] = RenderingServer.get_video_adapter_name()
	var scene := await _open(path, "open")
	await _measure(scene)
	_census(scene)
	if "--twice" in args:
		scene.queue_free()
		await process_frame
		await process_frame
		scene = await _open(path, "reopen")
	print("PERF " + JSON.stringify(_report))
	quit()


## Loads, builds and waits for play to begin, timing each stage. Returns the scene.
func _open(path: String, key: String) -> Node:
	var start := Time.get_ticks_usec()
	var packed: PackedScene = load(path)
	var loaded := Time.get_ticks_usec()
	var scene := packed.instantiate()
	if "skip_intro" in scene:
		scene.set("skip_intro", true)
	var built := Time.get_ticks_usec()
	root.add_child(scene)
	var ready := Time.get_ticks_usec()
	var last := ready
	var frames := 0
	var slow := 0
	var slow_us := 0
	var worst := 0
	while not _open_done(scene) and Time.get_ticks_usec() - start < OPEN_TIMEOUT_US:
		await process_frame
		frames += 1
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		if now - last > SLOW_US:
			slow += 1
			slow_us += now - last
		last = now
	await RenderingServer.frame_post_draw
	_report[key] = {
		"load_ms": (loaded - start) / 1000,
		"instantiate_ms": (built - loaded) / 1000,
		"ready_ms": (ready - built) / 1000,
		"to_play_ms": (Time.get_ticks_usec() - ready) / 1000,
		"total_ms": (Time.get_ticks_usec() - start) / 1000,
		"frames": frames,
		"slow_frames": slow,
		"slow_ms": slow_us / 1000,
		"worst_frame_ms": worst / 1000,
	}
	return scene


## Play has begun (a place or the inn), or the menu has finished its launch warm-up.
func _open_done(scene: Node) -> bool:
	if "_prewarming" in scene:
		return scene.get("_prewarming") == null
	if "_playing" in scene:
		return scene.get("_playing") == true
	return true


func _measure(scene: Node) -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var viewports: Array = [root] + scene.find_children("*", "SubViewport", true, false)
	for viewport: Viewport in viewports:
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	# Play is measured at the board: past an opening cutscene that keeps the eyes off it (the
	# gutter's coin toss). Opening time above still ends where play begins.
	while scene.get("_tossing") == true:
		await process_frame
	for i in SETTLE_FRAMES:
		await process_frame
	var times: Array[int] = []
	var gpu := {}
	var counts := {}
	var draw_calls := 0
	var objects := 0
	var primitives := 0
	var last := Time.get_ticks_usec()
	for i in MEASURE_FRAMES:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append(now - last)
		last = now
		draw_calls += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		objects += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		primitives += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		for viewport: Viewport in viewports:
			var name := _viewport_name(viewport)
			var rid := viewport.get_viewport_rid()
			gpu[name] = gpu.get(name, 0.0) + RenderingServer.viewport_get_measured_render_time_gpu(rid)
			# Summed over every frame: a positional shadow is only redrawn on the frames something
			# in its reach moves, so one frame's figures can be far off the average.
			var sums: Dictionary = counts.get_or_add(name, {})
			for key: String in VIEWPORT_INFO:
				var type_what: Array = VIEWPORT_INFO[key]
				sums[key] = sums.get(key, 0) + RenderingServer.viewport_get_render_info(rid, type_what[0], type_what[1])
	times.sort()
	var total := 0
	for t in times:
		total += t
	var per_viewport := {}
	for viewport: Viewport in viewports:
		var sums: Dictionary = counts.get(_viewport_name(viewport), {})
		per_viewport[_viewport_name(viewport)] = {
			"size": [viewport.size.x, viewport.size.y] if viewport is SubViewport else [root.size.x, root.size.y],
			"msaa": viewport.msaa_3d,
			"shadow_atlas": viewport.positional_shadow_atlas_size,
			"gpu_ms": snappedf(gpu.get(_viewport_name(viewport), 0.0) / MEASURE_FRAMES, 0.01),
		}
		for key: String in VIEWPORT_INFO:
			per_viewport[_viewport_name(viewport)][key] = sums.get(key, 0) / MEASURE_FRAMES
	_report["frame"] = {
		"avg_ms": snappedf(total / 1000.0 / MEASURE_FRAMES, 0.01),
		"p50_ms": snappedf(times[MEASURE_FRAMES / 2] / 1000.0, 0.01),
		"p99_ms": snappedf(times[MEASURE_FRAMES * 99 / 100] / 1000.0, 0.01),
		"draw_calls": draw_calls / MEASURE_FRAMES,
		"objects": objects / MEASURE_FRAMES,
		"primitives": primitives / MEASURE_FRAMES,
		"viewports": per_viewport,
	}
	_report["memory_mb"] = {
		"video": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576,
		"textures": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576,
		"buffers": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576,
		"static": OS.get_static_memory_usage() / 1048576,
	}


func _viewport_name(viewport: Viewport) -> String:
	return "root" if viewport == root else str(root.get_path_to(viewport)).get_file() + "#" + str(viewport.get_instance_id() % 1000)


## What the scene is made of: what decides shader compile time (distinct shaders, and the
## materials and lights they meet) and draw cost (instances, triangles, shadowed lights).
func _census(scene: Node) -> void:
	var meshes := {}
	var materials := {}
	var shaders := {}
	var instances := 0
	var multimesh_instances := 0
	var triangles_drawn := 0
	var casters := 0
	var biggest := {}
	for found in scene.find_children("*", "GeometryInstance3D", true, false):
		var geometry := found as GeometryInstance3D
		if not geometry.is_visible_in_tree():
			continue
		var mesh: Mesh = null
		var count := 1
		if geometry is MeshInstance3D:
			mesh = (geometry as MeshInstance3D).mesh
		elif geometry is MultiMeshInstance3D and (geometry as MultiMeshInstance3D).multimesh:
			var multimesh := (geometry as MultiMeshInstance3D).multimesh
			mesh = multimesh.mesh
			count = multimesh.visible_instance_count if multimesh.visible_instance_count >= 0 else multimesh.instance_count
			multimesh_instances += count
		instances += 1
		if geometry.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			casters += 1
		if mesh == null:
			continue
		if not meshes.has(mesh):
			meshes[mesh] = mesh.get_faces().size() / 3
		triangles_drawn += meshes[mesh] * count
		var name := mesh.resource_path if mesh.resource_path != "" else mesh.get_class()
		biggest[name] = maxi(biggest.get(name, 0), meshes[mesh])
		for material in _materials(geometry, mesh):
			materials[material] = true
			shaders[_shader_key(material)] = true
	var scripted := {}
	for node in [scene] + scene.find_children("*", "", true, false):
		if node.get_script() and node.is_processing():
			var script_path: String = (node.get_script() as Script).resource_path.get_file()
			scripted[script_path] = scripted.get(script_path, 0) + 1
	var lights := {"directional": 0, "omni": 0, "spot": 0, "shadowed": 0}
	for found in scene.find_children("*", "Light3D", true, false):
		var light := found as Light3D
		if not light.is_visible_in_tree():
			continue
		lights["directional" if light is DirectionalLight3D else "omni" if light is OmniLight3D else "spot"] += 1
		if light.shadow_enabled:
			lights["shadowed"] += 1
	var unique_triangles := 0
	for mesh: Mesh in meshes:
		unique_triangles += meshes[mesh]
	var heavy := biggest.keys()
	heavy.sort_custom(func(a: String, b: String) -> bool: return biggest[a] > biggest[b])
	_report["census"] = {
		"geometry_instances": instances,
		"multimesh_instances": multimesh_instances,
		"shadow_casters": casters,
		"unique_meshes": meshes.size(),
		"unique_mesh_triangles": unique_triangles,
		"triangles_in_scene": triangles_drawn,
		"materials": materials.size(),
		"distinct_shaders": shaders.size(),
		"lights": lights,
		"processing_nodes": scripted,
		"heaviest_meshes": heavy.slice(0, 8).map(func(n: String) -> String: return "%s=%d" % [n, biggest[n]]),
	}


func _materials(geometry: GeometryInstance3D, mesh: Mesh) -> Array:
	var found := []
	for material in [geometry.material_override, geometry.material_overlay]:
		while material:
			found.append(material)
			material = material.next_pass
	if geometry.material_override == null:
		for surface in mesh.get_surface_count():
			var material: Material = null
			if geometry is MeshInstance3D:
				material = (geometry as MeshInstance3D).get_active_material(surface)
			else:
				material = mesh.surface_get_material(surface)
			while material:
				found.append(material)
				material = material.next_pass
	return found


## Shaders a material compiles to: a ShaderMaterial's shader, or for a StandardMaterial3D the
## features that pick its generated shader.
func _shader_key(material: Material) -> String:
	if material is ShaderMaterial:
		var shader := (material as ShaderMaterial).shader
		return shader.resource_path if shader and shader.resource_path != "" else "inline#%d" % (shader.get_instance_id() if shader else 0)
	if material is BaseMaterial3D:
		var base := material as BaseMaterial3D
		var key := "std:%d:%d:%d:%d:%d" % [base.transparency, base.shading_mode, base.cull_mode, base.billboard_mode, int(base.vertex_color_use_as_albedo)]
		for texture in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_EMISSION, BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION]:
			key += "1" if base.get_texture(texture) else "0"
		for feature in [BaseMaterial3D.FEATURE_EMISSION, BaseMaterial3D.FEATURE_NORMAL_MAPPING, BaseMaterial3D.FEATURE_AMBIENT_OCCLUSION, BaseMaterial3D.FEATURE_DETAIL]:
			key += "1" if base.get_feature(feature) else "0"
		return key
	return material.get_class()

extends Node
## GPU-projected 2D silhouettes. Scene geometry/lighting still render once at native size.
const MASK_SHADER = preload("res://common/gameplay_silhouette.gdshader")
var viewport: SubViewport
var _board: Node3D
var _camera: Camera3D
var _stage: SubViewport
var _material: ShaderMaterial
var _entries: Array = []
var _meshes := {}
var _refresh_pending := false

func setup(board: Node3D, camera: Camera3D, stage: SubViewport, display: ShaderMaterial) -> void:
	_board = board
	_camera = camera
	_stage = stage
	viewport = SubViewport.new()
	viewport.name = "GameplaySilhouettes2D"
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	_material = ShaderMaterial.new()
	_material.shader = MASK_SHADER
	display.set_shader_parameter("sharp_mask", viewport.get_texture())
	get_tree().node_added.connect(_node_added)
	_refresh()
	RenderingServer.frame_pre_draw.connect(_update)

func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_update):
		RenderingServer.frame_pre_draw.disconnect(_update)

func _node_added(node: Node) -> void:
	if node is MeshInstance3D and _board.is_ancestor_of(node) and not _refresh_pending:
		_refresh_pending = true
		_refresh.call_deferred()

func _refresh() -> void:
	_refresh_pending = false
	for entry in _entries:
		entry[1].queue_free()
	_entries.clear()
	for source in _board.find_children("*", "MeshInstance3D", true, false):
		if source.name == "Shadow" or source.mesh == null:
			continue
		for surface in source.mesh.get_surface_count():
			var key: String = str(source.mesh.get_instance_id()) + ":" + str(surface)
			if not _meshes.has(key):
				_meshes[key] = _make_meshes(source.mesh, surface)
			var proxy := MeshInstance2D.new()
			proxy.material = _material
			viewport.add_child(proxy)
			_entries.append([source, proxy, _meshes[key]])
	_update()

func _make_meshes(source: Mesh, surface: int) -> Array:
	var original := source.surface_get_arrays(surface)
	var vertices: PackedVector3Array = original[Mesh.ARRAY_VERTEX]
	var xy := PackedVector2Array()
	var z := PackedVector2Array()
	xy.resize(vertices.size())
	z.resize(vertices.size())
	for i in vertices.size():
		xy[i] = Vector2(vertices[i].x, vertices[i].y)
		z[i] = Vector2(vertices[i].z, 0)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = xy
	arrays[Mesh.ARRAY_TEX_UV] = z
	arrays[Mesh.ARRAY_INDEX] = original[Mesh.ARRAY_INDEX]
	var candidates: Array = [[0.0, arrays[Mesh.ARRAY_INDEX]]]
	var data := RenderingServer.mesh_get_surface(source.get_rid(), surface)
	for lod in data.get("lods", []):
		var bytes: PackedByteArray = lod.index_data
		var indices := PackedInt32Array()
		var stride := 4 if vertices.size() > 65536 else 2
		indices.resize(bytes.size() / stride)
		for i in indices.size():
			indices[i] = bytes.decode_u32(i * 4) if stride == 4 else bytes.decode_u16(i * 2)
		candidates.append([lod.edge_length, indices])
	var result: Array = []
	for candidate in candidates:
		arrays[Mesh.ARRAY_INDEX] = candidate[1]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.append([candidate[0], mesh])
	return result

func _update() -> void:
	if not is_instance_valid(_camera):
		return
	viewport.size = _stage.size
	_material.set_shader_parameter("target_size", Vector2(viewport.size))
	var view := _camera.global_transform.affine_inverse()
	var projection := _camera.get_camera_projection()
	var focal := viewport.size.y / (2.0 * tan(deg_to_rad(_camera.fov * 0.5)))
	for entry in _entries:
		var source = entry[0]
		var proxy: MeshInstance2D = entry[1]
		if not is_instance_valid(source):
			proxy.visible = false
			continue
		proxy.visible = source.is_visible_in_tree()
		var transform: Transform3D = view * source.global_transform
		var clip: Projection = projection * Projection(transform)
		proxy.set_instance_shader_parameter("clip_x", Vector4(clip.x.x, clip.y.x, clip.z.x, clip.w.x))
		proxy.set_instance_shader_parameter("clip_y", Vector4(clip.x.y, clip.y.y, clip.z.y, clip.w.y))
		proxy.set_instance_shader_parameter("clip_w", Vector4(clip.x.w, clip.y.w, clip.z.w, clip.w.w))
		var scale: Vector3 = source.global_basis.get_scale().abs()
		var density: float = focal * maxf(scale.x, maxf(scale.y, scale.z)) / maxf(0.05, -transform.origin.z)
		var selected: Mesh = entry[2][0][1]
		for candidate in entry[2]:
			if candidate[0] * density <= 0.5:
				selected = candidate[1]
		proxy.mesh = selected


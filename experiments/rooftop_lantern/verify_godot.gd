extends SceneTree

func _init() -> void:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file("res://experiments/rooftop_lantern/lantern.glb", state)
	assert(error == OK, "GLB load failed")
	var model := document.generate_scene(state)
	assert(model != null)
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	assert(meshes.size() == 1)
	var mesh: Mesh = meshes[0].mesh
	assert(mesh.get_surface_count() == 1)
	var material := mesh.surface_get_material(0) as StandardMaterial3D
	assert(material != null and material.albedo_texture != null)
	assert(material.albedo_texture.get_width() == 512)
	var arrays := mesh.surface_get_arrays(0)
	var triangles: int = arrays[Mesh.ARRAY_INDEX].size() / 3
	assert(triangles == 2900)
	print("LANTERN_GODOT_PASS: 2900 triangles, one surface, embedded 512px albedo")
	model.free()
	quit()

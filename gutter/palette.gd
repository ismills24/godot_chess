extends RefCounted
## Shared plain materials and primitive meshes for the gutter's code-built figures and props
## (docs/PERFORMANCE.md, section 5): one StandardMaterial3D per colour and finish, one mesh per
## shape and size, however many things use them.

static var _materials := {}
static var _meshes := {}


## A plain surface of `color`, made once per colour and finish.
static func paint(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
	var key := "%s/%.2f/%.2f" % [color.to_html(), roughness, metallic]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = roughness
		material.metallic = metallic
		_materials[key] = material
	return _materials[key]


## A surface that gives its own light (lamp glass, a lit window, a candle flame).
static func glow(color: Color, energy: float) -> StandardMaterial3D:
	var key := "glow/%s/%.2f" % [color.to_html(), energy]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.6
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = energy
		_materials[key] = material
	return _materials[key]


static func box(size: Vector3) -> BoxMesh:
	var key := "box/%s" % size
	if not _meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		_meshes[key] = mesh
	return _meshes[key]


static func cylinder(top: float, bottom: float, height: float, sides := 12) -> CylinderMesh:
	var key := "cyl/%.4f/%.4f/%.4f/%d" % [top, bottom, height, sides]
	if not _meshes.has(key):
		var mesh := CylinderMesh.new()
		mesh.top_radius = top
		mesh.bottom_radius = bottom
		mesh.height = height
		mesh.radial_segments = sides
		mesh.rings = 1
		_meshes[key] = mesh
	return _meshes[key]


static func sphere(radius: float, height := -1.0) -> SphereMesh:
	var key := "sph/%.4f/%.4f" % [radius, height]
	if not _meshes.has(key):
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0 if height < 0.0 else height
		mesh.radial_segments = 16
		mesh.rings = 8
		_meshes[key] = mesh
	return _meshes[key]


## A mesh instance of `mesh` under `parent` at `at`.
static func put(parent: Node3D, mesh: Mesh, material: Material, at: Vector3, angles := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	node.rotation = angles
	parent.add_child(node)
	return node


## An empty node to hang limbs from, so poses are plain rotations.
static func pivot(parent: Node3D, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.position = at
	parent.add_child(node)
	return node


## A box `thickness` across running from `a` to `b` (both in `parent`'s space): a thigh, a shin.
static func limb(parent: Node3D, a: Vector3, b: Vector3, thickness: Vector2, material: Material) -> MeshInstance3D:
	var along := b - a
	var node := put(parent, box(Vector3(thickness.x, along.length(), thickness.y)), material, (a + b) * 0.5)
	var y := along.normalized()
	var x := Vector3.RIGHT if absf(y.dot(Vector3.RIGHT)) < 0.95 else Vector3.FORWARD
	var z := x.cross(y).normalized()
	x = y.cross(z).normalized()
	node.basis = Basis(x, y, z)
	return node

extends SceneTree
## Bakes the high-resolution wood set: the same shapes as assets/pieces/wood (its lathe
## profiles and carved head distance fields, from wood_shapes.gd), as smooth triangle meshes
## instead of splat clouds. Writes meshes/<kind>_<module>.res.
## Also bakes each kind's fat build (meshes/<kind>_body_fat.res and <kind>_head_fat.res, worn
## by a piece with the Bouncer ability): a pot belly with fat rolls and a double chin, and the
## carved head puffed out, from the slim head already baked.
## Also bakes the fog of war's "unknown" piece (an enemy whose kind is hidden) as ONE light mesh,
## meshes/unknown.res: a plinth and a sheet draped over it in uneven folds, hood and all
## (wood_shapes.gd's shroud_rings), and meshes/unknown_empowered.res, the same with the mark an
## empowered one wears merged in: a rune circlet round the hood and a flat ring on the ground,
## flagged by vertex colour alpha 0 for the piece shaders (power_mark.gdshaderinc) to light.
## It has no fat build and no separate head.
## Run: Godot --headless --path . --script res://assets/pieces/wood_hd/bake_wood_hd.gd [-- kinds] [fat]
## ("fat" alone rebakes only the fat builds; "unknown" is one of the kinds.)

const Shapes = preload("res://assets/pieces/wood/wood_shapes.gd")
const OUT := "res://assets/pieces/wood_hd/meshes/"
## Turned parts: segments around the axis.
const AROUND := 72
## Carved heads: grid spacing of the surface extraction (heads are about 0.6 units wide).
const CELL := 0.009
## Profile corners sharper than this keep a crisp edge instead of a smoothed normal.
const CREASE := 0.7

const HEAD_MIN := Vector3(-0.52, -0.04, -0.52)
const HEAD_SIZE := Vector3(1.04, 1.36, 1.04)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var only := Array(OS.get_cmdline_user_args())
	var fat_only := "fat" in only
	only.erase("fat")
	for kind: String in Shapes.KINDS:
		if not only.is_empty() and not kind in only:
			continue
		var started := Time.get_ticks_msec()
		if not fat_only:
			_save(_lathe(_base_profile(kind)), kind + "_base")
			_save(_lathe(_body_profile(kind), 0.19), kind + "_body")
			_save(_head(kind), kind + "_head")
		_save(_fat_body(kind), kind + "_body_fat")
		_save(_fat_head(kind), kind + "_head_fat")
		print("[wood_hd] %s baked in %.1f s" % [kind, (Time.get_ticks_msec() - started) / 1000.0])
	if not fat_only and (only.is_empty() or "unknown" in only):
		var started := Time.get_ticks_msec()
		var base := _lathe(_base_profile("unknown"), -1.0, 48)
		var shroud := _shroud()
		_save(_merge([base, shroud]), "unknown")
		_save(_merge([base, shroud, _power_mark()]), "unknown_empowered")
		print("[wood_hd] unknown baked in %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	quit()


func _save(mesh: ArrayMesh, name: String) -> void:
	var error := ResourceSaver.save(mesh, OUT + name + ".res", ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Could not save %s: %s" % [name, error_string(error)])
	var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", [])
	print("[wood_hd]   %s: %d triangles, %d LODs" % [name, mesh.surface_get_array_index_len(0) / 3, lods.size()])


## The plinth, exactly as wood_shapes.gd samples it.
func _base_profile(kind: String) -> Array:
	var r: float = Shapes.RADII[kind]
	return [Vector2(0, 0), Vector2(r * 0.97, 0), Vector2(r, 0.018),
		Vector2(r, 0.062), Vector2(r * 0.985, 0.088), Vector2(r * 0.95, 0.108),
		Vector2(r * 0.88, 0.122), Vector2(0, 0.124)]


## The turned body, tucked down into the plinth (splats overlapped the small gap there).
func _body_profile(kind: String) -> Array:
	var r: float = Shapes.RADII[kind]
	var profile: Array = Shapes.body_profile(r, Shapes.SEATS[kind])
	profile.push_front(Vector2(r * 0.86, 0.11))
	return profile


## The fat body: the same foot and neck, but a pot belly that swells out over the plinth's
## edge a third of the way up, sagging fat rolls round it (two, three on the tall pieces, one
## on the knight's short body) that hang lower and fold deeper in front than behind, and a
## thick double chin under the head instead of the slim collar bead. Front is +Z, the way a
## piece faces its own player.
func _fat_body(kind: String) -> ArrayMesh:
	const NECK = 0.185
	const AROUND_FAT := 96
	var r: float = Shapes.RADII[kind]
	var seat: float = Shapes.SEATS[kind]
	var bottom := 0.145
	var collar := seat - 0.1
	var belly := r * 1.14
	var shoulder := NECK + 0.065
	var peak := 0.3
	var height := collar - bottom
	var rolls := 1 if height < 0.4 else (2 if height < 0.8 else 3)
	# The rolls hang over the lower belly; above them the chest eases into the chin.
	var roll_top := 0.62 if rolls > 1 else 0.7
	var roll_bottom := 0.06
	# Rings: [radius, height, t] (t < 0 for rings the rolls leave alone).
	var rings := [[r * 0.86, 0.11, -1.0], [r * 0.9, bottom, -1.0]]
	var steps := 150
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var radius: float
		if t < peak:
			radius = lerpf(r * 0.9, belly, sin(PI * 0.5 * t / peak))
		else:
			radius = shoulder + (belly - shoulder) * pow(cos(PI * 0.5 * (t - peak) / (1.0 - peak)), 0.8)
		rings.append([radius, lerpf(bottom, collar, t), t])
	# The double chin: a fat roll bulging out under the head, tucked in at the seat.
	var chin_steps := 24
	for i in range(1, chin_steps + 1):
		var u := float(i) / chin_steps
		var bulge := sin(PI * pow(u, 0.75))
		var radius := lerpf(shoulder, NECK, smoothstep(0.55, 1.0, u)) + 0.075 * bulge
		rings.append([radius, lerpf(collar, seat, u), -1.0])
	rings.append([NECK, seat, -1.0])
	var grid := []
	for ring: Array in rings:
		var row := PackedVector3Array()
		var row_wear := PackedColorArray()
		for step in AROUND_FAT:
			var angle := TAU * step / AROUND_FAT
			var front := 0.5 + 0.5 * sin(angle)  # 1 at +Z, 0 at -Z
			var radius: float = ring[0]
			var cavity := 0.0
			var t: float = ring[2]
			if t >= 0.0:
				# Where this ring falls between the creases; the creases sag lower in front.
				var sag := 0.035 * front + 0.012 * sin(angle * 3.0 + 1.3)
				var u := (t + sag - roll_bottom) / (roll_top - roll_bottom) * rolls
				if u > 0.0 and u < rolls:
					var local := u - floorf(u)
					var depth := 0.06 + 0.07 * front
					# A roll swells low (it hangs) and folds in sharply at each crease.
					var swell := sin(PI * pow(local, 0.65))
					radius *= 1.0 - depth * (1.0 - swell)
					cavity = pow(1.0 - swell, 3.0)
			row.append(Vector3(radius * cos(angle), ring[1], radius * sin(angle)))
			row_wear.append(Color(0, clampf(cavity * 1.2, 0, 1), 0, 1))
		grid.append([row, row_wear])
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var count := grid.size()
	for i in count:
		var row: PackedVector3Array = grid[i][0]
		var below: PackedVector3Array = grid[maxi(i - 1, 0)][0]
		var above: PackedVector3Array = grid[mini(i + 1, count - 1)][0]
		for step in AROUND_FAT:
			var along := above[step] - below[step]
			var around := row[(step + 1) % AROUND_FAT] - row[(step + AROUND_FAT - 1) % AROUND_FAT]
			var normal := around.cross(along).normalized()
			var outward := Vector3(row[step].x, 0, row[step].z)
			if normal.dot(outward) < 0.0:
				normal = -normal
			positions.append(row[step])
			normals.append(normal)
			var wear: Color = grid[i][1][step]
			if i == 0:
				wear.g = maxf(wear.g, 0.8)
			colors.append(wear)
	for i in count - 1:
		for step in AROUND_FAT:
			var a := i * AROUND_FAT + step
			var b := i * AROUND_FAT + (step + 1) % AROUND_FAT
			var c := a + AROUND_FAT
			var d := b + AROUND_FAT
			indices.append_array([a, c, b, b, c, d])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _outward(mesh)


## The unknown piece's shroud (wood_shapes.gd's shroud_rings) as a grid of rings, light enough
## for the whole piece to stay near 6K triangles: the cloth is smooth, so 60 steps round carry
## its seven folds. Creases and the shadow under the hood's edge hold grime; the broad ridges
## between the folds are rubbed a little.
func _shroud() -> ArrayMesh:
	const AROUND_SHROUD := 60
	var rings: Array = Shapes.shroud_rings()
	var seat: float = Shapes.SEATS["unknown"]
	var grid := []
	for ring: Array in rings:
		var row := PackedVector3Array()
		var row_wear := PackedColorArray()
		for step in AROUND_SHROUD:
			var angle := TAU * step / AROUND_SHROUD
			var fold := Shapes.shroud_fold(angle, Shapes.SHROUD_FOLDS, ring[4])
			var radius: float = ring[0] - ring[2] * fold
			var y: float = ring[1] + ring[3] * 0.024 * (0.5 - fold)
			row.append(Vector3(radius * cos(angle), y, radius * sin(angle)))
			var cavity := clampf(fold * ring[2] * 22.0, 0, 1)
			if absf(ring[1] - seat) < 0.01:
				cavity = maxf(cavity, 0.6)
			row_wear.append(Color(clampf((1.0 - fold) * ring[2] * 8.0, 0, 1), cavity, 0, 1))
		grid.append([row, row_wear])
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var count := grid.size()
	for i in count:
		var row: PackedVector3Array = grid[i][0]
		var below: PackedVector3Array = grid[maxi(i - 1, 0)][0]
		var above: PackedVector3Array = grid[mini(i + 1, count - 1)][0]
		for step in AROUND_SHROUD:
			var normal := Vector3.UP
			if i < count - 1:
				var along := above[step] - below[step]
				var around := row[(step + 1) % AROUND_SHROUD] - row[(step + AROUND_SHROUD - 1) % AROUND_SHROUD]
				normal = around.cross(along).normalized()
				if normal.dot(Vector3(row[step].x, 0, row[step].z)) < 0.0:
					normal = -normal
			positions.append(row[step])
			normals.append(normal)
			var wear: Color = grid[i][1][step]
			if i <= 1:
				wear.g = maxf(wear.g, 0.8)
			colors.append(wear)
	for i in count - 1:
		for step in AROUND_SHROUD:
			var a := i * AROUND_SHROUD + step
			var b := i * AROUND_SHROUD + (step + 1) % AROUND_SHROUD
			indices.append_array([a, a + AROUND_SHROUD, b, b, a + AROUND_SHROUD, b + AROUND_SHROUD])
	return _outward(_arrays_mesh(positions, normals, colors, indices))


## One mesh from several (each already facing out), with LODs for the whole.
func _merge(meshes: Array) -> ArrayMesh:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for mesh: ArrayMesh in meshes:
		var arrays := mesh.surface_get_arrays(0)
		var offset := positions.size()
		positions.append_array(arrays[Mesh.ARRAY_VERTEX])
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		colors.append_array(arrays[Mesh.ARRAY_COLOR])
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			indices.append(index + offset)
	return _outward(_arrays_mesh(positions, normals, colors, indices))


func _arrays_mesh(positions: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray,
		indices: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The empowered unknown piece's mark, in the piece's space, to merge with its body: a slim
## circlet floating just off the hood at its widest, and a thin flat ring lying on the ground
## round the plinth (a top and two low walls). Every vertex has colour alpha 0, the piece
## shaders' sign to draw it glowing (power_mark.gdshaderinc), and red the place across its band
## (0..1; the circlet's outer face is 0.5) for the runes.
func _power_mark() -> ArrayMesh:
	const MAJOR = 0.322
	const MINOR = 0.027
	const SEGMENTS := 64
	const SIDES := 6
	const INNER = 0.555
	const OUTER = 0.685
	const RING_TOP = 0.015
	const RING_FOOT = 0.002
	const RING_SEGMENTS := 72
	var ring_y: float = Shapes.SEATS["unknown"] + 0.3
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	# The circlet: its seam on the inner face, out of sight against the hood.
	for i in SEGMENTS:
		var angle := TAU * i / SEGMENTS
		var out := Vector3(cos(angle), 0, sin(angle))
		for j in SIDES + 1:
			var turn := PI + TAU * j / SIDES
			var normal := out * cos(turn) + Vector3.UP * sin(turn)
			positions.append(out * MAJOR + normal * MINOR + Vector3(0, ring_y, 0))
			normals.append(normal)
			colors.append(Color(float(j) / SIDES, 0, 0, 0))
	for i in SEGMENTS:
		for j in SIDES:
			var a := i * (SIDES + 1) + j
			var c := ((i + 1) % SEGMENTS) * (SIDES + 1) + j
			indices.append_array([a, c, a + 1, a + 1, c, c + 1])
	# The ground ring: bands of [radius, height] pairs, each with its own flat normal.
	for band: Array in [[INNER, RING_FOOT, INNER, RING_TOP, Vector3.ZERO, 0.0, 0.0],
			[INNER, RING_TOP, OUTER, RING_TOP, Vector3.UP, 0.0, 1.0],
			[OUTER, RING_TOP, OUTER, RING_FOOT, Vector3.ZERO, 1.0, 1.0]]:
		var start := positions.size()
		for i in RING_SEGMENTS:
			var angle := TAU * i / RING_SEGMENTS
			var out := Vector3(cos(angle), 0, sin(angle))
			var normal: Vector3 = band[4] if band[4] != Vector3.ZERO else (-out if band[0] == INNER else out)
			positions.append(out * band[0] + Vector3(0, band[1], 0))
			positions.append(out * band[2] + Vector3(0, band[3], 0))
			normals.append_array([normal, normal])
			colors.append_array([Color(band[5], 0, 0, 0), Color(band[6], 0, 0, 0)])
		for i in RING_SEGMENTS:
			var a := start + i * 2
			var c := start + ((i + 1) % RING_SEGMENTS) * 2
			indices.append_array([a, c, a + 1, a + 1, c, c + 1])
	return _facing_out(_arrays_mesh(positions, normals, colors, indices))


## Godot's front faces wind clockwise: flip every triangle if this mesh came out the other way
## (checked against its normals), without LODs.
func _facing_out(mesh: ArrayMesh) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		var a := positions[indices[i]]
		var face := (positions[indices[i + 1]] - a).cross(positions[indices[i + 2]] - a)
		if face.dot(normals[indices[i]]) > 0.0:
			var swap := indices[i + 1]
			indices[i + 1] = indices[i + 2]
			indices[i + 2] = swap
	arrays[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## The fat head: the slim head's mesh puffed out sideways, most round its lower half. The
## knight gets thick cheeks and a fat neck with two rolls in it.
func _fat_head(kind: String) -> ArrayMesh:
	var slim := load(OUT + kind + "_head.res") as ArrayMesh
	var arrays := slim.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	const E = 0.002
	for i in positions.size():
		var p := positions[i]
		var s := _fat_head_scale(kind, p.y)
		var ds := (_fat_head_scale(kind, p.y + E) - _fat_head_scale(kind, p.y - E)) / (2.0 * E)
		positions[i] = Vector3(p.x * s.x, p.y, p.z * s.y)
		# Normals go through the inverse transpose of the stretch.
		var n := normals[i]
		var nx := n.x / s.x
		var nz := n.z / s.y
		normals[i] = Vector3(nx, n.y - p.x * ds.x * nx - p.z * ds.y * nz, nz).normalized()
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	var clean := []
	clean.resize(Mesh.ARRAY_MAX)
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_INDEX]:
		clean[slot] = arrays[slot]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, clean)
	return _outward(mesh)


## How much the fat head is stretched at height `y`: (across x, across z).
func _fat_head_scale(kind: String, y: float) -> Vector2:
	if kind == "knight":
		var neck := exp(-pow((y - 0.32) / 0.28, 2.0))
		var rolls := 0.0
		for c: float in [0.2, 0.4]:
			rolls += exp(-pow((y - c) / 0.025, 2.0))
		var across := 1.0 + 0.22 * neck - 0.06 * rolls
		return Vector2(across, 1.45 * (1.0 + 0.12 * neck - 0.08 * rolls))
	var puff := 1.0 + 0.16 * exp(-pow((y - 0.3) / 0.3, 2.0))
	return Vector2(puff, puff)


## A surface of revolution from `profile` (radius, height) points. Wear goes in the vertex
## colour like the splats' (red exposed edge, green cavity): from the profile's turns, and
## shadowed low on the body (`occluded_below`).
func _lathe(profile: Array, occluded_below := -1.0, around := AROUND) -> ArrayMesh:
	var count := profile.size()
	var turns: Array[float] = []
	var normals: Array[Vector2] = []
	for i in count - 1:
		var edge: Vector2 = profile[i + 1] - profile[i]
		normals.append(Vector2(edge.y, -edge.x).normalized())
	for i in count:
		if i == 0 or i == count - 1:
			turns.append(0.0)
		else:
			turns.append((profile[i] - profile[i - 1]).normalized().angle_to((profile[i + 1] - profile[i]).normalized()))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for segment in count - 1:
		var a: Vector2 = profile[segment]
		var b: Vector2 = profile[segment + 1]
		if a.distance_to(b) < 0.0001:
			continue
		var ends := [a, b]
		var end_normals: Array[Vector2] = []
		var end_wear: Array[Color] = []
		for side in 2:
			var vertex := segment + side
			var n: Vector2 = normals[segment]
			var neighbour := segment - 1 if side == 0 else segment + 1
			if neighbour >= 0 and neighbour < normals.size() and absf(turns[vertex]) < CREASE:
				n = (n + normals[neighbour]).normalized()
			end_normals.append(n)
			var turn := turns[vertex]
			var cavity := clampf(-turn * 1.4, 0, 1)
			var y: float = ends[side].y
			if y < occluded_below:
				cavity = maxf(cavity, 0.55 * (1.0 - y / occluded_below) + 0.25)
			end_wear.append(Color(clampf(turn * 1.6, 0, 1), cavity, 0, 1))
		for step in around:
			var corners: Array[Vector3] = []
			var corner_normals: Array[Vector3] = []
			var corner_wear: Array[Color] = []
			for s: int in [step, step + 1]:
				var angle := TAU * s / around
				var c := cos(angle)
				var si := sin(angle)
				for side in 2:
					var p: Vector2 = ends[side]
					corners.append(Vector3(p.x * c, p.y, p.x * si))
					corner_normals.append(Vector3(end_normals[side].x * c, end_normals[side].y, end_normals[side].x * si))
					corner_wear.append(end_wear[side])
			# corners: 0 = (step, a), 1 = (step, b), 2 = (step+1, a), 3 = (step+1, b)
			for index: int in [0, 1, 2, 2, 1, 3]:
				tool.set_normal(corner_normals[index])
				tool.set_color(corner_wear[index])
				tool.add_vertex(corners[index])
	tool.index()
	return _outward(tool.commit())


## A carved head: surface nets over head_distance, each vertex pulled onto the true surface.
func _head(kind: String) -> ArrayMesh:
	var n := Vector3i((HEAD_SIZE / CELL).ceil()) + Vector3i.ONE
	var field := PackedFloat32Array()
	field.resize(n.x * n.y * n.z)
	# Coarse blocks first: a block whose centre is far from the surface is all one side.
	const BLOCK := 6
	var reach := CELL * BLOCK * 0.87 + 0.03
	for bx in range(0, n.x, BLOCK):
		for by in range(0, n.y, BLOCK):
			for bz in range(0, n.z, BLOCK):
				var centre := HEAD_MIN + Vector3(bx + BLOCK * 0.5, by + BLOCK * 0.5, bz + BLOCK * 0.5) * CELL
				var coarse := _distance(centre, kind)
				var exact := absf(coarse) < reach
				for x in range(bx, mini(bx + BLOCK, n.x)):
					for y in range(by, mini(by + BLOCK, n.y)):
						for z in range(bz, mini(bz + BLOCK, n.z)):
							field[(x * n.y + y) * n.z + z] = _distance(HEAD_MIN + Vector3(x, y, z) * CELL, kind) if exact else coarse
	var cell_vertex := {}
	var positions := PackedVector3Array()
	var vertex_normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var axes := [Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1)]
	for x in n.x:
		for y in n.y:
			for z in n.z:
				var here := field[(x * n.y + y) * n.z + z]
				for a in 3:
					var step: Vector3i = axes[a]
					var o := Vector3i(x, y, z) + step
					if o.x >= n.x or o.y >= n.y or o.z >= n.z:
						continue
					var there := field[(o.x * n.y + o.y) * n.z + o.z]
					if (here < 0.0) == (there < 0.0):
						continue
					# The four cells round this edge, in order about the axis.
					var u: Vector3i = axes[(a + 1) % 3]
					var v: Vector3i = axes[(a + 2) % 3]
					var base := Vector3i(x, y, z)
					var quad: Array[int] = []
					for offset: Vector3i in [Vector3i.ZERO, -u, -u - v, -v]:
						var cell := base + offset
						if cell.x < 0 or cell.y < 0 or cell.z < 0 or cell.x >= n.x - 1 or cell.y >= n.y - 1 or cell.z >= n.z - 1:
							quad.clear()
							break
						var key := (cell.x * n.y + cell.y) * n.z + cell.z
						if not cell_vertex.has(key):
							cell_vertex[key] = positions.size()
							var p := _cell_point(field, n, cell, kind)
							var normal := _normal(p, kind)
							var wear := Shapes.surface_wear(p, normal, kind)
							positions.append(p)
							vertex_normals.append(normal)
							colors.append(Color(wear.x, wear.y, 0, 1))
						quad.append(cell_vertex[key])
					if quad.size() < 4:
						continue
					# Wind so the face looks out of the solid (inside is negative).
					if here < 0.0:
						quad.reverse()
					for index: int in [0, 1, 2, 0, 2, 3]:
						indices.append(quad[index])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = vertex_normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _outward(mesh)


## The head's distance field with its hidden dowel hole filled back in: it's never seen, and
## its inside walls would double the triangles.
func _distance(p: Vector3, kind: String) -> float:
	return minf(Shapes.head_distance(p, kind), Shapes.cylinder(p - Vector3(0, 0.16, 0), 0.14, 0.16))


func _normal(p: Vector3, kind: String) -> Vector3:
	const E = 0.001
	return Vector3(_distance(p + Vector3(E, 0, 0), kind) - _distance(p - Vector3(E, 0, 0), kind),
		_distance(p + Vector3(0, E, 0), kind) - _distance(p - Vector3(0, E, 0), kind),
		_distance(p + Vector3(0, 0, E), kind) - _distance(p - Vector3(0, 0, E), kind)).normalized()


## Where a cell's vertex goes: the average of its edge crossings, then onto the surface.
func _cell_point(field: PackedFloat32Array, n: Vector3i, cell: Vector3i, kind: String) -> Vector3:
	var sum := Vector3.ZERO
	var crossings := 0
	var values: Array[float] = []
	for corner in 8:
		var c := cell + Vector3i(corner & 1, (corner >> 1) & 1, (corner >> 2) & 1)
		values.append(field[(c.x * n.y + c.y) * n.z + c.z])
	for corner in 8:
		for bit: int in [1, 2, 4]:
			if corner & bit:
				continue
			var other := corner | bit
			var d0 := values[corner]
			var d1 := values[other]
			if (d0 < 0.0) == (d1 < 0.0):
				continue
			var t := clampf(d0 / (d0 - d1), 0.0, 1.0)
			var p0 := Vector3(corner & 1, (corner >> 1) & 1, (corner >> 2) & 1)
			var p1 := Vector3(other & 1, (other >> 1) & 1, (other >> 2) & 1)
			sum += p0.lerp(p1, t)
			crossings += 1
	var p := HEAD_MIN + (Vector3(cell) + sum / maxf(crossings, 1)) * CELL
	var start := p
	for iteration in 4:
		p -= _normal(p, kind) * _distance(p, kind)
	# Keep vertices in their cell's neighbourhood so creases don't fold over.
	if p.distance_to(start) > CELL * 1.5:
		p = start + (p - start).limit_length(CELL * 1.5)
	return p


## Godot's front faces wind clockwise; flip every triangle if this mesh came out the other
## way (checked against the stored outward normals).
func _outward(mesh: ArrayMesh) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var agree := 0.0
	for i in range(0, indices.size(), 3):
		var a := positions[indices[i]]
		var face := (positions[indices[i + 1]] - a).cross(positions[indices[i + 2]] - a)
		agree += face.dot(normals[indices[i]] + normals[indices[i + 1]] + normals[indices[i + 2]])
	# Clockwise seen from outside gives a face normal (b-a)x(c-a) pointing inward.
	if agree > 0.0:
		for i in range(0, indices.size(), 3):
			var swap := indices[i + 1]
			indices[i + 1] = indices[i + 2]
			indices[i + 2] = swap
		arrays[Mesh.ARRAY_INDEX] = indices
	# Automatic LODs: full detail close up, far fewer triangles at board distance.
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	importer.generate_lods(60.0, 25.0, [])
	return importer.get_mesh()

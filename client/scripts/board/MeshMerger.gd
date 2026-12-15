class_name MeshMerger
extends RefCounted

## Bakes many small meshes of an imported model into one mesh with vertex colours, so a thief
## costs 5 draw calls instead of 31. That matters on low-end phones.

const PLAIN := "MergedPaint"

const BAKED := "res://assets/models/baked/%s.res"

static var bake_dir := ""   # set by tools/bake_meshes.gd: everything built is written there
static var _material: StandardMaterial3D = null
static var _ready_made: Dictionary = {}   # key -> Mesh


## A merged mesh by name. Merging reads every part back from the graphics chip, which took
## seconds of a match's loading time, so tools/bake_meshes.gd does it once for the whole game.
## `build` is only called when a mesh wasn't baked.
static func baked(key: String, build: Callable) -> Mesh:
	if _ready_made.has(key):
		return _ready_made[key]
	var mesh: Mesh = null
	if bake_dir.is_empty() and ResourceLoader.exists(BAKED % key):
		mesh = load(BAKED % key)
		for s in range(mesh.get_surface_count()):   # back to the one shared material
			var mat := mesh.surface_get_material(s)
			if mat != null and mat.resource_name == PLAIN:
				mesh.surface_set_material(s, material())
	else:
		mesh = build.call()
		if not bake_dir.is_empty():
			ResourceSaver.save(mesh, "%s/%s.res" % [bake_dir, key], ResourceSaver.FLAG_COMPRESS)
	_ready_made[key] = mesh
	return mesh


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.resource_name = PLAIN
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 0.62
	return _material


## Changes whenever a model, a colour or the merging itself changes. The bake keeps it in
## baked/source.txt and the tests compare, so an old bake can't slip into a release.
static func source_hash() -> String:
	var files: Array[String] = ["res://data/cosmetics.json", "res://scripts/board/MeshMerger.gd", "res://scripts/board/Board3DBuilder.gd", "res://scripts/ui/MenuHero3D.gd"]
	for f in DirAccess.get_files_at("res://assets/models"):
		if f.ends_with(".glb"):
			files.append("res://assets/models/" + f)
	var all := ""
	for f in files:
		all += FileAccess.get_file_as_string(f).replace("\r", "").sha256_text() if not f.ends_with(".glb") else FileAccess.get_sha256(f)
	return all.sha256_text()


## Merges the parts of `root` accepted by `wanted(node_name)`, moved so `pivot` is the origin.
## `recolor` maps material names to replacement colours.
static func merge(root: Node3D, wanted: Callable, pivot: Vector3 = Vector3.ZERO, recolor: Dictionary = {}) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or not wanted.call(String(mi.name)):
			continue
		var xf := _transform_to(mi, root)
		var nb := xf.basis.inverse().transposed()
		for s in range(mi.mesh.get_surface_count()):
			var arrays := mi.mesh.surface_get_arrays(s)
			if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
				continue
			var mat := mi.mesh.surface_get_material(s) as StandardMaterial3D
			var col := mat.albedo_color if mat != null else Color.WHITE
			if mat != null and recolor.has(mat.resource_name):
				col = recolor[mat.resource_name]
			var base := verts.size()
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in range(v.size()):
				verts.append(xf * v[i] - pivot)
				norms.append((nb * n[i]).normalized())
				cols.append(col)
			if arrays[Mesh.ARRAY_INDEX] != null:
				for i in arrays[Mesh.ARRAY_INDEX]:
					idx.append(base + i)
			else:
				for i in range(v.size()):
					idx.append(base + i)
	var out := ArrayMesh.new()
	if verts.is_empty():
		return out
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = norms
	a[Mesh.ARRAY_COLOR] = cols
	a[Mesh.ARRAY_INDEX] = idx
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	out.surface_set_material(0, material())
	return with_lods(out)


## Merges everything under `root` into one mesh. Plain painted parts share a single surface;
## metal and glowing parts keep their material, one surface each.
static func merge_by_material(root: Node3D, skip: Array = [], lods: bool = true) -> ArrayMesh:
	var tools: Dictionary = {}   # material -> SurfaceTool
	var plain := material()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or not mi.visible or skip.has(mi):
			continue
		var xf := _transform_to(mi, root)
		for s in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(s)
			var std := mat as StandardMaterial3D
			var painted := std != null and not std.emission_enabled and std.metallic < 0.3 \
				and std.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
			var arrays := mi.mesh.surface_get_arrays(s)
			var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var cols := PackedColorArray()
			cols.resize(count)
			cols.fill(std.albedo_color if painted else Color.WHITE)
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = arrays[Mesh.ARRAY_VERTEX]
			a[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
			a[Mesh.ARRAY_COLOR] = cols
			a[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
			var part := ArrayMesh.new()
			part.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			var key: Material = plain if painted else mat
			if not tools.has(key):
				tools[key] = SurfaceTool.new()
			(tools[key] as SurfaceTool).append_from(part, 0, xf)
	var out := ArrayMesh.new()
	for key in tools:
		(tools[key] as SurfaceTool).commit(out)
		out.surface_set_material(out.get_surface_count() - 1, key)
	return with_lods(out) if lods else out


## Merging loses the low-detail versions Godot made on import, so make them again. A thief is
## 12,000 triangles up close and needs about a tenth of that at its size on the board.
static func with_lods(mesh: ArrayMesh) -> ArrayMesh:
	var im := ImporterMesh.new()
	for s in range(mesh.get_surface_count()):
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(s), [], {}, mesh.surface_get_material(s))
	im.generate_lods(60.0, -1.0, [])
	return im.get_mesh()


static func _transform_to(n: Node3D, root: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != null and p != root:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

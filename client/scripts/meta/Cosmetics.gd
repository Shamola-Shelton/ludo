class_name Cosmetics
extends RefCounted

## Shop catalogue (data/cosmetics.json). Everything here changes looks only, never the rules.

const KINDS: Array[String] = ["outfit", "dice", "theme"]
const CREW_COLORS := {"blue": Color("#2180F5"), "green": Color("#21BD57"), "yellow": Color("#FFC414"), "red": Color("#ED3833")}

static var _data: Dictionary = {}


static func list(kind: String) -> Array:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/cosmetics.json"))
	return _data.get(kind, [])


## Unknown ids (an older phone meeting a newer item) fall back to the free default.
static func find(kind: String, id: String) -> Dictionary:
	for item in list(kind):
		if String(item["id"]) == id:
			return item
	return list(kind)[0]


## For bots: anything that coins can buy.
static func random_outfit() -> String:
	return String(list("outfit").filter(func(item: Dictionary) -> bool: return int(item["price"]) >= 0).pick_random()["id"])


static func default_id(kind: String) -> String:
	return String(list(kind)[0]["id"])


static var _hats: Dictionary = {}   # "id/crew" -> {part: Mesh}


## Headwear modelled in place on the thief's head. A part named "Spin" turns around its own centre.
static func make_hat(id: String, crew_key: String = "blue") -> Node3D:
	var key := id + "/" + crew_key
	if not _hats.has(key):
		var src := ModelLibrary.instantiate_model("hat_" + id)
		if src == null:
			return null
		var parts := {"spin_at": Vector3.ZERO}
		var spin := src.find_child("Spin", true, false) as MeshInstance3D
		if spin != null:
			parts["spin"] = spin.mesh
			parts["spin_at"] = spin.position
		parts["hat"] = MeshMerger.baked("hat_%s_%s" % [id, crew_key], func() -> Mesh:
			ModelLibrary.tint_crew_parts(src, CREW_COLORS[crew_key])
			var mesh := MeshMerger.merge_by_material(src, [spin])
			for mi in src.find_children("*", "MeshInstance3D", true, false):   # let go of the tinted copies first
				for s in range((mi as MeshInstance3D).mesh.get_surface_count()):
					(mi as MeshInstance3D).set_surface_override_material(s, null)
			return mesh)
		_hats[key] = parts
		src.free()
	var made: Dictionary = _hats[key]
	var root := Node3D.new()
	var hat := MeshInstance3D.new()
	hat.mesh = made["hat"]
	root.add_child(hat)
	if made.has("spin"):
		var blades := MeshInstance3D.new()
		blades.name = "Spin"
		blades.mesh = made["spin"]
		blades.position = made["spin_at"]
		root.add_child(blades)
	return root

class_name ThiefModel
extends Node3D

## A crew thief with movable arms and legs, built from the Blender model, plus an optional hat.
## Animations are procedural: set `mode` and the limbs follow.

enum Mode { IDLE, RUN, CARRY, CHEER, FLAIL }

## What each kind of hat takes off the knitted beanie underneath.
const BEANIE := ["Beanie", "BeanieCuff", "Pom"]
const HAT_REPLACES := {"": [], "halo": [], "top_hat": BEANIE,
	"chef": BEANIE, "wizard": BEANIE, "viking": BEANIE, "fedora": BEANIE, "gold_fedora": BEANIE}
const HAT_REPLACES_DEFAULT := ["Pom"]
const LIMBS := {
	"ArmL": {"parts": ["Arm-1", "Glove-1"], "pivot": Vector3(-0.17, 0.46, 0.0)},
	"ArmR": {"parts": ["Arm1", "Glove1"], "pivot": Vector3(0.17, 0.46, 0.0)},
	"LegL": {"parts": ["Leg-0.09", "Boot-0.09", "Leg-0_09", "Boot-0_09"], "pivot": Vector3(-0.09, 0.27, 0.0)},
	"LegR": {"parts": ["Leg0.09", "Boot0.09", "Leg0_09", "Boot0_09"], "pivot": Vector3(0.09, 0.27, 0.0)},
}

static var _meshes: Dictionary = {}  # crew key -> {part: ArrayMesh}

var mode: Mode = Mode.IDLE
var _limbs: Dictionary = {}
var _crew := ""
var _body: MeshInstance3D
var _hat: Node3D
var _t := randf() * TAU


static func create(crew_key: String, outfit: String = "") -> ThiefModel:
	var m := ThiefModel.new()
	m._build(crew_key)
	m.set_outfit(outfit)
	return m


func _build(crew_key: String) -> void:
	_crew = crew_key
	if not _meshes.has(crew_key):
		var whole: Array[Node3D] = []   # the Blender model, only opened when a part wasn't baked
		var source := func() -> Node3D:
			if whole.is_empty():
				whole.append(ModelLibrary.instantiate_model("thief_" + crew_key))
			return whole[0]
		var limb_parts := []
		var set_of := {}
		for limb in LIMBS:
			limb_parts.append_array(LIMBS[limb]["parts"])
		for limb in LIMBS:
			var parts: Array = LIMBS[limb]["parts"]
			set_of[limb] = MeshMerger.baked("thief_%s_%s" % [crew_key, limb], func() -> Mesh:
				return MeshMerger.merge(source.call(), func(n: String) -> bool: return parts.has(n), LIMBS[limb]["pivot"]))
		for look in ["Body", "BodyNoPom", "BodyNoBeanie"]:
			var off: Array = {"Body": [], "BodyNoPom": ["Pom"], "BodyNoBeanie": BEANIE}[look]
			set_of[look] = MeshMerger.baked("thief_%s_%s" % [crew_key, look], func() -> Mesh:
				return MeshMerger.merge(source.call(), func(n: String) -> bool: return not limb_parts.has(n) and not off.has(n)))
		_meshes[crew_key] = set_of
		for src in whole:
			src.free()
	var meshes: Dictionary = _meshes[crew_key]
	_body = MeshInstance3D.new()
	_body.mesh = meshes["Body"]
	add_child(_body)
	for limb in LIMBS:
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[limb]
		mi.position = LIMBS[limb]["pivot"]
		add_child(mi)
		_limbs[limb] = mi


func set_outfit(id: String) -> void:
	if _hat != null:
		_hat.queue_free()
		_hat = null
	if id == Cosmetics.default_id("outfit"):
		id = ""
	var off: Array = HAT_REPLACES.get(id, HAT_REPLACES_DEFAULT)
	_body.mesh = _meshes[_crew]["Body" if off.is_empty() else ("BodyNoBeanie" if off == BEANIE else "BodyNoPom")]
	if id.is_empty():
		return
	_hat = Cosmetics.make_hat(id, _crew)
	if _hat != null:
		add_child(_hat)


func _process(delta: float) -> void:
	_t += delta
	var arm_l := 0.0   # swing forwards/backwards
	var arm_r := 0.0
	var lift := 0.0    # arms raised sideways and up
	var leg := 0.0
	match mode:
		Mode.RUN:
			var s := sin(_t * 26.0)
			leg = s * 0.95
			arm_l = -s * 1.0
			arm_r = s * 1.0
		Mode.CARRY:
			lift = 2.5 + sin(_t * 3.0) * 0.06
		Mode.CHEER:
			lift = 2.3 + sin(_t * 18.0) * 0.45
			leg = sin(_t * 18.0) * 0.4
		Mode.FLAIL:
			lift = 1.7 + sin(_t * 40.0) * 0.9
			leg = sin(_t * 36.0) * 1.1
		_:
			arm_l = sin(_t * 2.2) * 0.07
			arm_r = -arm_l
	var k := minf(1.0, delta * 18.0)
	_blend("ArmL", Vector3(arm_l, 0.0, -lift), k)
	_blend("ArmR", Vector3(arm_r, 0.0, lift), k)
	_blend("LegL", Vector3(leg, 0.0, 0.0), k)
	_blend("LegR", Vector3(-leg, 0.0, 0.0), k)
	if _hat != null:
		var spin := _hat.get_node_or_null("Spin") as Node3D
		if spin != null:
			spin.rotation.y += delta * (22.0 if mode == Mode.RUN else 5.0)


func _blend(limb: String, goal: Vector3, k: float) -> void:
	var n: Node3D = _limbs[limb]
	n.rotation = n.rotation.lerp(goal, k)

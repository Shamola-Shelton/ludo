class_name Dice3D
extends Node3D

## Stylised rounded ivory-and-gold 3D die powered by Blender dice_bevelled.glb,
## tumbling smoothly to land on the exact server/rules-approved face.

var _cube_root: Node3D

const FACE_ROTATIONS := {
	1: Vector3(0.0, 0.0, 0.0),
	2: Vector3(-PI * 0.5, 0.0, 0.0),
	3: Vector3(0.0, 0.0, PI * 0.5),
	4: Vector3(0.0, 0.0, -PI * 0.5),
	5: Vector3(PI * 0.5, 0.0, 0.0),
	6: Vector3(PI, 0.0, 0.0),
}


var skin: String = ""


func _ready() -> void:
	set_skin(skin)


## Dice skins from the shop recolour the body and the pips.
func set_skin(id: String) -> void:
	skin = id
	var look := Cosmetics.find("dice", id)
	var turned := _cube_root.rotation if _cube_root != null else Vector3.ZERO
	if _cube_root != null:
		_cube_root.queue_free()
	_cube_root = Node3D.new()
	add_child(_cube_root)
	var glb := ModelLibrary.instantiate_model("dice_bevelled")
	if glb != null:
		var pip := Color(String(look["pip"]))
		var mi := MeshInstance3D.new()
		mi.mesh = MeshMerger.merge(glb, func(_n: String) -> bool: return true, Vector3.ZERO,
			{"DiceIvory": Color(String(look["body"])), "DicePip": pip, "DiceRedPip": Color("#D92F3A") if look["id"] == "ivory" else pip})
		mi.scale = Vector3.ONE * 1.15
		_cube_root.add_child(mi)
		glb.free()
	else:
		var body := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.05, 1.05, 1.05)
		body.mesh = box
		_cube_root.add_child(body)
	_cube_root.rotation = turned


func show_value(value: int) -> void:
	if _cube_root == null:
		set_skin(skin)
	_cube_root.rotation = FACE_ROTATIONS.get(value, Vector3.ZERO)


func animate_roll(result_value: int) -> void:
	## Thrown up, tumbling, then two bounces that settle on the face the rules engine rolled.
	var target_rot: Vector3 = FACE_ROTATIONS.get(result_value, Vector3.ZERO)
	_cube_root.rotation = target_rot + Vector3(TAU * 2.0, TAU, TAU * 2.0)
	_cube_root.scale = Vector3.ONE * 0.7
	var tw := create_tween()
	tw.tween_property(_cube_root, "position:y", 0.9, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_cube_root, "scale", Vector3.ONE, 0.2)
	tw.parallel().tween_property(_cube_root, "rotation", target_rot, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_cube_root, "position:y", 0.0, 0.24).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	await tw.finished

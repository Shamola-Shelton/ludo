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


func _ready() -> void:
	_cube_root = Node3D.new()
	add_child(_cube_root)
	var glb := ModelLibrary.instantiate_model("dice_bevelled")
	if glb != null:
		glb.scale = Vector3(1.15, 1.15, 1.15)
		_cube_root.add_child(glb)
	else:
		var body := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.05, 1.05, 1.05)
		body.mesh = box
		_cube_root.add_child(body)


func animate_roll(result_value: int) -> void:
	var target_rot: Vector3 = FACE_ROTATIONS.get(result_value, Vector3.ZERO)
	_cube_root.rotation = target_rot + Vector3(TAU * 2.0, TAU * 1.0, TAU * 2.0)
	var tw := create_tween()
	tw.tween_property(_cube_root, "position:y", 1.35, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_cube_root, "rotation", target_rot, 0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_cube_root, "position:y", 0.0, 0.18).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	await tw.finished

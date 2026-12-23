extends Node3D
class_name Actuators

var is_holding: bool = false
var held_object: Node = null

func _ready() -> void:
	pass

func grasp(target: Node) -> bool:
	if target and not is_holding:
		is_holding = true
		held_object = target
		print("Grasped: " + target.name)
		return true
	return false

func release() -> void:
	if is_holding:
		print("Released: " + held_object.name)
		is_holding = false
		held_object = null

func use_tool() -> void:
	if is_holding and held_object.has_method("use"):
		held_object.use()

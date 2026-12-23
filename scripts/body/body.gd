extends Node3D
class_name Body

var position_3d: Vector3
var velocity: Vector3 = Vector3.ZERO

func _ready() -> void:
	position_3d = global_position

func update(delta: float) -> void:
	position_3d += velocity * delta
	global_position = position_3d

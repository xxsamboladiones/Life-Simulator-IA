extends Node3D
class_name Motors

var speed: float = 4.0
var rotation_speed: float = 3.5

func _ready() -> void:
	pass

func move(agent: CharacterBody3D, direction: Vector3, delta: float) -> void:
	var target_velocity = direction * speed
	agent.velocity.x = move_toward(agent.velocity.x, target_velocity.x, 10.0 * delta)
	agent.velocity.z = move_toward(agent.velocity.z, target_velocity.z, 10.0 * delta)

func rotate(agent: Node3D, target_direction: Vector3, delta: float) -> void:
	var target_angle = atan2(target_direction.x, target_direction.z)
	var current_angle = agent.rotation.y
	var new_angle = lerp_angle(current_angle, target_angle, rotation_speed * delta)
	agent.rotation.y = new_angle

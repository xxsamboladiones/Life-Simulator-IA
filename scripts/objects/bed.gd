extends StaticBody3D
class_name Bed

@export var object_id := "bed"
@export var display_name := "Cama"
@export var object_type := "furniture"

var is_occupied: bool = false
var state_info: String = "livre"

func _ready() -> void:
	add_to_group("interactables")

func interact(_agent: Node) -> void:
	is_occupied = true
	state_info = "ocupada"
	print("Agent is resting on the bed.")

func finish_interaction(_agent: Node) -> void:
	is_occupied = false
	state_info = "livre"

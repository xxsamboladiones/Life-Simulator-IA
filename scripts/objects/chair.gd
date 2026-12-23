extends StaticBody3D
class_name Chair

@export var object_id := "chair"
@export var display_name := "Cadeira"
@export var object_type := "furniture"

var is_occupied: bool = false
var state_info: String = "livre"

func _ready() -> void:
	add_to_group("interactables")

func interact(agent: Node) -> void:
	is_occupied = true
	state_info = "ocupada"
	print("Agent sat on the chair.")

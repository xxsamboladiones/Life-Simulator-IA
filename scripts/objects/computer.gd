extends StaticBody3D
class_name Computer

@export var object_id := "computer"
@export var display_name := "Computador"
@export var object_type := "tool"

var is_on: bool = false
var research_progress: float = 0.0
var state_info: String = "desligado"

func _ready() -> void:
	add_to_group("interactables")

func interact(agent: Node) -> void:
	is_on = !is_on
	state_info = "ligado" if is_on else "desligado"
	print("Computer is now: " + state_info)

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

func interact(_agent: Node) -> void:
	is_on = true
	state_info = "ligado"
	print("Computer is now: " + state_info)

func finish_interaction(_agent: Node) -> void:
	is_on = false
	state_info = "desligado"

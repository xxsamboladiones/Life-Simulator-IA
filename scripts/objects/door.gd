extends StaticBody3D
class_name Door

@export var object_id := "door"
@export var display_name := "Porta"
@export var object_type := "furniture"

var is_open: bool = false
var state_info: String = "fechada"

func _ready() -> void:
	add_to_group("interactables")

func interact(agent: Node) -> void:
	print("A porta está fechada. Não há saída por enquanto.")

extends StaticBody3D
class_name Weights

@export var object_id := "weights"
@export var display_name := "Halteres"
@export var object_type := "tool"

var lift_count: int = 0
var max_weight: float = 50.0
var state_info: String = "disponível"

func _ready() -> void:
	add_to_group("interactables")

func interact(agent: Node) -> void:
	lift_count += 1
	print("Agent lifted weights. Count: %d" % lift_count)

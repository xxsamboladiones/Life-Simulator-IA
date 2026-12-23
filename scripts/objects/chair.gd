extends StaticBody3D
class_name Chair

@export var object_id := "chair"
@export var display_name := "Cadeira"
@export var object_type := "furniture"

var is_occupied: bool = false
var state_info: String = "livre"

const WOOD := Color(0.45, 0.3, 0.17)
const WOOD_DARK := Color(0.33, 0.21, 0.12)
const FABRIC := Color(0.28, 0.34, 0.48)

func _ready() -> void:
	add_to_group("interactables")
	_build_model()

## Cadeira de madeira com assento e encosto estofados.
## Encosto fica em -Z (a cadeira "olha" para +Z).
func _build_model() -> void:
	# pernas
	for sx in [-0.19, 0.19]:
		for sz in [-0.19, 0.19]:
			MeshKit.box(self, Vector3(0.045, 0.46, 0.045), Vector3(sx, 0.23, sz), WOOD_DARK)
	# assento de madeira + almofada
	MeshKit.box(self, Vector3(0.46, 0.05, 0.46), Vector3(0, 0.485, 0), WOOD)
	MeshKit.box(self, Vector3(0.42, 0.045, 0.42), Vector3(0, 0.52, 0), FABRIC,
		Vector3.ZERO, 0.0, 0.95)
	# encosto + almofada frontal
	MeshKit.box(self, Vector3(0.46, 0.55, 0.05), Vector3(0, 0.8, -0.205), WOOD)
	MeshKit.box(self, Vector3(0.4, 0.46, 0.03), Vector3(0, 0.78, -0.172), FABRIC,
		Vector3.ZERO, 0.0, 0.95)

func interact(_agent: Node) -> void:
	is_occupied = true
	state_info = "ocupada"
	print("Agent sat on the chair.")

func finish_interaction(_agent: Node) -> void:
	is_occupied = false
	state_info = "livre"

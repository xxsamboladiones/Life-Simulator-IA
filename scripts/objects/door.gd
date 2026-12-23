extends StaticBody3D
class_name Door

@export var object_id := "door"
@export var display_name := "Porta"
@export var object_type := "furniture"

var is_open: bool = false
var state_info: String = "fechada"

const WOOD_DARK := Color(0.33, 0.21, 0.11)
const WOOD := Color(0.47, 0.31, 0.16)
const BRASS := Color(0.72, 0.58, 0.28)

func _ready() -> void:
	add_to_group("interactables")
	_build_model()

## Batente + folha com painéis e maçaneta.
## A porta "olha" para -Z (lado do quarto).
func _build_model() -> void:
	# batente
	MeshKit.box(self, Vector3(0.09, 2.2, 0.2), Vector3(-0.55, 1.1, 0), WOOD_DARK)
	MeshKit.box(self, Vector3(0.09, 2.2, 0.2), Vector3(0.55, 1.1, 0), WOOD_DARK)
	MeshKit.box(self, Vector3(1.19, 0.09, 0.2), Vector3(0, 2.155, 0), WOOD_DARK)
	# folha
	MeshKit.box(self, Vector3(0.98, 2.08, 0.07), Vector3(0, 1.06, 0), WOOD)
	# painéis em relevo (face -Z)
	MeshKit.box(self, Vector3(0.62, 0.72, 0.02), Vector3(0, 0.55, -0.045), WOOD.lightened(0.08))
	MeshKit.box(self, Vector3(0.62, 0.72, 0.02), Vector3(0, 1.55, -0.045), WOOD.lightened(0.08))
	# maçaneta (cilindro deitado no eixo Z)
	MeshKit.cyl(self, 0.035, 0.05, Vector3(0.36, 1.0, -0.045), BRASS,
		Vector3(PI * 0.5, 0, 0), 0.85, 0.3)

func interact(agent: Node) -> void:
	print("A porta está fechada. Não há saída por enquanto.")

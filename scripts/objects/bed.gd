extends StaticBody3D
class_name Bed

@export var object_id := "bed"
@export var display_name := "Cama"
@export var object_type := "furniture"

var is_occupied: bool = false
var state_info: String = "livre"

const WOOD_DARK := Color(0.3, 0.19, 0.11)
const WOOD := Color(0.42, 0.27, 0.15)
const MATTRESS := Color(0.87, 0.87, 0.9)
const BLANKET := Color(0.2, 0.36, 0.62)
const THROW := Color(0.72, 0.27, 0.23)
const PILLOW := Color(0.95, 0.95, 0.92)

func _ready() -> void:
	add_to_group("interactables")
	_build_model()

## Modelo composto: estrutura de madeira, colchão, cobertor,
## manta no pé da cama e dois travesseiros. Cabeceira em +X.
func _build_model() -> void:
	# pés
	for sx in [-0.88, 0.88]:
		for sz in [-0.48, 0.48]:
			MeshKit.box(self, Vector3(0.08, 0.12, 0.08), Vector3(sx, 0.06, sz), WOOD_DARK)
	# base / estrutura
	MeshKit.box(self, Vector3(1.9, 0.2, 1.1), Vector3(0, 0.17, 0), WOOD_DARK)
	# cabeceira e pé
	MeshKit.box(self, Vector3(0.08, 0.9, 1.2), Vector3(0.96, 0.62, 0), WOOD)
	MeshKit.box(self, Vector3(0.08, 0.42, 1.1), Vector3(-0.96, 0.32, 0), WOOD)
	# colchão
	MeshKit.box(self, Vector3(1.9, 0.2, 1.12), Vector3(0, 0.4, 0), MATTRESS,
		Vector3.ZERO, 0.0, 0.85)
	# lençol sob o cobertor (faixa visível na cabeceira)
	MeshKit.box(self, Vector3(0.5, 0.03, 1.12), Vector3(0.62, 0.515, 0), Color(0.93, 0.93, 0.95),
		Vector3.ZERO, 0.0, 0.9)
	# cobertor (metade do pé até o meio)
	MeshKit.box(self, Vector3(1.25, 0.07, 1.12), Vector3(-0.32, 0.53, 0), BLANKET,
		Vector3.ZERO, 0.0, 0.95)
	# manta dobrada no pé da cama
	MeshKit.box(self, Vector3(0.3, 0.09, 1.12), Vector3(-0.86, 0.555, 0), THROW,
		Vector3.ZERO, 0.0, 0.95)
	# travesseiros
	for sz in [-0.27, 0.27]:
		MeshKit.box(self, Vector3(0.44, 0.13, 0.5), Vector3(0.7, 0.57, sz), PILLOW,
			Vector3(-0.14, 0, 0), 0.0, 0.95)

func interact(_agent: Node) -> void:
	is_occupied = true
	state_info = "ocupada"
	print("Agent is resting on the bed.")

func finish_interaction(_agent: Node) -> void:
	is_occupied = false
	state_info = "livre"

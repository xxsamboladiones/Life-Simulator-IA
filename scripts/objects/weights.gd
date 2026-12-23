extends StaticBody3D
class_name Weights

@export var object_id := "weights"
@export var display_name := "Halteres"
@export var object_type := "tool"

var lift_count: int = 0
var max_weight: float = 50.0
var state_info: String = "disponível"

const RUBBER := Color(0.13, 0.13, 0.15)
const METAL := Color(0.55, 0.55, 0.6)
const LYING := Vector3(0, 0, PI * 0.5)  # deita o cilindro (eixo Y -> X)

func _ready() -> void:
	add_to_group("interactables")
	_build_model()

## Dois halteres deitados no chão, paralelos ao eixo X.
func _build_model() -> void:
	# halter maior
	_dumbbell(Vector3(0, 0, -0.14), 0.62, 0.015, 0.29, 0.11, 0.045, 0.235, 0.085, 0.035)
	# halter menor
	_dumbbell(Vector3(0, 0, 0.18), 0.5, 0.012, 0.235, 0.09, 0.04, 0.19, 0.07, 0.03)

func _dumbbell(center: Vector3, bar_len: float, bar_r: float,
		outer_x: float, outer_r: float, outer_h: float,
		inner_x: float, inner_r: float, inner_h: float) -> void:
	MeshKit.cyl(self, bar_r, bar_len, center + Vector3(0, bar_r, 0), METAL, LYING, 0.85, 0.35)
	for sx in [-1.0, 1.0]:
		MeshKit.cyl(self, outer_r, outer_h, center + Vector3(sx * outer_x, outer_r, 0),
			RUBBER, LYING, 0.0, 0.75)
		MeshKit.cyl(self, inner_r, inner_h, center + Vector3(sx * inner_x, inner_r, 0),
			RUBBER, LYING, 0.0, 0.75)

func interact(_agent: Node) -> void:
	lift_count += 1
	state_info = "utilizados %d vezes" % lift_count
	print("Agent lifted weights. Count: %d" % lift_count)

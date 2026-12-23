extends StaticBody3D
class_name Computer

@export var object_id := "computer"
@export var display_name := "Computador"
@export var object_type := "tool"

var is_on: bool = false
var research_progress: float = 0.0
var state_info: String = "desligado"

var _screen_mat: StandardMaterial3D = null

func _ready() -> void:
	add_to_group("interactables")
	_build_model()
	var screen := get_node_or_null("Screen")
	if screen != null and screen.mesh != null and screen.mesh.material is StandardMaterial3D:
		_screen_mat = screen.mesh.material
	_set_screen(false)

func _process(_delta: float) -> void:
	# brilho sutil do monitor quando ligado
	if is_on and _screen_mat != null:
		_screen_mat.emission_energy_multiplier = 1.4 + 0.5 * sin(Time.get_ticks_msec() / 350.0)

func _set_screen(on: bool) -> void:
	if _screen_mat == null:
		return
	_screen_mat.emission_energy_multiplier = 0.0 if not on else 1.4

## Mesa com monitor, teclado, mouse e gabinete.
## Frente do conjunto aponta para +X (lado do quarto/agente).
func _build_model() -> void:
	var wood := Color(0.42, 0.28, 0.16)
	var wood_dark := Color(0.3, 0.19, 0.11)
	var dark := Color(0.13, 0.13, 0.16)
	var key_col := Color(0.17, 0.17, 0.2)
	# tampo e pernas da mesa
	MeshKit.box(self, Vector3(0.6, 0.04, 1.2), Vector3(0, 0.74, 0), wood)
	for sx in [-0.22, 0.22]:
		for sz in [-0.55, 0.55]:
			MeshKit.box(self, Vector3(0.05, 0.72, 0.05), Vector3(sx, 0.36, sz), wood_dark)
	# pé do monitor
	MeshKit.box(self, Vector3(0.18, 0.02, 0.24), Vector3(-0.18, 0.77, 0), dark)
	MeshKit.box(self, Vector3(0.04, 0.18, 0.04), Vector3(-0.18, 0.88, 0), dark)
	# corpo do monitor + tela (frente para +X)
	MeshKit.box(self, Vector3(0.07, 0.4, 0.6), Vector3(-0.19, 1.08, 0), dark)
	var screen := MeshKit.box(self, Vector3(0.015, 0.34, 0.52), Vector3(-0.148, 1.08, 0),
		Color(0.04, 0.09, 0.15), Vector3.ZERO, 0.0, 0.4,
		Color(0.3, 0.7, 1.0), 0.0)
	screen.name = "Screen"
	# teclado e mouse
	MeshKit.box(self, Vector3(0.14, 0.02, 0.38), Vector3(0.16, 0.77, 0.02), key_col)
	MeshKit.box(self, Vector3(0.045, 0.025, 0.08), Vector3(0.21, 0.79, 0.28), key_col)
	# gabinete ao lado da mesa, com LED
	MeshKit.box(self, Vector3(0.22, 0.42, 0.5), Vector3(0.37, 0.21, -0.42), dark)
	MeshKit.box(self, Vector3(0.02, 0.02, 0.28), Vector3(0.485, 0.32, -0.42),
		Color(0.1, 0.5, 0.25), Vector3.ZERO, 0.0, 0.6, Color(0.2, 0.9, 0.4), 0.9)

func interact(_agent: Node) -> void:
	is_on = true
	state_info = "ligado"
	_set_screen(true)
	print("Computer is now: " + state_info)

func finish_interaction(_agent: Node) -> void:
	is_on = false
	state_info = "desligado"
	_set_screen(false)

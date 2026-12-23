extends Camera3D
class_name OrbitalCamera
## Câmera orbital livre: arraste com o botão direito para girar,
## scroll para zoom. Tecla G alterna entre focar no centro do quarto
## e seguir a agente.

@export var target := Vector3(0, 0.5, 0)
@export var distance := 12.0
@export var yaw := 0.0
@export var pitch := 0.55

const MIN_DIST := 3.0
const MAX_DIST := 25.0
const MIN_PITCH := -0.2
const MAX_PITCH := 1.4

var _dragging := false
var _follow_agent := false
var _agent: Node3D = null

func _ready() -> void:
	_agent = get_tree().get_first_node_in_group("agents")

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			distance = clampf(distance * 0.9, MIN_DIST, MAX_DIST)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			distance = clampf(distance * 1.1, MIN_DIST, MAX_DIST)
	elif event is InputEventMouseMotion and _dragging:
		yaw -= event.relative.x * 0.008
		pitch = clampf(pitch + event.relative.y * 0.008, MIN_PITCH, MAX_PITCH)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_G:
			_follow_agent = not _follow_agent

func _process(_delta: float) -> void:
	var t := target
	if _follow_agent and _agent != null:
		t = _agent.global_position + Vector3(0, 0.8, 0)
	elif not _follow_agent:
		target = Vector3(0, 0.5, 0)  # volta ao centro do quarto
	# posição esférica ao redor do alvo
	var cp := cos(pitch)
	var offset := Vector3(sin(yaw) * cp, sin(pitch), cos(yaw) * cp) * distance
	global_position = t + offset
	look_at(t, Vector3.UP)

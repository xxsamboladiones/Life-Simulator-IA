extends CanvasLayer
class_name Dashboard
## UI de status da agente: necessidades, ação atual, pensamento e log de eventos.

var agent: Agent
var _world  # autoload /root/World
var _status_label: Label
var _brain_label: Label
var _thought_label: Label
var _clock_label: Label
var _bars := {}
var _log: RichTextLabel
var _last_thought := ""

func _ready() -> void:
	_world = get_node("/root/World")
	_build_ui()
	agent = get_tree().get_first_node_in_group("agents")
	if agent:
		agent.thought_logged.connect(_on_thought)
		agent.action_started.connect(_on_action_started)

func _on_thought(t: String) -> void:
	_last_thought = t
	_thought_label.text = "> " + t

func _on_action_started(a: String, t: String) -> void:
	_log.push_color(Color(0.5, 0.8, 1.0))
	_log.add_text("[%s] %s -> %s\n" % [_world.clock_string(), a, t])
	_log.push_color(Color(0.8, 0.8, 0.8))

func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(10, 10)
	panel.custom_minimum_size = Vector2(300, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.08, 0.75)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	$UI.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	_clock_label = Label.new()
	_clock_label.text = "--:--"
	vbox.add_child(_clock_label)

	_status_label = Label.new()
	_status_label.text = "Status: ..."
	vbox.add_child(_status_label)

	_brain_label = Label.new()
	_brain_label.text = "Cérebro: idle"
	vbox.add_child(_brain_label)

	_thought_label = Label.new()
	_thought_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_thought_label.custom_minimum_size = Vector2(280, 0)
	vbox.add_child(_thought_label)

	var names := {
		"energy": "Energia",
		"boredom": "Tédio",
		"curiosity": "Curiosidade",
		"conditioning": "Condicionamento",
		"wellbeing": "Bem-estar"
	}
	for key in names.keys():
		var lbl := Label.new()
		lbl.text = names[key]
		vbox.add_child(lbl)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = 0.5
		bar.custom_minimum_size = Vector2(280, 14)
		bar.show_percentage = false
		vbox.add_child(bar)
		_bars[key] = bar

	_log = RichTextLabel.new()
	_log.bbcode_enabled = false
	_log.scroll_following = true
	_log.custom_minimum_size = Vector2(280, 120)
	_log.fit_content = true
	vbox.add_child(_log)

func _process(_delta: float) -> void:
	_clock_label.text = _world.clock_string()
	if agent == null or agent.needs == null:
		return
	var snap: Dictionary = agent.needs.snapshot()
	for key in _bars.keys():
		_bars[key].value = snap.get(key, 0.0)
	_status_label.text = "Ação: %s | Estado: %s" % [
		str(agent.current_action.get("action", "-")),
		Agent.State.keys()[agent.state]
	]
	var brain_colors := {
		"idle": Color(0.6, 0.6, 0.6),
		"thinking": Color(1.0, 0.8, 0.3),
		"generating": Color(0.4, 0.8, 1.0),
		"executing": Color(0.4, 0.9, 0.5)
	}
	_brain_label.text = "Cérebro: %s" % agent.brain_state
	_brain_label.add_theme_color_override("font_color", brain_colors.get(agent.brain_state, Color.WHITE))

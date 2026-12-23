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
var _mem_panel: PanelContainer
var _mem_box: VBoxContainer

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

	var mem_btn := Button.new()
	mem_btn.text = "Painel de Memória  [M]"
	mem_btn.pressed.connect(_toggle_memory_panel)
	vbox.add_child(mem_btn)

	_build_memory_panel()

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

# ---------------- Painel de Memória ----------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_M:
		_toggle_memory_panel()
		get_viewport().set_input_as_handled()

func _toggle_memory_panel() -> void:
	_mem_panel.visible = not _mem_panel.visible
	if _mem_panel.visible:
		_refresh_memory_panel()

func _build_memory_panel() -> void:
	_mem_panel = PanelContainer.new()
	_mem_panel.set_anchors_preset(Control.PRESET_CENTER)
	_mem_panel.offset_left = -320.0
	_mem_panel.offset_right = 320.0
	_mem_panel.offset_top = -330.0
	_mem_panel.offset_bottom = 330.0
	_mem_panel.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.09, 0.95)
	style.border_color = Color(0.4, 0.7, 0.9, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	_mem_panel.add_theme_stylebox_override("panel", style)
	$UI.add_child(_mem_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mem_panel.add_child(scroll)
	_mem_box = VBoxContainer.new()
	_mem_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_mem_box)

func _mem_section(title: String, color: Color) -> void:
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", color)
	_mem_box.add_child(lbl)
	_mem_box.add_child(HSeparator.new())

func _mem_line(text: String, font_size := 11, color := Color(0.85, 0.85, 0.9)) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	_mem_box.add_child(lbl)

func _fmt_ts(ts: Variant) -> String:
	var t := int(ts)
	if t <= 0:
		return "--:--"
	return "%s %s" % [
		Time.get_date_string_from_unix_time(t).substr(5),
		Time.get_time_string_from_unix_time(t).substr(0, 5)]

func _refresh_memory_panel() -> void:
	for c in _mem_box.get_children():
		c.queue_free()
	if agent == null or agent.memory == null:
		_mem_line("Agente ainda não inicializada.", 12, Color(0.6, 0.6, 0.6))
		return
	var neural = agent._neural
	var researcher = agent.researcher

	# --- 1) Spreading activation (recall_for_agent: lexical + propagação from->to) ---
	_mem_section("ATIVAÇÃO NEURAL — spreading activation", Color(0.5, 0.8, 1.0))
	if neural != null:
		var rec: Dictionary = neural.recall_for_agent(
			agent.needs.snapshot(), agent._last_action_id, agent.memory.active_goals())
		var concepts: Array = rec.get("concepts", [])
		if concepts.is_empty():
			_mem_line("  Nenhum conceito ativado no momento.", 11, Color(0.6, 0.6, 0.6))
		for c in concepts:
			var path: Array = c.get("path", [])
			var hops := path.size() - 1
			var chain := " → ".join(path) if path.size() > 0 else str(c.get("name", "?"))
			var tag := "  [%d sinapse%s]" % [hops, "s" if hops != 1 else ""] if hops >= 2 else ""
			_mem_line("  %.0f%%  %s%s" % [
				float(c.get("activation", 0.0)) * 100.0, chain, tag],
				11, Color(0.75, 0.85, 1.0))
	else:
		_mem_line("  Neural Brain indisponível.", 11, Color(0.8, 0.5, 0.5))

	# --- 2) Conceitos inferidos persistidos ---
	_mem_section("CONCEITOS INFERIDOS (persistidos no save)", Color(1.0, 0.75, 0.4))
	if neural != null:
		var inferred := 0
		for id in neural.concepts.keys():
			var c: Dictionary = neural.concepts[id]
			if str(c.get("origin", "")) in ["inferido", "pesquisa"]:
				inferred += 1
				if inferred <= 10:
					_mem_line("  %s  [%s | conf %.0f%% | %s]" % [
						str(c.get("name", id)), str(c.get("category", "?")),
						float(c.get("confidence", 0.0)) * 100.0,
						_fmt_ts(c.get("created", 0))], 11)
		if inferred == 0:
			_mem_line("  Nenhum conceito inferido ainda — surgem de pesquisas.", 11, Color(0.6, 0.6, 0.6))
		elif inferred > 10:
			_mem_line("  ... e mais %d" % (inferred - 10), 11, Color(0.6, 0.6, 0.6))
		_mem_line("  total: %d" % inferred, 10, Color(0.6, 0.6, 0.6))

	# --- 3) Evidências inferidas ---
	_mem_section("EVIDÊNCIAS INFERIDAS (pesquisa/inferência)", Color(0.9, 0.6, 1.0))
	if neural != null:
		var shown_ev := 0
		for id in neural.synapses.keys():
			var s: Dictionary = neural.synapses[id]
			if str(s.get("origin", "")) == "experiencia":
				continue
			if shown_ev >= 8:
				break
			shown_ev += 1
			var from_name := str(neural.concepts.get(s.get("from", ""), {}).get("name", s.get("from", "?")))
			var to_name := str(neural.concepts.get(s.get("to", ""), {}).get("name", s.get("to", "?")))
			var ev: Array = s.get("evidence", [])
			var last_ev: Dictionary = ev[ev.size() - 1] if ev.size() > 0 else {}
			_mem_line("  %s —%s→ %s   [conf %.0f%% | %d evidências | %s]" % [
				from_name, str(s.get("relation", "?")), to_name,
				float(s.get("confidence", 0.0)) * 100.0, ev.size(),
				str(s.get("origin", "?"))], 11)
			if not last_ev.is_empty():
				_mem_line("      ↳ %s" % str(last_ev.get("research", last_ev.get("query", "evidência"))).left(90),
					10, Color(0.6, 0.6, 0.65))
		if shown_ev == 0:
			_mem_line("  Nenhuma evidência inferida ainda.", 11, Color(0.6, 0.6, 0.6))

	# --- 4) Memórias ---
	_mem_section("MEMÓRIAS (eventos recentes)", Color(0.4, 0.9, 0.6))
	var events: Array = agent.memory.recent_events(10)
	if events.is_empty():
		_mem_line("  Sem eventos registrados.", 11, Color(0.6, 0.6, 0.6))
	for e in events:
		var d: Dictionary = e.get("data", {})
		var detail := JSON.stringify(d).left(80)
		_mem_line("  [%s] %s  %s" % [_fmt_ts(e.get("t", 0)), str(e.get("type", "?")), detail],
			10, Color(0.8, 0.8, 0.85))

	# --- 5) Histórico de pesquisa ---
	_mem_section("HISTÓRICO DE PESQUISA", Color(0.5, 0.9, 0.9))
	if researcher != null and researcher.get("history") != null:
		var hist: Array = researcher.history
		var shown_h := 0
		for i in range(hist.size() - 1, -1, -1):
			if shown_h >= 8:
				break
			shown_h += 1
			var h: Dictionary = hist[i]
			_mem_line("  [%s] %s — %s fontes, %s conceitos%s" % [
				_fmt_ts(h.get("ts", 0)), str(h.get("topic", "?")),
				h.get("sources", 0), h.get("concepts", 0),
				"  (FALHA)" if str(h.get("summary", "")).begins_with("FALHA") else ""], 11)
			if str(h.get("query", "")) != "":
				_mem_line("      query: %s" % str(h["query"]).left(90), 10, Color(0.6, 0.6, 0.65))
			var summ := str(h.get("summary", ""))
			if summ != "" and not summ.begins_with("FALHA"):
				_mem_line("      %s" % summ.left(110), 10, Color(0.65, 0.75, 0.7))
		if hist.is_empty():
			_mem_line("  Nenhuma pesquisa realizada ainda.", 11, Color(0.6, 0.6, 0.6))
	else:
		_mem_line("  Researcher indisponível.", 11, Color(0.8, 0.5, 0.5))

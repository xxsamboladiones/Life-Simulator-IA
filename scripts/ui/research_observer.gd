extends CanvasLayer
class_name ResearchObserver
## RESEARCH OBSERVER — painel em tempo real do que a IA está pesquisando.
## Consome eventos REAIS emitidos por Researcher.research_event.
## Tecla R alterna visibilidade.

var _researcher: Node = null
var _current: Dictionary = {}
var _sources_box: VBoxContainer
var _activity_log: RichTextLabel
var _status_label: Label
var _topic_label: Label
var _query_label: Label
var _stage_label: Label
var _timer_label: Label
var _history_box: VBoxContainer
var _source_labels := {}
var _elapsed := 0.0
var _visible := false

const STAGE_NAMES := {
	"query": "Formulando consulta",
	"reading": "Pesquisando e lendo fontes",
	"extracting": "Extraindo conhecimento",
	"done": "Concluído",
	"failed": "Falhou"
}

func _ready() -> void:
	visible = false
	_build_ui()
	# Researcher é filho da Agent (criado em runtime) — aguarda e conecta
	_try_connect.call_deferred()
	get_tree().node_added.connect(_on_node_added)

func _on_node_added(node: Node) -> void:
	if _researcher == null and node.is_in_group("researcher"):
		_connect_researcher(node)

func _try_connect() -> void:
	var r := get_tree().get_first_node_in_group("researcher")
	if r != null:
		_connect_researcher(r)

func _connect_researcher(r: Node) -> void:
	if _researcher == r:
		return
	_researcher = r
	if not r.research_event.is_connected(_on_research_event):
		r.research_event.connect(_on_research_event)
	if r.get("history") != null:
		_refresh_history(r.history)

func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -400.0
	panel.offset_right = -10.0
	panel.offset_top = 60.0
	panel.offset_bottom = -10.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.09, 0.92)
	style.border_color = Color(0.3, 0.5, 0.8, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	var title := Label.new()
	title.text = "RESEARCH OBSERVER"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.5, 0.8, 1.0))
	vbox.add_child(title)

	_status_label = Label.new()
	_status_label.text = "○ Ocioso"
	vbox.add_child(_status_label)

	_topic_label = Label.new()
	_topic_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_topic_label)

	_query_label = Label.new()
	_query_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_query_label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.95))
	vbox.add_child(_query_label)

	_stage_label = Label.new()
	_stage_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.4))
	vbox.add_child(_stage_label)

	_timer_label = Label.new()
	_timer_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(_timer_label)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var act_title := Label.new()
	act_title.text = "Atividades (reais):"
	vbox.add_child(act_title)
	_activity_log = RichTextLabel.new()
	_activity_log.bbcode_enabled = false
	_activity_log.scroll_following = true
	_activity_log.custom_minimum_size = Vector2(0, 160)
	_activity_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_activity_log)

	var src_title := Label.new()
	src_title.text = "Fontes:"
	vbox.add_child(src_title)
	_sources_box = VBoxContainer.new()
	vbox.add_child(_sources_box)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)
	var hist_title := Label.new()
	hist_title.text = "Histórico:"
	vbox.add_child(hist_title)
	_history_box = VBoxContainer.new()
	vbox.add_child(_history_box)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			_visible = not _visible
			visible = _visible
			get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if not _visible:
		return
	if not _current.is_empty():
		_elapsed += delta
		_timer_label.text = "Decorrido: %.0fs" % _elapsed

func _on_research_event(type: String, data: Dictionary) -> void:
	var time_str := Time.get_time_string_from_unix_time(int(data.get("ts", 0)))
	match type:
		"research_started":
			_current = {"topic": data.get("topic", ""), "sources": {}}
			_elapsed = 0.0
			_status_label.text = "● PESQUISANDO"
			_topic_label.text = "Tema: " + str(data.get("topic", ""))
			_query_label.text = ""
			_stage_label.text = STAGE_NAMES.get("query", "")
			_activity_log.clear()
			_clear_sources()
			_log("[%s] Pesquisa iniciada: %s" % [time_str, data.get("topic", "")])
		"query_generated":
			_current["query"] = data.get("query", "")
			_query_label.text = "Pergunta: " + str(data.get("query", ""))
			_stage_label.text = STAGE_NAMES.get("reading", "")
			_log("[%s] Pergunta formulada: %s" % [time_str, data.get("query", "")])
		"source_found":
			_current["sources"][str(data.get("title", ""))] = "encontrada"
			_add_source_row(data)
			_log("[%s] Fonte encontrada: %s" % [time_str, data.get("title", "")])
		"source_opened":
			_update_source_state(str(data.get("title", "")), "lendo")
			_log("[%s] Lendo: %s" % [time_str, data.get("title", "")])
		"content_read":
			_update_source_state(str(data.get("title", "")), "lida (%s chars)" % data.get("chars", 0))
			_log("[%s] Conteúdo lido: %s (%s chars)" % [time_str, data.get("title", ""), data.get("chars", 0)])
			var excerpt := str(data.get("content", ""))
			if excerpt != "":
				_log("  Trecho: " + excerpt.substr(0, 700).replace("\n", " "))
		"knowledge_extracted":
			_stage_label.text = STAGE_NAMES.get("extracting", "")
			_log("[%s] Conhecimento extraído: %s conceitos, %s relações" % [
				time_str, data.get("concepts", 0), data.get("relations", 0)])
		"research_completed":
			_status_label.text = "✓ CONCLUÍDO"
			_stage_label.text = STAGE_NAMES.get("done", "")
			_log("[%s] Pesquisa concluída: %s fontes, %s conceitos" % [
				time_str, data.get("sources", 0), data.get("concepts", 0)])
			_current = {}
			if _researcher != null and _researcher.get("history") != null:
				_refresh_history(_researcher.history)
		"research_failed":
			_status_label.text = "✗ FALHOU"
			_stage_label.text = STAGE_NAMES.get("failed", "") + ": " + str(data.get("reason", ""))
			_log("[%s] FALHA: %s" % [time_str, data.get("reason", "")])
			_current = {}

func _log(text: String) -> void:
	_activity_log.add_text(text + "\n")

func _clear_sources() -> void:
	for c in _sources_box.get_children():
		c.queue_free()
	_source_labels.clear()

func _add_source_row(data: Dictionary) -> void:
	var hbox := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = "• " + str(data.get("title", ""))
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hbox.add_child(lbl)
	var btn := Button.new()
	btn.text = "Abrir"
	var url := str(data.get("url", ""))
	btn.pressed.connect(func(): OS.shell_open(url))
	hbox.add_child(btn)
	_sources_box.add_child(hbox)
	# estado inicial
	var state_lbl := Label.new()
	state_lbl.text = "   estado: encontrada"
	state_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	state_lbl.add_theme_font_size_override("font_size", 11)
	_sources_box.add_child(state_lbl)
	_source_labels[str(data.get("title", ""))] = state_lbl

func _update_source_state(title: String, state: String) -> void:
	var lbl: Label = _source_labels.get(title)
	if lbl != null:
		lbl.text = "   estado: " + state

func _refresh_history(history: Array) -> void:
	for c in _history_box.get_children():
		c.queue_free()
	var shown := history.slice(maxi(0, history.size() - 6))
	for entry in shown:
		var lbl := Label.new()
		var t := Time.get_time_string_from_unix_time(int(entry.get("ts", 0)))
		lbl.text = "• [%s] %s — %s fontes, %s conceitos" % [
			t, str(entry.get("topic", "")), entry.get("sources", 0), entry.get("concepts", 0)]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 11)
		_history_box.add_child(lbl)

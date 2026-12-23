extends CanvasLayer
class_name NeuralObserver
## NEURAL OBSERVER — visualização real da rede associativa da agente.
## Mostra conceitos, sinapses direcionais, peso, confiança, origem e evidências.
## Tecla N alterna visibilidade.

var _neural: Node = null
var _graph: GraphCanvas
var _detail: VBoxContainer
var _stats_label: Label
var _selected_id := ""
var _visible := false

const ORIGIN_COLORS := {
	"experiencia": Color(0.3, 0.9, 0.4),
	"pesquisa": Color(0.4, 0.6, 1.0),
	"inferido": Color(1.0, 0.7, 0.3)
}
const ORIGIN_NAMES := {
	"experiencia": "experiência",
	"pesquisa": "pesquisa",
	"inferido": "inferido"
}

func _ready() -> void:
	visible = false
	_neural = get_node("/root/Neural")
	if _neural != null and _neural.has_signal("neural_changed"):
		_neural.neural_changed.connect(_on_neural_changed)
	_build_ui()

func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 10.0
	panel.offset_right = 560.0
	panel.offset_top = 60.0
	panel.offset_bottom = -10.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.09, 0.92)
	style.border_color = Color(0.5, 0.4, 0.9, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "NEURAL OBSERVER"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.7, 0.5, 1.0))
	vbox.add_child(title)

	var legend := Label.new()
	legend.text = "● experiência  ● pesquisa  ● inferido   |   clique num nó"
	legend.add_theme_font_size_override("font_size", 11)
	legend.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(legend)

	_stats_label = Label.new()
	_stats_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(_stats_label)

	_graph = GraphCanvas.new()
	_graph.custom_minimum_size = Vector2(520, 300)
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph.neural_observer = self
	vbox.add_child(_graph)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	_detail = VBoxContainer.new()
	_detail.custom_minimum_size = Vector2(0, 140)
	vbox.add_child(_detail)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_N:
			_visible = not _visible
			visible = _visible
			if _visible:
				_refresh()
			get_viewport().set_input_as_handled()

func _on_neural_changed() -> void:
	if _visible:
		_refresh()

func _refresh() -> void:
	if _neural == null:
		return
	_stats_label.text = "conceitos: %d | sinapses: %d" % [
		_neural.concept_count(), _neural.synapse_count()]
	_graph.queue_redraw()
	_refresh_detail()

func select_concept(id: String) -> void:
	_selected_id = id
	_graph.queue_redraw()
	_refresh_detail()

func _refresh_detail() -> void:
	for c in _detail.get_children():
		c.queue_free()
	if _neural == null:
		return
	if _selected_id == "":
		var hint := Label.new()
		hint.text = "Selecione um conceito para ver conexões e evidências."
		hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		_detail.add_child(hint)
		return
	var c: Dictionary = _neural.concepts.get(_selected_id, {})
	if c.is_empty():
		return
	var name_lbl := Label.new()
	name_lbl.text = str(c.get("name", _selected_id))
	name_lbl.add_theme_font_size_override("font_size", 15)
	_detail.add_child(name_lbl)

	var info := Label.new()
	info.text = "categoria: %s | origem: %s | confiança: %.0f%% | ativações: %d | experiências: %d" % [
		c.get("category", "?"), ORIGIN_NAMES.get(c.get("origin", "inferido"), c.get("origin", "?")),
		float(c.get("confidence", 0)) * 100.0,
		int(c.get("activations", 0)), int(c.get("experiences", 0))]
	info.add_theme_font_size_override("font_size", 11)
	_detail.add_child(info)

	var conns_title := Label.new()
	conns_title.text = "Conexões:"
	conns_title.add_theme_font_size_override("font_size", 12)
	_detail.add_child(conns_title)

	var shown := 0
	for id in _neural.synapses.keys():
		var s: Dictionary = _neural.synapses[id]
		if s["from"] != _selected_id and s["to"] != _selected_id:
			continue
		if shown >= 6:
			break
		shown += 1
		var direction := "→" if s["from"] == _selected_id else "←"
		var other_id: String = s["to"] if s["from"] == _selected_id else s["from"]
		var other: Dictionary = _neural.concepts.get(other_id, {})
		var line := Label.new()
		line.text = "%s %s %s   [conf %.0f%% | peso %.2f | reforços %d | %s]" % [
			direction, s["relation"], str(other.get("name", other_id)),
			float(s["confidence"]) * 100.0, float(s["weight"]),
			int(s["reinforcements"]), ORIGIN_NAMES.get(s["origin"], s["origin"])]
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_theme_font_size_override("font_size", 11)
		_detail.add_child(line)
		# evidências mais recentes
		var ev: Array = s.get("evidence", [])
		if ev.size() > 0:
			var last_ev: Dictionary = ev[ev.size() - 1]
			var ev_lbl := Label.new()
			ev_lbl.text = "    evidência: Δ%s=%.2f via '%s' (%s)" % [
				str(last_ev.get("action", "?")), float(last_ev.get("delta", 0.0)),
				str(last_ev.get("action", "?")), Time.get_time_string_from_unix_time(int(last_ev.get("ts", 0)))]
			ev_lbl.add_theme_font_size_override("font_size", 10)
			ev_lbl.add_theme_color_override("font_color", Color(0.55, 0.55, 0.6))
			_detail.add_child(ev_lbl)

# ---------------- Canvas de desenho do grafo ----------------

class GraphCanvas extends Control:
	var neural_observer: NeuralObserver
	var _positions := {}

	func _draw() -> void:
		if neural_observer == null or neural_observer._neural == null:
			return
		var neural = neural_observer._neural
		var concepts: Dictionary = neural.concepts
		var synapses: Dictionary = neural.synapses
		if concepts.is_empty():
			var font := get_theme_default_font()
			draw_string(font, Vector2(20, 40), "Nenhum conceito ainda.\nA agente aprende com experiências reais.",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.6, 0.6, 0.6))
			return
		var center := size / 2.0
		var radius := minf(size.x, size.y) * 0.36
		_positions.clear()
		var ids := concepts.keys()
		var n := ids.size()
		for i in n:
			var angle := TAU * float(i) / float(maxi(n, 1)) - PI / 2.0
			_positions[ids[i]] = center + Vector2(cos(angle), sin(angle)) * radius
		# arestas
		for id in synapses.keys():
			var s: Dictionary = synapses[id]
			var a = _positions.get(s["from"])
			var b = _positions.get(s["to"])
			if a == null or b == null:
				continue
			var oc: Color = neural_observer.ORIGIN_COLORS.get(s.get("origin", "inferido"), Color.GRAY)
			oc.a = 0.25 + 0.65 * float(s["confidence"])
			var w := 1.0 + float(s["weight"]) * 3.0
			draw_line(a, b, oc, w)
			# seta simples na direção
			var dir: Vector2 = (b - a).normalized()
			var tip: Vector2 = a.lerp(b, 0.68)
			var base: Vector2 = tip - dir * (7.0 + w)
			var perp := Vector2(-dir.y, dir.x) * (3.5 + w)
			var arrow := PackedVector2Array([tip, base + perp, base - perp])
			draw_colored_polygon(arrow, oc)
		# nós
		var font := get_theme_default_font()
		for id in _positions.keys():
			var c: Dictionary = concepts[id]
			var pos: Vector2 = _positions[id]
			var oc: Color = neural_observer.ORIGIN_COLORS.get(c.get("origin", "inferido"), Color.GRAY)
			var r := 8.0 + minf(float(c.get("activations", 0)), 10) * 0.5
			if id == neural_observer._selected_id:
				draw_arc(pos, r + 5.0, 0, TAU, 24, Color.WHITE, 2.0)
			draw_circle(pos, r, oc)
			var label := str(c.get("name", id))
			if label.length() > 14:
				label = label.substr(0, 13) + "…"
			var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
			draw_string(font, pos + Vector2(-ts.x / 2.0, r + 13.0), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.85, 0.85))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var closest := ""
			var best := 18.0
			for id in _positions.keys():
				var d: float = (_positions[id] as Vector2).distance_to(event.position)
				if d < best:
					best = d
					closest = id
			if closest != "":
				neural_observer.select_concept(closest)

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
var _log_buf: Array[String] = []
const MAX_LOG_LINES := 50
var _last_thought := ""
var _mem_panel: PanelContainer
var _mem_box: VBoxContainer
var _mem_scroll: ScrollContainer
var _mem_refresh_accum := 0.0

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
	_log_buf.append("[%s] %s -> %s" % [_world.clock_string(), a, t])
	if _log_buf.size() > MAX_LOG_LINES:
		_log_buf.pop_front()
	_log.clear()
	for line in _log_buf:
		_log.add_text(line + "\n")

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
	_log.scroll_active = true
	_log.custom_minimum_size = Vector2(280, 120)
	_log.fit_content = false
	_log.add_theme_color_override("default_color", Color(0.55, 0.75, 0.95))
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
	# auto-refresh do painel de memória a cada 3s (preserva a posição do scroll)
	if _mem_panel != null and _mem_panel.visible:
		_mem_refresh_accum += _delta
		if _mem_refresh_accum >= 3.0:
			_mem_refresh_accum = 0.0
			var scroll_pos := _mem_scroll.scroll_vertical
			_refresh_memory_panel()
			_mem_scroll.scroll_vertical = scroll_pos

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
	_mem_scroll = scroll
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

const ORIGIN_PT := {
	"experiencia": "experiência",
	"pesquisa": "pesquisa",
	"inferido": "inferido"
}
const ORIGIN_CLR := {
	"experiencia": Color(0.4, 0.9, 0.5),
	"pesquisa": Color(0.45, 0.65, 1.0),
	"inferido": Color(1.0, 0.72, 0.35)
}

func _origin_name(o: Variant) -> String:
	return str(ORIGIN_PT.get(str(o), o))

func _fmt_event(e: Dictionary) -> String:
	var d: Dictionary = e.get("data", {})
	match str(e.get("type", "")):
		"thought":
			return "[pensamento] " + str(d.get("text", ""))
		"decision":
			return "-> %s em %s (%ss)" % [
				str(d.get("action", "?")), str(d.get("target", "?")),
				snappedf(float(d.get("duration", 0.0)), 0.1)]
		"fallback_decision":
			return "[fallback] %s (urgente: %s)" % [
				str(d.get("action", "?")), str(d.get("urgent_need", "?"))]
		"invalid_decision":
			return "[inválida] %s->%s" % [
				str(d.get("action", "?")).left(30), str(d.get("target", "?")).left(20)]
		"decision_adjusted":
			return "[ajuste] %s->observe (energy %.2f)" % [
				str(d.get("requested", "?")), float(d.get("energy", 0.0))]
		"reflex":
			return "[REFLEXO] %s" % str(d.get("reason", "?"))
		"sleep":
			return "[sono] energia final %.2f" % float(d.get("energy_gained", 0.0))
		"exercise":
			return "[exercício] condicionamento %.2f" % float(d.get("conditioning", 0.0))
		"research_done":
			return "[pesquisa] '%s' — %s fontes, %s conceitos" % [
				str(d.get("topic", "?")), d.get("sources", 0), d.get("concepts", 0)]
		"research_failed":
			return "[pesquisa falhou] %s (%s)" % [
				str(d.get("topic", "?")), str(d.get("error", "?"))]
		"research_notes":
			return "[notas de pesquisa]"
		"observe":
			return "[observou] %s objetos" % d.get("objects_seen", 0)
		"idle":
			return "[parada]"
		"sit":
			return "[sentou]"
		"spawn":
			return "[spawn] pos %s" % str(d.get("pos", "?"))
	return "· " + JSON.stringify(d).left(90)

func _fmt_evidence(ev: Dictionary) -> String:
	var t := _fmt_ts(ev.get("ts", 0))
	if ev.has("delta"):
		return "[%s] %s→%s %ss: Δ%+.2f%s" % [
			t, str(ev.get("action", "?")), str(ev.get("target", "?")),
			snappedf(float(ev.get("duration", 0.0)), 0.1),
			float(ev.get("delta", 0.0)),
			"  objetivo:'%s'" % str(ev.get("goal", "")) if str(ev.get("goal", "")) != "" else ""]
	var parts := []
	for k in ["research", "query", "topic"]:
		if str(ev.get(k, "")) != "":
			parts.append("%s='%s'" % [k, str(ev[k]).left(60)])
	return "[%s] %s" % [t, " ".join(parts) if parts.size() > 0 else JSON.stringify(ev).left(80)]

func _refresh_memory_panel() -> void:
	for c in _mem_box.get_children():
		c.queue_free()
	if agent == null or agent.memory == null:
		_mem_line("Agente ainda não inicializada.", 12, Color(0.6, 0.6, 0.6))
		return
	var neural = agent._neural
	var researcher = agent.researcher
	var mem: Memory = agent.memory

	# ================= ESTADO ATUAL =================
	_mem_section("ESTADO ATUAL", Color(0.9, 0.9, 0.95))
	var snap: Dictionary = agent.needs.snapshot()
	var need_parts := PackedStringArray()
	for k in snap.keys():
		need_parts.append("%s=%.2f" % [k, float(snap[k])])
	_mem_line("necessidades: " + "  ".join(need_parts), 11)
	_mem_line("ação: %s → %s | estado: %s | cérebro: %s | última: %s" % [
		str(agent.current_action.get("action", "-")),
		str(agent.current_action.get("target", "-")),
		Agent.State.keys()[agent.state], agent.brain_state,
		str(agent._last_action_id)], 11, Color(0.8, 0.85, 0.95))
	_mem_line("objetivos ativos: %s" % (
		", ".join(mem.active_goals()) if mem.active_goals().size() > 0 else "nenhum"),
		11, Color(0.9, 0.8, 0.5))

	# ================= SAÚDE DA REDE + AUTO-TESTE =================
	if neural != null:
		_mem_section("SAÚDE DA REDE", Color(0.55, 0.9, 0.7))
		var audit: Dictionary = neural.audit_network()
		var origins: Dictionary = audit.get("origins", {})
		_mem_line("conceitos: %d | sinapses: %d | componentes: %d | isolados: %d | fracas: %d | peso médio: %.2f" % [
			int(audit.get("concepts", 0)), int(audit.get("synapses", 0)),
			int(audit.get("components", 0)), int(audit.get("isolated", 0)),
			int(audit.get("weak", 0)), float(audit.get("avg_weight", 0.0))], 10)
		_mem_line("sinapses por origem: experiência=%d pesquisa=%d inferido=%d" % [
			int(origins.get("experiencia", 0)), int(origins.get("pesquisa", 0)),
			int(origins.get("inferido", 0))], 10, Color(0.6, 0.7, 0.85))
		var tst: Dictionary = neural.last_self_test
		if tst.is_empty():
			_mem_line("auto-teste de recall: ainda não executado", 10, Color(0.6, 0.6, 0.6))
		else:
			_mem_line("auto-teste de recall: %d/%d caminhos alternativos (%.0f%%) — %s" % [
				int(tst.get("passed", 0)), int(tst.get("tested", 0)),
				float(tst.get("accuracy", 0.0)) * 100.0, _fmt_ts(tst.get("ts", 0))],
				10, Color(0.55, 0.9, 0.7) if float(tst.get("accuracy", 0.0)) >= 0.4 else Color(0.95, 0.6, 0.4))

	# ================= 1) SPREADING ACTIVATION =================
	_mem_section("ATIVAÇÃO NEURAL — spreading activation (from→to, até 3 saltos)", Color(0.5, 0.8, 1.0))
	if neural != null:
		var seeds: Array = []
		for need in snap.keys():
			var v := float(snap[need])
			var badness := v if need in ["boredom", "curiosity"] else (1.0 - v)
			if badness > 0.45:
				seeds.append("%s(%.2f)" % [need, badness])
		if agent._last_action_id != "":
			seeds.append("última:%s" % agent._last_action_id)
		for g in mem.active_goals():
			seeds.append("goal:%s" % str(g).left(30))
		_mem_line("sementes: %s" % (" ".join(seeds) if seeds.size() > 0 else "nenhuma"),
			10, Color(0.6, 0.7, 0.85))
		# readonly: observar o painel não pode alterar a rede (sem side-effects)
		var rec: Dictionary = neural.recall_for_agent(
			snap, agent._last_action_id, mem.active_goals(), 6, true)
		var concepts: Array = rec.get("concepts", [])
		var relations: Array = rec.get("relations", [])
		if concepts.is_empty():
			_mem_line("  Nenhum conceito ativado.", 11, Color(0.6, 0.6, 0.6))
		for c in concepts:
			var path: Array = c.get("path", [])
			var hops := path.size() - 1
			var chain := " → ".join(path) if path.size() > 0 else str(c.get("name", "?"))
			var tag := "  ◆%d sinapse%s" % [hops, "s" if hops != 1 else ""] if hops >= 2 else ""
			_mem_line("  %.0f%%  %s%s   [conf %.0f%% | %s]" % [
				float(c.get("activation", 0.0)) * 100.0, chain, tag,
				float(c.get("confidence", 0.0)) * 100.0,
				str(c.get("category", "?"))], 11, Color(0.75, 0.85, 1.0))
		if relations.size() > 0:
			_mem_line("  relações ativadas:", 10, Color(0.6, 0.7, 0.85))
			for r in relations.slice(0, 8):
				_mem_line("    %s —%s→ %s  [act %.2f | conf %.0f%% | %s]" % [
					str(r.get("from", "?")), str(r.get("relation", "?")),
					str(r.get("to", "?")), float(r.get("activation", 0.0)),
					float(r.get("confidence", 0.0)) * 100.0,
					_origin_name(r.get("origin", "?"))],
					10, ORIGIN_CLR.get(str(r.get("origin", "")), Color(0.7, 0.7, 0.7)))
	else:
		_mem_line("  Neural Brain indisponível.", 11, Color(0.8, 0.5, 0.5))

	# ================= 2) CONCEITOS =================
	_mem_section("CONCEITOS (rede neural completa)", Color(0.7, 0.6, 1.0))
	if neural != null:
		var by_origin := {"experiencia": 0, "pesquisa": 0, "inferido": 0}
		var sorted_ids: Array = neural.concepts.keys()
		sorted_ids.sort()
		for id in sorted_ids:
			var c: Dictionary = neural.concepts[id]
			var o := str(c.get("origin", "inferido"))
			by_origin[o] = int(by_origin.get(o, 0)) + 1
			var desc := str(c.get("description", ""))
			_mem_line("  %s %s  [%s | conf %.0f%% | ativ %d | exp %d | %s]%s" % [
				str(c.get("name", id)), "" if desc == "" else "— " + desc.left(60),
				str(c.get("category", "?")), float(c.get("confidence", 0.0)) * 100.0,
				int(c.get("activations", 0)), int(c.get("experiences", 0)),
				_fmt_ts(c.get("last_seen", c.get("created", 0))),
				"  ◈" + _origin_name(o) if o != "experiencia" else ""],
				11, ORIGIN_CLR.get(o, Color(0.75, 0.75, 0.8)))
		var origin_parts := PackedStringArray()
		for k in by_origin.keys():
			origin_parts.append("%s:%d" % [k, int(by_origin[k])])
		_mem_line("  totais: %d conceitos (%s) | %d sinapses" % [
			neural.concepts.size(), "  ".join(origin_parts), neural.synapses.size()],
			10, Color(0.6, 0.6, 0.65))

	# ================= 3) SINAPSES + EVIDÊNCIAS =================
	_mem_section("SINAPSES E EVIDÊNCIAS", Color(0.9, 0.6, 1.0))
	if neural != null:
		var syn_list: Array = []
		for id in neural.synapses.keys():
			syn_list.append(neural.synapses[id])
		syn_list.sort_custom(func(a, b): return float(a.get("confidence", 0)) > float(b.get("confidence", 0)))
		var shown_s := 0
		for s in syn_list:
			if shown_s >= 12:
				break
			shown_s += 1
			var o := str(s.get("origin", "inferido"))
			var from_name := str(neural.concepts.get(s.get("from", ""), {}).get("name", s.get("from", "?")))
			var to_name := str(neural.concepts.get(s.get("to", ""), {}).get("name", s.get("to", "?")))
			_mem_line("  %s —%s→ %s   [conf %.0f%% | peso %.2f | reforços %d | %s]" % [
				from_name, str(s.get("relation", "?")), to_name,
				float(s.get("confidence", 0.0)) * 100.0, float(s.get("weight", 0.0)),
				int(s.get("reinforcements", 0)), _origin_name(o)],
				11, ORIGIN_CLR.get(o, Color(0.75, 0.75, 0.8)))
			var ev: Array = s.get("evidence", [])
			var ev_start := maxi(0, ev.size() - 3)  # até 3 evidências mais recentes
			for i in range(ev_start, ev.size()):
				_mem_line("      ↳ " + _fmt_evidence(ev[i]), 10, Color(0.6, 0.6, 0.65))
		if neural.synapses.is_empty():
			_mem_line("  Nenhuma sinapse ainda.", 11, Color(0.6, 0.6, 0.6))

	# ================= 4) CONHECIMENTO / OBJETIVOS / PREFERÊNCIAS =================
	_mem_section("CONHECIMENTO, OBJETIVOS E PREFERÊNCIAS", Color(0.5, 0.9, 0.9))
	if mem.knowledge.size() == 0 and mem.active_goals().is_empty() and mem.preferences.is_empty():
		_mem_line("  Vazio por enquanto.", 11, Color(0.6, 0.6, 0.6))
	for topic in mem.knowledge.keys():
		var k: Dictionary = mem.knowledge[topic]
		_mem_line("  [conhecimento] %s (conf %.0f%%): %s" % [
			str(topic), float(k.get("confidence", 0.0)) * 100.0,
			str(k.get("findings", "")).left(100)], 11, Color(0.7, 0.9, 0.85))
	for g in mem.goals:
		_mem_line("  %s objetivo: %s" % [
			"[done]" if str(g.get("status")) == "done" else "[active]",
			str(g.get("text", "?"))], 11,
			Color(0.5, 0.9, 0.5) if str(g.get("status")) == "done" else Color(0.9, 0.8, 0.4))
	if mem.preferences.size() > 0:
		var prefs := PackedStringArray()
		for a in mem.preferences.keys():
			prefs.append("%s=%.2f" % [a, float(mem.preferences[a])])
		_mem_line("  preferências: %s" % "  ".join(prefs), 10, Color(0.7, 0.7, 0.75))

	# ================= 5) MEMÓRIAS =================
	_mem_section("MEMÓRIAS (eventos recentes)", Color(0.4, 0.9, 0.6))
	var events: Array = mem.recent_events(15)
	if events.is_empty():
		_mem_line("  Sem eventos registrados.", 11, Color(0.6, 0.6, 0.6))
	for e in events:
		_mem_line("  [%s] %s" % [_fmt_ts(e.get("t", 0)), _fmt_event(e)],
			10, Color(0.8, 0.8, 0.85))
	_mem_line("  (%d eventos no total)" % mem.events.size(), 9, Color(0.5, 0.5, 0.55))

	# ================= 6) HISTÓRICO DE PESQUISA =================
	_mem_section("HISTÓRICO DE PESQUISA", Color(0.5, 0.9, 0.9))
	if researcher != null and researcher.get("history") != null:
		var hist: Array = researcher.history
		var shown_h := 0
		for i in range(hist.size() - 1, -1, -1):
			if shown_h >= 10:
				break
			shown_h += 1
			var h: Dictionary = hist[i]
			var failed := str(h.get("summary", "")).begins_with("FALHA")
			_mem_line("  [%s] %s — %s fontes, %s conceitos, %s relações%s" % [
				_fmt_ts(h.get("ts", 0)), str(h.get("topic", "?")),
				h.get("sources", 0), h.get("concepts", 0), h.get("relations", 0),
				"  [FALHA]" if failed else ""], 11,
				Color(0.9, 0.5, 0.5) if failed else Color(0.85, 0.9, 0.95))
			if str(h.get("query", "")) != "":
				_mem_line("      query: %s" % str(h["query"]), 10, Color(0.6, 0.6, 0.65))
			var summ := str(h.get("summary", ""))
			if summ != "":
				_mem_line("      %s" % summ, 10, Color(0.65, 0.75, 0.7))
		if hist.is_empty():
			_mem_line("  Nenhuma pesquisa realizada ainda.", 11, Color(0.6, 0.6, 0.6))
		else:
			_mem_line("  (%d pesquisas no total)" % hist.size(), 9, Color(0.5, 0.5, 0.55))
	else:
		_mem_line("  Researcher indisponível.", 11, Color(0.8, 0.5, 0.5))

extends Node
class_name Memory
## Memória da agente: eventos, conhecimento, objetivos e preferências.
## Persistida em user://memory/ via Database (JSON).

signal memory_changed

var events: Array = []               # [{"t": timestamp, "type": ..., "data": {...}}]
var knowledge: Dictionary = {}       # topic -> {"findings": str, "confidence": float, "ts": float}
var goals: Array = []                # [{"text": str, "status": "active"|"done", "created": float}]
var preferences: Dictionary = {}     # action_id -> score float

var _events_capacity := 400
var _save_timer := 0.0
var _save_interval := 20.0
var _db  # autoload /root/Database

func _ready() -> void:
	_db = get_node("/root/Database")
	var f := FileAccess.open("res://data/agent_config.json", FileAccess.READ)
	if f:
		var cfg = JSON.parse_string(f.get_as_text())
		f.close()
		if cfg is Dictionary:
			if cfg.has("memory"):
				_events_capacity = int(cfg["memory"].get("events_capacity", 400))
			if cfg.has("persistence"):
				_save_interval = float(cfg["persistence"].get("autosave_interval", 20.0))
	load_data()

func _process(delta: float) -> void:
	_save_timer += delta
	if _save_timer >= _save_interval:
		_save_timer = 0.0
		save_data()
	# preferências derivadas de eventos pontuais decaem para 0 (~1h meia-vida),
	# evitando que um viés antigo (ex.: sleep=0.95) prenda a agente num loop
	for k in preferences.keys():
		preferences[k] = lerpf(float(preferences[k]), 0.0, minf(1.0, delta * 0.0002))

# ---------- Eventos ----------

## Chave de similaridade para pensamentos: prefixo normalizado. O modelo
## repete a mesma ideia com pequenas variações no final ("descanso." vs
## "descans." vs "...ligeira") — o prefixo captura a âncora sem depender
## de match exato.
func _thought_key(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text.substr(i, 1).to_lower()
		var code := c.unicode_at(0)
		var is_alnum := (code >= 97 and code <= 122) or (code >= 48 and code <= 57)
		if is_alnum:
			out += c
		elif out != "" and not out.ends_with(" "):
			out += " "
	return out.strip_edges().substr(0, 100)

func add_event(type: String, data: Dictionary = {}) -> void:
	# evita echo chamber: pensamento repetido dentro dos últimos 10 não entra
	if type == "thought":
		var key := _thought_key(str(data.get("text", "")))
		var checked := 0
		for i in range(events.size() - 1, -1, -1):
			var e: Dictionary = events[i]
			if str(e.get("type", "")) == "thought":
				if _thought_key(str(e.get("data", {}).get("text", ""))) == key:
					return
				checked += 1
				if checked >= 10:
					break
	events.append({
		"t": Time.get_unix_time_from_system(),
		"type": type,
		"data": data
	})
	if events.size() > _events_capacity:
		events.pop_front()
	memory_changed.emit()

func recent_events(n: int = 12) -> Array:
	return events.slice(max(0, events.size() - n))

# ---------- Conhecimento ----------

func add_knowledge(topic: String, findings: String, confidence := 0.7) -> void:
	knowledge[topic] = {
		"findings": findings,
		"confidence": confidence,
		"ts": Time.get_unix_time_from_system()
	}
	memory_changed.emit()

func knowledge_topics() -> Array:
	return knowledge.keys()

# ---------- Objetivos ----------

func add_goal(text: String) -> void:
	for g in goals:
		if g["text"] == text and g["status"] == "active":
			return
	goals.append({"text": text, "status": "active", "created": Time.get_unix_time_from_system()})
	memory_changed.emit()

func complete_goal(text: String) -> void:
	for g in goals:
		if g["text"] == text:
			g["status"] = "done"
	memory_changed.emit()

func active_goals() -> Array:
	var out := []
	for g in goals:
		if g["status"] == "active":
			out.append(g["text"])
	return out

# ---------- Preferências ----------

func reinforce(action_id: String, delta := 0.1) -> void:
	preferences[action_id] = clampf(float(preferences.get(action_id, 0.0)) + delta, -1.0, 1.0)

# ---------- Resumo para prompt ----------

## Eventos de mecânica interna não vão para o prompt: mostram ao modelo
## pedidos que foram BLOQUEADOS (ex.: "requested":"sleep"), o que ecoa
## a própria intenção e alimenta loops de decisão.
const HIDE_FROM_PROMPT := ["decision_adjusted", "loop_broken", "invalid_decision"]

func summarize(recent_n: int = 12) -> Dictionary:
	var visible: Array = []
	for e in recent_events(recent_n):
		var etype := str(e.get("type", ""))
		if HIDE_FROM_PROMPT.has(etype):
			continue
		# pensamentos longos são o maior peso do prompt: trunca para ~180
		# chars (o texto integral continua nos eventos/painel)
		if etype == "thought":
			var c: Dictionary = e.duplicate(true)
			var t := str(c.get("data", {}).get("text", ""))
			if t.length() > 180:
				c["data"]["text"] = t.substr(0, 180) + "…"
			visible.append(c)
		else:
			visible.append(e)
	return {
		"recent_events": visible,
		"active_goals": active_goals(),
		"knowledge_topics": knowledge_topics(),
		"action_preferences": preferences.duplicate()
	}

# ---------- Persistência ----------

func save_data() -> void:
	var data := {
		"events": events,
		"knowledge": knowledge,
		"goals": goals,
		"preferences": preferences
	}
	_db.save_json("agent_memory", data)

func load_data() -> void:
	var data = _db.load_json("agent_memory")
	if data is Dictionary:
		events = data.get("events", [])
		knowledge = data.get("knowledge", {})
		goals = data.get("goals", [])
		preferences = data.get("preferences", {})
		_dedupe_events()

## Remove pensamentos duplicados dentro de uma janela dos últimos 10
## (echo de sessões antigas onde o modelo repetia a mesma ideia).
func _dedupe_events() -> void:
	var out: Array = []
	var recent_keys: Array = []
	for e in events:
		if e is Dictionary and str(e.get("type", "")) == "thought":
			var key := _thought_key(str(e.get("data", {}).get("text", "")))
			if key in recent_keys:
				continue
			recent_keys.append(key)
			if recent_keys.size() > 10:
				recent_keys.pop_front()
		out.append(e)
	events = out

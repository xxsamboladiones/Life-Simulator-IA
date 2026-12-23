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

# ---------- Eventos ----------

func add_event(type: String, data: Dictionary = {}) -> void:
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

func summarize(recent_n: int = 12) -> Dictionary:
	return {
		"recent_events": recent_events(recent_n),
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

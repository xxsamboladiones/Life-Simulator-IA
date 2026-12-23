extends Node
class_name NeuralBrain
## Cérebro associativo da agente: conceitos, sinapses direcionais,
## confiança, reforço e contradição — tudo persistido em JSON.
##
## Aprendizado acontece a partir de EXPERIÊNCIAS REAIS (antes/depois das
## necessidades) e de EXTRAÇÕES do Ollama (origem "pesquisa"/"inferido").
## Nenhuma relação é pré-carregada: tudo nasce de evidência observada.

signal neural_changed

const SAVE_PATH := "user://data/neural_brain.json"
const NEEDS := {
	"energy": "Energia",
	"boredom": "Tédio",
	"curiosity": "Curiosidade",
	"conditioning": "Condicionamento",
	"wellbeing": "Bem-estar"
}
## Semântica por NECESSIDADE (genérica, não por ação): direção do delta -> relação.
const REL := {
	"energy": {"up": "recupera", "down": "consome"},
	"boredom": {"up": "aumenta", "down": "reduz"},
	"curiosity": {"up": "desperta", "down": "saci"},
	"conditioning": {"up": "melhora", "down": "reduz"},
	"wellbeing": {"up": "melhora", "down": "reduz"}
}
const DELTA_MIN := 0.01
const EVIDENCE_CAP := 20
const HISTORY_CAP := 50
const CONFIDENCE_MAX := 0.95
const CONFIDENCE_MIN := 0.05

var concepts := {}    # id -> concept
var synapses := {}    # id -> synapse
var save_path := SAVE_PATH

var _action_labels := {}

func _ready() -> void:
	load_data()

# ---------------- Conceitos ----------------

func _slug(name: String) -> String:
	return name.to_lower().strip_edges().replace(" ", "_")

func _origin_rank(origin: String) -> int:
	match origin:
		"experiencia": return 3
		"pesquisa": return 2
		_: return 1

func ensure_concept(name: String, category := "conceito", origin := "experiencia", desc := "") -> Dictionary:
	var id := _slug(name)
	var now := Time.get_unix_time_from_system()
	if concepts.has(id):
		var c: Dictionary = concepts[id]
		c["last_seen"] = now
		if _origin_rank(origin) > _origin_rank(str(c.get("origin", "inferido"))):
			c["origin"] = origin
		if desc != "" and str(c.get("description", "")) == "":
			c["description"] = desc
		return c
	var c := {
		"id": id, "name": name, "description": desc, "category": category,
		"activations": 0, "experiences": 0, "confidence": 0.5,
		"created": now, "updated": now, "last_seen": now, "origin": origin
	}
	concepts[id] = c
	neural_changed.emit()
	return c

func concept_count() -> int:
	return concepts.size()

func synapse_count() -> int:
	return synapses.size()

# ---------------- Aprendizado por experiência ----------------

func _action_label(action_id: String) -> String:
	if _action_labels.is_empty():
		_load_action_labels()
	return str(_action_labels.get(action_id, action_id.capitalize()))

func _load_action_labels() -> void:
	var f := FileAccess.open("res://data/actions.json", FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if data is Dictionary:
		for a in data.get("actions", []):
			_action_labels[str(a.get("id", ""))] = str(a.get("label", a.get("id", "")))

## Registra uma experiência real: ação executada + necessidades antes/depois.
## Deriva relações APENAS dos deltas observados. Retorna resumo do aprendizado.
func learn_experience(action_id: String, target: String, duration: float,
		before: Dictionary, after: Dictionary, goal: Variant = null) -> Dictionary:
	var now := Time.get_unix_time_from_system()
	var touched_concepts: Array = []
	var touched_synapses: Array = []

	var act := ensure_concept(_action_label(action_id), "acao", "experiencia")
	act["experiences"] = int(act.get("experiences", 0)) + 1
	touched_concepts.append(act["id"])

	for need in NEEDS.keys():
		var b := float(before.get(need, 0.5))
		var a := float(after.get(need, 0.5))
		var d := a - b
		if absf(d) < DELTA_MIN:
			continue
		var nc := ensure_concept(NEEDS[need], "necessidade", "experiencia")
		touched_concepts.append(nc["id"])
		var rel: String = REL[need]["up" if d > 0.0 else "down"]
		var sig := clampf(absf(d) / 0.2, 0.2, 1.0)
		var evidence := {
			"ts": now, "delta": snappedf(d, 0.001), "action": action_id,
			"target": target, "duration": snappedf(duration, 0.1),
			"goal": str(goal) if goal != null else ""
		}
		var syn := _upsert_synapse(act["id"], nc["id"], rel, evidence, sig, "experiencia")
		touched_synapses.append(syn["id"])
		_contradict(act["id"], nc["id"], syn["id"], now)

	save_data()
	neural_changed.emit()
	return {"concepts": touched_concepts, "synapses": touched_synapses}

func _upsert_synapse(from_id: String, to_id: String, relation: String,
		evidence: Dictionary, sig: float, origin: String) -> Dictionary:
	var id := "%s>%s>%s" % [from_id, to_id, relation]
	var now := Time.get_unix_time_from_system()
	if synapses.has(id):
		var s: Dictionary = synapses[id]
		s["confidence"] = minf(CONFIDENCE_MAX, float(s["confidence"]) + 0.06 * sig)
		s["weight"] = minf(1.0, float(s["weight"]) + 0.05 * sig)
		s["reinforcements"] = int(s["reinforcements"]) + 1
		s["evidence"].append(evidence)
		if s["evidence"].size() > EVIDENCE_CAP:
			s["evidence"] = s["evidence"].slice(s["evidence"].size() - EVIDENCE_CAP)
		s["history"].append({"ts": now, "op": "reinforce", "sig": sig})
		if s["history"].size() > HISTORY_CAP:
			s["history"] = s["history"].slice(s["history"].size() - HISTORY_CAP)
		s["updated"] = now
		s["last_seen"] = now
		if _origin_rank(origin) > _origin_rank(str(s.get("origin", "inferido"))):
			s["origin"] = origin
		return s
	var s := {
		"id": id, "from": from_id, "to": to_id, "relation": relation,
		"weight": 0.3 + 0.3 * sig, "confidence": 0.3 + 0.25 * sig,
		"reinforcements": 1, "evidence": [evidence],
		"history": [{"ts": now, "op": "created", "sig": sig}],
		"origin": origin, "created": now, "updated": now, "last_seen": now
	}
	synapses[id] = s
	return s

## Evidência contrária no mesmo par (ação -> necessidade) reduz confiança
## das outras relações daquele par sem apagá-las.
func _contradict(from_id: String, to_id: String, keep_id: String, now: float) -> void:
	for id in synapses.keys():
		var s: Dictionary = synapses[id]
		if s["id"] == keep_id:
			continue
		if s["from"] == from_id and s["to"] == to_id:
			s["confidence"] = maxf(CONFIDENCE_MIN, float(s["confidence"]) - 0.08)
			s["history"].append({"ts": now, "op": "contradiction"})
			if s["history"].size() > HISTORY_CAP:
				s["history"] = s["history"].slice(s["history"].size() - HISTORY_CAP)

# ---------------- Aprendizado via Ollama (pesquisa/inferência) ----------------

func add_inferred_concept(name: String, category := "conceito", desc := "", origin := "inferido") -> Dictionary:
	var existed := concepts.has(_slug(name))
	var concept := ensure_concept(name, category, origin, desc)
	if not existed:
		save_data()
		neural_changed.emit()
	return concept

func add_inferred_synapse(from_name: String, to_name: String, relation: String,
		confidence := 0.4, evidence := {}, origin := "inferido") -> Dictionary:
	var from_c := ensure_concept(from_name, "conceito", origin)
	var to_c := ensure_concept(to_name, "conceito", origin)
	var id := "%s>%s>%s" % [from_c["id"], to_c["id"], relation]
	var now := Time.get_unix_time_from_system()
	evidence["ts"] = now
	if synapses.has(id):
		var s: Dictionary = synapses[id]
		s["confidence"] = minf(0.9, float(s["confidence"]) + 0.02)
		s["evidence"].append(evidence)
		if s["evidence"].size() > EVIDENCE_CAP:
			s["evidence"] = s["evidence"].slice(s["evidence"].size() - EVIDENCE_CAP)
		s["updated"] = now
		s["last_seen"] = now
		if _origin_rank(origin) > _origin_rank(str(s.get("origin", "inferido"))):
			s["origin"] = origin
		s["history"].append({"ts": now, "op": "reinforce", "sig": 0.2})
		if s["history"].size() > HISTORY_CAP:
			s["history"] = s["history"].slice(s["history"].size() - HISTORY_CAP)
		save_data()
		neural_changed.emit()
		return s
	var s := {
		"id": id, "from": from_c["id"], "to": to_c["id"], "relation": relation,
		"weight": 0.25, "confidence": confidence, "reinforcements": 0,
		"evidence": [evidence], "history": [{"ts": now, "op": "inferred"}],
		"origin": origin, "created": now, "updated": now, "last_seen": now
	}
	synapses[id] = s
	save_data()
	neural_changed.emit()
	return s

# ---------------- Recuperação de contexto ----------------

## Retorna subgrafo relevante para a próxima decisão.
func recall_for_agent(needs_snap: Dictionary, last_action_id: String, goals: Array, limit_concepts := 6) -> Dictionary:
	var terms: Array = []  # [texto, peso]
	for need in needs_snap.keys():
		var v := float(needs_snap[need])
		var badness := v if need == "boredom" else (1.0 - v)
		if badness > 0.45:
			terms.append([str(NEEDS.get(need, need)), 3])
	var last_label := ""
	if last_action_id != "":
		last_label = _action_label(last_action_id).to_lower()
		terms.append([_action_label(last_action_id), 1])
	for g in goals:
		terms.append([str(g), 3])

	# score de conceitos
	var scored: Array = []
	for id in concepts.keys():
		var c: Dictionary = concepts[id]
		# não re-sugerir a ação que acabou de ser executada (evita loop de repetição)
		if last_label != "" and str(c.get("name", "")).to_lower() == last_label:
			continue
		var score := 0
		var cname := str(c["name"]).to_lower()
		for t in terms:
			var tl := str(t[0]).to_lower()
			if tl != "" and (cname.contains(tl) or tl.contains(cname)):
				score += int(t[1])
		if str(c.get("category")) == "necessidade":
			score += 1
		if score > 0:
			scored.append([score, c])
	scored.sort_custom(func(a, b): return a[0] > b[0])

	var picked: Array = []
	var picked_ids := {}
	for i in mini(scored.size(), limit_concepts):
		var c: Dictionary = scored[i][1]
		c["activations"] = int(c.get("activations", 0)) + 1
		picked.append({"name": c["name"], "category": c["category"], "confidence": c["confidence"]})
		picked_ids[c["id"]] = true

	# sinapses ligadas aos conceitos escolhidos
	var rels: Array = []
	for id in synapses.keys():
		var s: Dictionary = synapses[id]
		if picked_ids.has(s["from"]) or picked_ids.has(s["to"]):
			rels.append({
				"from": concepts.get(s["from"], {}).get("name", s["from"]),
				"to": concepts.get(s["to"], {}).get("name", s["to"]),
				"relation": s["relation"],
				"confidence": snappedf(float(s["confidence"]), 0.01),
				"origin": s["origin"]
			})
	rels.sort_custom(func(a, b): return float(a["confidence"]) > float(b["confidence"]))
	return {"concepts": picked, "relations": rels.slice(0, 12)}

# ---------------- Persistência (atômica, sem duplicação) ----------------

func save_data() -> void:
	var data := {
		"version": 1,
		"saved_at": Time.get_unix_time_from_system(),
		"concepts": concepts,
		"synapses": synapses
	}
	var payload := JSON.stringify(data)
	var tmp := save_path + ".tmp"
	var abs_tmp := ProjectSettings.globalize_path(tmp)
	var abs_dest := ProjectSettings.globalize_path(save_path)
	var abs_bak := abs_dest + ".bak"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_path.get_base_dir()))
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("NeuralBrain: falha ao gravar tmp")
		return
	f.store_string(payload)
	f.flush()
	f.close()
	var had_dest := FileAccess.file_exists(save_path)
	if had_dest:
		var backup_err := DirAccess.rename_absolute(abs_dest, abs_bak)
		if backup_err != OK:
			DirAccess.remove_absolute(abs_tmp)
			push_error("NeuralBrain: não foi possível preservar o save anterior")
			return
	var err := DirAccess.rename_absolute(abs_tmp, abs_dest)
	if err != OK:
		if had_dest and FileAccess.file_exists(abs_bak):
			DirAccess.rename_absolute(abs_bak, abs_dest)
		push_error("NeuralBrain: falha ao promover save temporário (%d)" % err)
		return
	if FileAccess.file_exists(abs_bak):
		DirAccess.remove_absolute(abs_bak)

func load_data() -> void:
	var parsed: Variant = null
	var source_path := save_path
	for candidate in [save_path, save_path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var f := FileAccess.open(candidate, FileAccess.READ)
		if f == null:
			continue
		var candidate_data = JSON.parse_string(f.get_as_text())
		f.close()
		if candidate_data is Dictionary and candidate_data.get("concepts", {}) is Dictionary and candidate_data.get("synapses", {}) is Dictionary:
			parsed = candidate_data
			source_path = candidate
			break
	if not (parsed is Dictionary):
		if FileAccess.file_exists(save_path) or FileAccess.file_exists(save_path + ".bak"):
			push_error("NeuralBrain: save principal e backup inválidos")
		return
	if source_path != save_path:
		push_warning("NeuralBrain: recuperando dados do backup")
	# ids são chaves únicas -> recuperação não duplica
	var raw_concepts = parsed.get("concepts", {})
	var raw_synapses = parsed.get("synapses", {})
	if raw_concepts is Dictionary:
		for id in raw_concepts.keys():
			var c = raw_concepts[id]
			if c is Dictionary and c.has("name"):
				concepts[id] = c
	if raw_synapses is Dictionary:
		for id in raw_synapses.keys():
			var s = raw_synapses[id]
			if s is Dictionary and s.has("from") and s.has("to"):
				synapses[id] = s
	neural_changed.emit()

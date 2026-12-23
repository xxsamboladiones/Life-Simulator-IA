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

const _ACCENT_MAP := {
	"á": "a", "à": "a", "â": "a", "ã": "a", "ä": "a",
	"é": "e", "ê": "e", "ë": "e",
	"í": "i", "î": "i", "ï": "i",
	"ó": "o", "ô": "o", "õ": "o", "ö": "o",
	"ú": "u", "û": "u", "ü": "u",
	"ç": "c", "ñ": "n"
}

## Normaliza para comparação: minúsculas, sem acento, só alfanumérico.
func _norm(name: String) -> String:
	var s := name.to_lower().strip_edges()
	var out := ""
	for i in s.length():
		var ch := s[i]
		if _ACCENT_MAP.has(ch):
			out += _ACCENT_MAP[ch]
		else:
			var u := ch.unicode_at(0)
			if (u >= 97 and u <= 122) or (u >= 48 and u <= 57):
				out += ch
	return out

func _levenshtein(a: String, b: String) -> int:
	var n := a.length()
	var m := b.length()
	if n == 0:
		return m
	if m == 0:
		return n
	var prev := PackedInt32Array()
	var curr := PackedInt32Array()
	prev.resize(m + 1)
	curr.resize(m + 1)
	for j in m + 1:
		prev[j] = j
	for i in range(1, n + 1):
		curr[0] = i
		for j in range(1, m + 1):
			var cost := 0 if a[i - 1] == b[j - 1] else 1
			curr[j] = mini(mini(curr[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost)
		var tmp := prev
		prev = curr
		curr = tmp
	return prev[m]

## Encontra conceito existente "quase igual" (ex: "Generativa" vs "Gênestiva").
## Conservador: mesma inicial + distância pequena — não funde conceitos distintos.
func _find_similar_concept(name: String) -> String:
	var nid := _norm(name)
	if nid.length() < 4:
		return ""
	var best_id := ""
	var best_d := 99
	var max_d := 1 if nid.length() <= 10 else 2
	for id in concepts.keys():
		var cid := _norm(str(concepts[id].get("name", id)))
		if cid.is_empty() or cid[0] != nid[0]:
			continue
		var d := _levenshtein(nid, cid)
		if d < best_d:
			best_d = d
			best_id = id
	if best_d <= max_d:
		return best_id
	return ""

func _origin_rank(origin: String) -> int:
	match origin:
		"experiencia": return 3
		"pesquisa": return 2
		_: return 1

func ensure_concept(name: String, category := "conceito", origin := "experiencia", desc := "") -> Dictionary:
	var id := _slug(name)
	var now := Time.get_unix_time_from_system()
	# fuzzy match: reutiliza conceito quase igual em vez de duplicar
	if not concepts.has(id):
		var sim := _find_similar_concept(name)
		if sim != "":
			id = sim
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
	var concept := ensure_concept(name, category, origin, desc)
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

## Recupera contexto por ativação lexical + propagação direcional limitada.
## A ativação só percorre sinapses from -> to, com decaimento por peso/confiança.
func recall_for_agent(needs_snap: Dictionary, last_action_id: String, goals: Array, limit_concepts := 6) -> Dictionary:
	var terms: Array = []
	for need in needs_snap.keys():
		var value := float(needs_snap[need])
		var badness := value if need == "boredom" else (1.0 - value)
		if badness > 0.45:
			terms.append([str(NEEDS.get(need, need)), 3])
	var last_label := ""
	if last_action_id != "":
		last_label = _action_label(last_action_id).to_lower()
		terms.append([_action_label(last_action_id), 1])
	for goal in goals:
		terms.append([str(goal), 3])

	# Ativação inicial: correspondências lexicais com necessidades e objetivos.
	var activation := {}
	var paths := {}
	for id in concepts.keys():
		var concept: Dictionary = concepts[id]
		var name := str(concept.get("name", "")).to_lower()
		if last_label != "" and name == last_label:
			continue
		var lexical_score := 0.0
		for term in terms:
			var text := str(term[0]).to_lower()
			if text != "" and (name.contains(text) or text.contains(name)):
				lexical_score += float(term[1])
		if str(concept.get("category", "")) == "necessidade":
			lexical_score += 0.25
		if lexical_score > 0.0:
			activation[id] = minf(1.0, lexical_score / 3.0)
			paths[id] = [str(concept.get("name", id))]

	# Spreading activation: no máximo 3 saltos, apenas seguindo from -> to.
	for hop in range(3):
		var next_activation := activation.duplicate()
		var next_paths := paths.duplicate(true)
		for synapse_id in synapses.keys():
			var synapse: Dictionary = synapses[synapse_id]
			var from_id := str(synapse.get("from", ""))
			var to_id := str(synapse.get("to", ""))
			var source_activation := float(activation.get(from_id, 0.0))
			if source_activation <= 0.01 or not concepts.has(to_id):
				continue
			var transmission := source_activation * clampf(float(synapse.get("weight", 0.0)), 0.0, 1.0) \
				* clampf(float(synapse.get("confidence", 0.0)), 0.0, 1.0) * 0.72
			if transmission > float(next_activation.get(to_id, 0.0)):
				next_activation[to_id] = transmission
				var path: Array = paths.get(from_id, [str(concepts[from_id].get("name", from_id))]).duplicate()
				path.append(str(synapse.get("relation", "relaciona")) + " → " + str(concepts[to_id].get("name", to_id)))
				next_paths[to_id] = path
		activation = next_activation
		paths = next_paths

	var scored: Array = []
	for id in activation.keys():
		if float(activation[id]) > 0.025:
			scored.append([float(activation[id]), id])
	scored.sort_custom(func(a, b): return float(a[0]) > float(b[0]))

	var picked: Array = []
	var picked_ids := {}
	for i in mini(scored.size(), limit_concepts):
		var id := str(scored[i][1])
		var concept: Dictionary = concepts[id]
		concept["activations"] = int(concept.get("activations", 0)) + 1
		picked.append({
			"name": concept.get("name", id),
			"category": concept.get("category", "conceito"),
			"confidence": concept.get("confidence", 0.5),
			"activation": snappedf(float(activation[id]), 0.001),
			"path": paths.get(id, [])
		})
		picked_ids[id] = true

	var relations: Array = []
	for id in synapses.keys():
		var synapse: Dictionary = synapses[id]
		var from_id := str(synapse.get("from", ""))
		var to_id := str(synapse.get("to", ""))
		if picked_ids.has(from_id) or picked_ids.has(to_id):
			relations.append({
				"from": concepts.get(from_id, {}).get("name", from_id),
				"to": concepts.get(to_id, {}).get("name", to_id),
				"relation": synapse.get("relation", ""),
				"confidence": snappedf(float(synapse.get("confidence", 0.0)), 0.01),
				"weight": snappedf(float(synapse.get("weight", 0.0)), 0.01),
				"activation": snappedf(float(activation.get(from_id, 0.0)), 0.001),
				"origin": synapse.get("origin", "inferido")
			})
	relations.sort_custom(func(a, b):
		return float(a["activation"]) * float(a["confidence"]) > float(b["activation"]) * float(b["confidence"]))
	return {"concepts": picked, "relations": relations.slice(0, 12)}
 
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
	# Resolve a backup left behind by an interrupted previous save.
	if FileAccess.file_exists(abs_bak):
		var main_valid := false
		if FileAccess.file_exists(save_path):
			var existing := FileAccess.open(save_path, FileAccess.READ)
			if existing != null:
				var existing_data = JSON.parse_string(existing.get_as_text())
				main_valid = existing_data is Dictionary
				existing.close()
		if main_valid:
			DirAccess.remove_absolute(abs_bak)
		elif not FileAccess.file_exists(save_path):
			DirAccess.rename_absolute(abs_bak, abs_dest)
		else:
			DirAccess.remove_absolute(abs_dest)
			DirAccess.rename_absolute(abs_bak, abs_dest)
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

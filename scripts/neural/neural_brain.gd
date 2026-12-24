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

# ---- Limites e manutenção (portado de neural-brain-starter) ----
const MAX_CONCEPTS := 250
const MAX_SYNAPSES := 1200
const MAINTENANCE_INTERVAL := 120.0
const DECAY_GRACE := 3600.0     # sinapse sem uso por 1h começa a decair
const WEIGHT_DECAY := 0.002     # decaimento por ciclo de manutenção
const WEIGHT_FLOOR := 0.05
const PRUNE_WEIGHT := 0.08      # peso <= isto + sem reforço + origem != experiencia => poda
const SIMILARITY_MERGE := 0.80  # Dice bigram >= isto funde conceitos

var concepts := {}    # id -> concept
var synapses := {}    # id -> synapse
var save_path := SAVE_PATH
var last_self_test := {}

var _action_labels := {}
var _maint_timer := 0.0

func _ready() -> void:
	load_data()

func _process(delta: float) -> void:
	_maint_timer += delta
	if _maint_timer >= MAINTENANCE_INTERVAL:
		_maint_timer = 0.0
		maintenance()

# ---------------- Higiene de rótulos (portado do starter) ----------------

const STOP_CONCEPTS := [
	"coisa", "coisas", "assunto", "algo", "isso", "isto", "aquilo",
	"muito", "mais", "menos"
]

const NON_CONCEPT_TOKENS := [
	"e", "ou", "que", "quem", "qual", "quais", "como", "quando", "onde",
	"porque", "ser", "sao", "foi", "foram", "tem", "possui", "possuem",
	"produz", "produzem", "fica", "ficam", "esta", "estao", "estava",
	"estavam", "faz", "fazem", "mantem", "representa", "constitui",
	"pertence", "inclui", "contem", "se", "um", "uma", "uns", "umas"
]

const INVARIANT_TOKENS := [
	"mais", "menos", "depois", "atras", "apos", "lapis", "onibus",
	"virus", "atlas", "status", "bonus", "ingles", "portugues",
	"frances", "japones", "holandes", "pais", "mes", "tres"
]

## Texto limpo: minúsculas, sem acento, não-alfanumérico vira espaço.
func _clean_text(s: String) -> String:
	var lower := s.to_lower().strip_edges()
	var out := ""
	for i in lower.length():
		var ch := lower[i]
		if _ACCENT_MAP.has(ch):
			out += _ACCENT_MAP[ch]
		else:
			var u := ch.unicode_at(0)
			if (u >= 97 and u <= 122) or (u >= 48 and u <= 57):
				out += ch
			else:
				out += " "
	return out

## Rótulo canônico: tokens normalizados, sem artigos iniciais,
## com plural português comum revertido (redes->rede, ações->ação...).
func _canon_label(text: String) -> String:
	var raw := _clean_text(text)
	if raw.strip_edges() == "":
		return ""
	var tokens := raw.split(" ", false)
	while tokens.size() > 0 and ["o", "a", "os", "as", "um", "uma", "uns", "umas"].has(tokens[0]):
		tokens.remove_at(0)
	var out_tokens := PackedStringArray()
	for token in tokens:
		if token.length() < 4 or INVARIANT_TOKENS.has(token):
			out_tokens.append(token)
			continue
		if token.ends_with("oes") or token.ends_with("aes"):
			out_tokens.append(token.substr(0, token.length() - 3) + "ao")
		elif token.ends_with("ais"):
			out_tokens.append(token.substr(0, token.length() - 3) + "al")
		elif token.ends_with("eis"):
			out_tokens.append(token.substr(0, token.length() - 3) + "el")
		elif token.ends_with("ois"):
			out_tokens.append(token.substr(0, token.length() - 3) + "ol")
		elif token.ends_with("ns"):
			out_tokens.append(token.substr(0, token.length() - 2) + "m")
		elif token.ends_with("es") and token.length() > 4:
			out_tokens.append(token.substr(0, token.length() - 2))
		elif token.ends_with("s") and token.length() > 3:
			out_tokens.append(token.substr(0, token.length() - 1))
		else:
			out_tokens.append(token)
	return " ".join(out_tokens)

## Rejeita lixo de extração antes que vire estrutura persistente:
## frases longas, verbos/copulas, tokens não-conceito, stop words.
func is_plausible_concept_label(label: String) -> bool:
	var clean := label.strip_edges()
	if clean.length() < 2 or clean.length() > 64:
		return false
	var canon := _canon_label(clean)
	if canon == "" or STOP_CONCEPTS.has(canon):
		return false
	var tokens := canon.split(" ", false)
	if tokens.size() == 0 or tokens.size() > 5:
		return false
	for token in tokens:
		if NON_CONCEPT_TOKENS.has(token):
			return false
	# precisa de ao menos uma letra (rejeita "123")
	var has_letter := false
	for i in canon.length():
		var u := canon.unicode_at(i)
		if u >= 97 and u <= 122:
			has_letter = true
			break
	return has_letter

## Similaridade de Dice sobre bigramas do rótulo canônico (0..1).
func _dice_similarity(a: String, b: String) -> float:
	var na := _canon_label(a)
	var nb := _canon_label(b)
	if na == "" or nb == "":
		return 0.0
	if na == nb:
		return 1.0
	var ba := _bigrams(na)
	var bb := _bigrams(nb)
	var inter := 0
	for g in ba.keys():
		if bb.has(g):
			inter += 1
	return float(2 * inter) / float(ba.size() + bb.size())

func _bigrams(s: String) -> Dictionary:
	var padded := " " + s + " "
	var set := {}
	for i in padded.length() - 1:
		set[padded.substr(i, 2)] = true
	return set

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

## Encontra conceito existente "quase igual". Combina duas evidências:
## similaridade de Dice no rótulo canônico (plural/artigo/typo) >= 0.80,
## ou distância de Levenshtein pequena com mesma inicial (typo puro).
func _find_similar_concept(name: String) -> String:
	var nid := _norm(name)
	var ncanon := _canon_label(name)
	if nid.length() < 4 or ncanon == "":
		return ""
	var best_id := ""
	var best_sim := 0.0
	var best_d := 99
	var max_d := 1 if nid.length() <= 10 else 2
	for id in concepts.keys():
		var cname := str(concepts[id].get("name", id))
		var cid := _norm(cname)
		if cid.is_empty():
			continue
		var sim := _dice_similarity(name, cname)
		if cid[0] == nid[0]:
			var d := _levenshtein(nid, cid)
			if d < best_d:
				best_d = d
		if sim > best_sim:
			best_sim = sim
			best_id = id
	if best_sim >= SIMILARITY_MERGE:
		return best_id
	# fallback: typo puro (mesma inicial + Levenshtein pequena)
	if best_d <= max_d:
		for id in concepts.keys():
			var cid := _norm(str(concepts[id].get("name", id)))
			if cid.is_empty() or cid[0] != nid[0]:
				continue
			if _levenshtein(nid, cid) <= max_d:
				return id
	return ""

## Similaridade temática (0..1) entre dois textos — usada para
## deduplicar tópicos de pesquisa sem depender de conceitos existentes.
func topic_similarity(a: String, b: String) -> float:
	return _dice_similarity(a, b)

func _origin_rank(origin: String) -> int:
	match origin:
		"experiencia": return 3
		"pesquisa": return 2
		_: return 1

func ensure_concept(name: String, category := "conceito", origin := "experiencia", desc := "") -> Dictionary:
	# higiene: rótulos implausíveis (verbos, frases, stop words) não viram
	# conceito — mas só para origens extraídas; o vocabulário de experiência
	# (ações/necessidades) é controlado e sempre plausível por construção
	if origin != "experiencia" and not is_plausible_concept_label(name):
		return {}
	var id := _slug(name)
	var now := Time.get_unix_time_from_system()
	# fusão: reutiliza conceito quase igual em vez de duplicar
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
	# teto de conceitos: origem "experiencia" sempre passa (são poucas e vitais);
	# pesquisa/inferido é rejeitado quando a rede está cheia
	if concepts.size() >= MAX_CONCEPTS and origin != "experiencia":
		return {}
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
	if act.is_empty():
		return {"concepts": [], "synapses": []}
	act["experiences"] = int(act.get("experiences", 0)) + 1
	touched_concepts.append(act["id"])

	for need in NEEDS.keys():
		var b := float(before.get(need, 0.5))
		var a := float(after.get(need, 0.5))
		var d := a - b
		if absf(d) < DELTA_MIN:
			continue
		var nc := ensure_concept(NEEDS[need], "necessidade", "experiencia")
		if nc.is_empty():
			continue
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
	_evict_if_full_synapse()
	var s := {
		"id": id, "from": from_id, "to": to_id, "relation": relation,
		"weight": 0.3 + 0.3 * sig, "confidence": 0.3 + 0.25 * sig,
		"reinforcements": 1, "evidence": [evidence],
		"history": [{"ts": now, "op": "created", "sig": sig}],
		"origin": origin, "created": now, "updated": now, "last_seen": now
	}
	synapses[id] = s
	return s

## Quando a rede atinge o teto de sinapses, remove a aresta mais fraca
## que NÃO seja de origem "experiencia" (fatos comportamentais são sagrados).
func _evict_if_full_synapse() -> void:
	if synapses.size() < MAX_SYNAPSES:
		return
	var victim := ""
	var victim_weight := INF
	for id in synapses.keys():
		var s: Dictionary = synapses[id]
		if str(s.get("origin", "inferido")) == "experiencia":
			continue
		var w := float(s.get("weight", 0.0))
		if w < victim_weight:
			victim_weight = w
			victim = id
	if victim != "":
		synapses.erase(victim)

# ---------------- Manutenção: decaimento, poda e teto ----------------

## Ciclo periódico (portado do plasticity/dynamic-growth do starter):
## 1) sinapses sem uso há DECAY_GRACE perdem peso aos poucos;
## 2) arestas fracas, nunca reforçadas e não-experiencia são podadas;
## 3) conceitos isolados sem experiência saem;
## 4) teto de conceitos remove os de menor valor não-experiencia.
func maintenance() -> void:
	var now := Time.get_unix_time_from_system()
	var dirty := false
	for id in synapses.keys():
		var s: Dictionary = synapses[id]
		if now - float(s.get("last_seen", now)) < DECAY_GRACE:
			continue
		var w := float(s.get("weight", 0.0))
		var nw := maxf(WEIGHT_FLOOR, w * (1.0 - WEIGHT_DECAY))
		if nw < w:
			s["weight"] = nw
			s["history"].append({"ts": now, "op": "decay"})
			if s["history"].size() > HISTORY_CAP:
				s["history"] = s["history"].slice(s["history"].size() - HISTORY_CAP)
			dirty = true
	# poda: fraca + nunca reforçada + origem não-experiencia + velha
	for id in synapses.keys():
		var s: Dictionary = synapses[id]
		if str(s.get("origin", "inferido")) == "experiencia":
			continue
		if float(s.get("weight", 0.0)) <= PRUNE_WEIGHT \
				and int(s.get("reinforcements", 0)) == 0 \
				and now - float(s.get("created", now)) > DECAY_GRACE * 2.0:
			synapses.erase(id)
			dirty = true
	# conceitos isolados sem experiência própria saem
	var connected := {}
	for s in synapses.values():
		connected[str(s.get("from", ""))] = true
		connected[str(s.get("to", ""))] = true
	for id in concepts.keys():
		var c: Dictionary = concepts[id]
		if not connected.has(id) and int(c.get("experiences", 0)) == 0 \
				and str(c.get("origin", "")) != "experiencia":
			concepts.erase(id)
			dirty = true
	# teto de conceitos: remove não-experiencia de menor valor
	if concepts.size() > MAX_CONCEPTS:
		var candidates := []
		for id in concepts.keys():
			var c: Dictionary = concepts[id]
			if str(c.get("origin", "")) == "experiencia":
				continue
			var value := float(c.get("confidence", 0.5)) * (1.0 + float(c.get("experiences", 0)))
			candidates.append([value, id])
		candidates.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var to_remove := concepts.size() - MAX_CONCEPTS
		for i in mini(to_remove, candidates.size()):
			var cid := str(candidates[i][1])
			for sid in synapses.keys():
				var s: Dictionary = synapses[sid]
				if str(s.get("from", "")) == cid or str(s.get("to", "")) == cid:
					synapses.erase(sid)
			concepts.erase(cid)
			dirty = true
	if dirty:
		save_data()
		neural_changed.emit()
	# auto-teste de recall: ~20% das manutenções (a cada ~10 min em média)
	if randf() < 0.2:
		self_test_recall(10)

# ---------------- Auditoria e auto-teste (portado do starter) ----------------

## Propagação pura de ativação a partir de uma semente, sem tocar contadores.
## Retorna {conceito_id: ativação} após até 3 saltos.
func _activation_reaches(from_id: String, to_id: String, exclude_syn_id: String) -> float:
	var act := {from_id: 1.0}
	for hop in range(3):
		var next := act.duplicate()
		for sid in synapses.keys():
			if sid == exclude_syn_id:
				continue
			var s: Dictionary = synapses[sid]
			var f := str(s.get("from", ""))
			var t := str(s.get("to", ""))
			var src := float(act.get(f, 0.0))
			if src <= 0.01 or not concepts.has(t):
				continue
			var tr := src * clampf(float(s.get("weight", 0.0)), 0.0, 1.0) \
				* clampf(float(s.get("confidence", 0.0)), 0.0, 1.0) * 0.72
			if tr > float(next.get(t, 0.0)):
				next[t] = tr
		act = next
	return float(act.get(to_id, 0.0))

## Auto-teste auto-supervisionado: para cada sinapse amostrada, verifica se o
## alvo ainda é alcançável por CAMINHOS ALTERNATIVOS (aresta direta excluída).
## Mede redundância real da rede, não apenas existência da conexão.
func self_test_recall(sample := 10) -> Dictionary:
	var ids := synapses.keys()
	var tested := 0
	var passed := 0
	if ids.size() > 0:
		var step := maxi(1, int(ceil(float(ids.size()) / float(sample))))
		var i := 0
		while i < ids.size() and tested < sample:
			var s: Dictionary = synapses[ids[i]]
			i += step
			var f := str(s.get("from", ""))
			var t := str(s.get("to", ""))
			if not concepts.has(f) or not concepts.has(t):
				continue
			tested += 1
			if _activation_reaches(f, t, str(s.get("id", ""))) > 0.03:
				passed += 1
	last_self_test = {
		"ts": Time.get_unix_time_from_system(),
		"tested": tested, "passed": passed,
		"accuracy": float(passed) / float(maxi(1, tested))
	}
	return last_self_test

## Auditoria estrutural da rede (portado do research-council do starter).
func audit_network() -> Dictionary:
	var degree := {}
	var adj := {}
	for id in concepts.keys():
		degree[id] = 0
		adj[id] = []
	var dangling := 0
	var weak := 0
	var weight_sum := 0.0
	var valid_edges := 0
	for sid in synapses.keys():
		var s: Dictionary = synapses[sid]
		var f := str(s.get("from", ""))
		var t := str(s.get("to", ""))
		if not concepts.has(f) or not concepts.has(t):
			dangling += 1
			continue
		valid_edges += 1
		weight_sum += absf(float(s.get("weight", 0.0)))
		degree[f] = int(degree.get(f, 0)) + 1
		degree[t] = int(degree.get(t, 0)) + 1
		if not adj[f].has(t):
			adj[f].append(t)
		if not adj[t].has(f):
			adj[t].append(f)
		if absf(float(s.get("weight", 0.0))) <= 0.08:
			weak += 1
	var isolated := 0
	for id in degree.keys():
		if int(degree[id]) == 0:
			isolated += 1
	# componentes conexos (grafos não-direcionados)
	var visited := {}
	var components := 0
	for id in concepts.keys():
		if visited.has(id):
			continue
		components += 1
		var queue := [id]
		visited[id] = true
		while queue.size() > 0:
			var cur: String = queue.pop_back()
			for nb in adj.get(cur, []):
				if not visited.has(nb):
					visited[nb] = true
					queue.append(nb)
	var origins := {"experiencia": 0, "pesquisa": 0, "inferido": 0}
	for sid in synapses.keys():
		var o := str(synapses[sid].get("origin", "inferido"))
		origins[o] = int(origins.get(o, 0)) + 1
	return {
		"concepts": concepts.size(), "synapses": synapses.size(),
		"isolated": isolated, "weak": weak, "dangling": dangling,
		"components": components,
		"avg_weight": weight_sum / float(maxi(1, valid_edges)),
		"origins": origins
	}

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
	if from_c.is_empty() or to_c.is_empty():
		return {}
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
	# Eviction só quando for realmente criar uma sinapse nova —
	# reforçar uma existente nunca pode remover outra relação.
	_evict_if_full_synapse()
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
## readonly=true não incrementa `activations`: observação da rede
## (painel, observer) não deve produzir efeitos colaterais cognitivos.
func recall_for_agent(needs_snap: Dictionary, last_action_id: String, goals: Array,
		limit_concepts := 6, readonly := false) -> Dictionary:
	var terms: Array = []
	for need in needs_snap.keys():
		var value := float(needs_snap[need])
		# boredom e curiosity são impulsos (alto = relevante);
		# as demais são déficits (baixo = relevante)
		var badness := value if need in ["boredom", "curiosity"] else (1.0 - value)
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
		if not readonly:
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

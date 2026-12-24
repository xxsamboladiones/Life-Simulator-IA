extends Node
## Testes automatizados do Artificial Life.
## Rodar: ./Godot_v4.8-stable_win64_console.exe --headless res://tests/test_runner.tscn
## Usa os autoloads reais do projeto (Ollama, Neural, World, Database).

var _passed := 0
var _failed := 0
var _skipped := 0

func _ready() -> void:
	print("=== ARTIFICIAL LIFE — BATERIA DE TESTES ===")
	await get_tree().process_frame
	await _test_neural_brain()
	await _test_ollama()
	await _test_researcher()
	await _test_integration()
	_summary()
	get_tree().quit(1 if _failed > 0 else 0)

func _check(cond: bool, name: String, detail := "") -> void:
	if cond:
		_passed += 1
		print("  [PASS] ", name)
	else:
		_failed += 1
		print("  [FAIL] ", name, " :: ", detail)

func _skip(name: String, reason: String) -> void:
	_skipped += 1
	print("  [SKIP] ", name, " :: ", reason)

func _needs_dict(e := 0.5, b := 0.5, c := 0.5, co := 0.5, w := 0.5) -> Dictionary:
	return {"energy": e, "boredom": b, "curiosity": c, "conditioning": co, "wellbeing": w}

# ============================================================
# NEURAL BRAIN
# ============================================================

func _test_neural_brain() -> void:
	print("-- Neural Brain --")
	var path := "user://test_neural_%d.json" % randi()
	var nb = NeuralBrain.new()
	nb.save_path = path
	nb.load_data()

	# 6) conceitos criados após experiência real (dormir -> energia sobe, tédio desce)
	var before := _needs_dict(0.4, 0.6, 0.5, 0.5, 0.5)
	var after := _needs_dict(0.9, 0.3, 0.5, 0.5, 0.6)
	var learn := nb.learn_experience("sleep", "bed", 60.0, before, after, null)
	_check(nb.concepts.has("dormir"), "conceito 'Dormir' criado")
	_check(nb.concepts.has("energia"), "conceito 'Energia' criado")
	_check(learn.get("synapses", []).size() >= 2, "sinapses criadas na experiência")

	# 7) sinapses direcionais: Dormir -> recupera -> Energia (não o inverso)
	_check(nb.synapses.has("dormir>energia>recupera"), "sinapse Dormir->Energia 'recupera'")
	_check(nb.synapses.has("dormir>tédio>reduz"), "sinapse Dormir->Tédio 'reduz'")
	_check(not nb.synapses.has("energia>dormir>recupera"), "sem relação inversa espúria")
	var s: Dictionary = nb.synapses.get("dormir>energia>recupera", {})
	_check(str(s.get("from", "")) == "dormir" and str(s.get("to", "")) == "energia",
		"direção from/to correta")

	# condicionamento não mudou -> nenhuma sinapse de condicionamento
	var has_cond := false
	for id in nb.synapses.keys():
		if str(nb.synapses[id]["to"]) == "condicionamento":
			has_cond = true
	_check(not has_cond, "sem sinapse para necessidade estável")

	# 8) reforço após experiências repetidas
	var conf1 := float(s.get("confidence", 0.0))
	var reinf1 := int(s.get("reinforcements", 0))
	nb.learn_experience("sleep", "bed", 60.0, before, after, null)
	nb.learn_experience("sleep", "bed", 60.0, before, after, null)
	var s2: Dictionary = nb.synapses["dormir>energia>recupera"]
	_check(int(s2["reinforcements"]) == reinf1 + 2, "reforços incrementados", str(s2["reinforcements"]))
	_check(float(s2["confidence"]) > conf1, "confiança aumentou com reforço")

	# 9) evidência contraditória reduz confiança da relação oposta
	var conf_pre_contra := float(s2["confidence"])  # float, não referência
	var before_neg := _needs_dict(0.9, 0.5, 0.5, 0.5, 0.5)
	var after_neg := _needs_dict(0.6, 0.5, 0.5, 0.5, 0.5)
	nb.learn_experience("sleep", "bed", 30.0, before_neg, after_neg, "soneca interrompida")
	var s_rec: Dictionary = nb.synapses["dormir>energia>recupera"]
	var s_con: Dictionary = nb.synapses.get("dormir>energia>consome", {})
	_check(not s_con.is_empty(), "relação oposta 'consome' registrada como variante")
	_check(float(s_rec["confidence"]) < conf_pre_contra,
		"confiança de 'recupera' reduzida por contradição",
		"%.3f -> %.3f" % [conf_pre_contra, s_rec["confidence"]])

	# 10) persistência e recuperação sem duplicação
	nb.save_data()
	var nb2 = NeuralBrain.new()
	nb2.save_path = path
	nb2.load_data()
	_check(nb2.concepts.size() == nb.concepts.size(), "conceitos recuperados sem perda")
	_check(nb2.synapses.size() == nb.synapses.size(), "sinapses recuperadas sem perda")
	nb2.learn_experience("sleep", "bed", 60.0, before, after, null)
	_check(nb2.synapses.size() == nb.synapses.size(), "sem duplicação após reload+learn")

	# 10b) inferências reforçadas persistem mesmo quando a sinapse já existe.
	nb2.add_inferred_synapse("Origem teste", "Destino teste", "conecta", 0.8, {"source": "test"}, "pesquisa")
	nb2.add_inferred_synapse("Origem teste", "Destino teste", "conecta", 0.8, {"source": "test-2"}, "pesquisa")
	var nb3 = NeuralBrain.new()
	nb3.save_path = path
	nb3.load_data()
	var inferred: Dictionary = nb3.synapses.get("origem_teste>destino_teste>conecta", {})
	_check(inferred.get("evidence", []).size() >= 2, "evidências inferidas persistem após reforço")
	_check(nb3.concepts.has("origem_teste") and nb3.concepts.has("destino_teste"), "conceitos inferidos persistem")

	# 11) spreading activation segue sinapses direcionais em mais de um salto.
	nb3.add_inferred_synapse("Semente teste", "Nó intermediário", "ativa", 0.95, {}, "pesquisa")
	nb3.add_inferred_synapse("Nó intermediário", "Destino propagado", "alcança", 0.95, {}, "pesquisa")
	var spread := nb3.recall_for_agent(_needs_dict(1.0, 0.0, 1.0, 1.0, 1.0), "", ["Semente teste"])
	var reached := false
	for concept in spread.get("concepts", []):
		if str(concept.get("name", "")) == "Destino propagado" and concept.get("path", []).size() >= 3:
			reached = true
	_check(reached, "ativação neural alcança destino por caminho de 2 sinapses")

	# 11) recall de conceitos relevantes antes de uma decisão
	var rec := nb2.recall_for_agent(_needs_dict(0.2, 0.7, 0.5, 0.5, 0.5), "sleep", [])
	var found_energy := false
	for c in rec.get("concepts", []):
		if str(c.get("name", "")) == "Energia":
			found_energy = true
	_check(found_energy, "recall retorna 'Energia' quando energia baixa")
	_check(rec.get("relations", []).size() > 0, "recall retorna relações relevantes")

	# 12) higiene de rótulos: plausibilidade e fusão de conceitos
	_check(nb3.is_plausible_concept_label("Inteligência Artificial"), "rótulo plausível aceito")
	_check(not nb3.is_plausible_concept_label("é um ser"), "stop words rejeitadas")
	_check(not nb3.is_plausible_concept_label("Possui"), "verbo/copula rejeitado")
	var junk := nb3.add_inferred_concept("é um ser", "conceito", "", "inferido")
	_check(junk.is_empty(), "conceito implausível não criado")

	# plural/artigo: "rede neural" funde com "Redes Neurais"
	nb3.add_inferred_concept("Redes Neurais", "conceito", "", "pesquisa")
	var cn0: int = nb3.concepts.size()
	nb3.add_inferred_synapse("rede neural", "Algum Alvo X", "relaciona", 0.5, {}, "pesquisa")
	_check(nb3.concepts.size() == cn0 + 1, "plural fundido, só alvo novo criado",
		"%d -> %d" % [cn0, nb3.concepts.size()])
	_check(nb3.synapses.has("redes_neurais>algum_alvo_x>relaciona"),
		"sinapse usa id do conceito fundido")

	# typo: "Genestiva" funde com "Generativa"
	var cn1: int = nb3.concepts.size()
	nb3.add_inferred_concept("Teste Generativa Alpha", "conceito", "", "pesquisa")
	nb3.add_inferred_concept("Teste Genestiva Alpha", "conceito", "", "pesquisa")
	_check(nb3.concepts.size() == cn1 + 1, "typo fundido por similaridade",
		"%d -> %d" % [cn1, nb3.concepts.size()])

	# 13) auditoria e auto-teste de recall
	var audit: Dictionary = nb3.audit_network()
	_check(int(audit.get("concepts", 0)) == nb3.concepts.size(), "auditoria conta conceitos")
	_check(int(audit.get("components", 0)) >= 1, "auditoria conta componentes")
	var tst: Dictionary = nb3.self_test_recall(5)
	_check(tst.has("tested") and tst.has("accuracy"), "auto-teste retorna métricas")

	# 14) manutenção: decaimento, poda e conceitos isolados
	var old := Time.get_unix_time_from_system() - 8000.0
	nb3.synapses["fraca>alvo>x>inferred"] = {
		"id": "fraca>alvo>x>inferred", "from": "fraca", "to": "alvo", "relation": "x",
		"weight": 0.05, "confidence": 0.3, "reinforcements": 0,
		"evidence": [{}], "history": [], "origin": "inferido",
		"created": old, "updated": old, "last_seen": old}
	nb3.synapses["velha>alvo>x>inferred"] = {
		"id": "velha>alvo>x>inferred", "from": "velha", "to": "alvo", "relation": "x",
		"weight": 0.5, "confidence": 0.6, "reinforcements": 4,
		"evidence": [{}], "history": [], "origin": "inferido",
		"created": old, "updated": old, "last_seen": old}
	nb3.concepts["isolado_x"] = {
		"id": "isolado_x", "name": "Isolado X", "category": "conceito",
		"activations": 0, "experiences": 0, "confidence": 0.5,
		"created": old, "updated": old, "last_seen": old, "origin": "inferido"}
	nb3.maintenance()
	_check(not nb3.synapses.has("fraca>alvo>x>inferred"), "sinapse fraca antiga podada")
	_check(nb3.synapses.has("velha>alvo>x>inferred"), "sinapse reforçada preservada")
	_check(float(nb3.synapses["velha>alvo>x>inferred"]["weight"]) < 0.5,
		"peso de sinapse velha decaiu")
	_check(not nb3.concepts.has("isolado_x"), "conceito isolado removido")

	# 15) eviction só ao CRIAR sinapse: reforçar existente nunca remove outra
	var pad_id := "evict_pad"
	while nb3.synapses.size() < NeuralBrain.MAX_SYNAPSES - 1:
		var i: int = nb3.synapses.size()
		nb3.synapses["%s>%d>x" % [pad_id, i]] = {
			"id": "%s>%d>x" % [pad_id, i], "from": pad_id, "to": "alvo%d" % i,
			"relation": "x", "weight": 0.9, "confidence": 0.5,
			"reinforcements": 0, "evidence": [{}], "history": [],
			"origin": "inferido", "created": 0, "updated": 0, "last_seen": 0}
	# vítima fraca para o teste de criação
	var victim_id := "%s>%d>x" % [pad_id, NeuralBrain.MAX_SYNAPSES]
	nb3.synapses[victim_id] = {
		"id": victim_id, "from": pad_id, "to": "alvo_vitima",
		"relation": "x", "weight": 0.01, "confidence": 0.5,
		"reinforcements": 0, "evidence": [{}], "history": [],
		"origin": "inferido", "created": 0, "updated": 0, "last_seen": 0}
	var cap_size: int = nb3.synapses.size()
	# reforço de sinapse existente no teto: tamanho não pode mudar
	nb3.add_inferred_synapse("Origem teste", "Destino teste", "conecta", 0.5, {}, "pesquisa")
	_check(nb3.synapses.size() == cap_size,
		"reforço no teto não evicta sinapse", "%d -> %d" % [cap_size, nb3.synapses.size()])
	# criação no teto evicta a aresta mais fraca (weight 0.01)
	nb3.add_inferred_synapse("Origem Evict", "Destino Evict Novo", "cria", 0.5, {}, "pesquisa")
	_check(nb3.synapses.size() == cap_size, "criação no teto mantém teto", str(nb3.synapses.size()))
	_check(not nb3.synapses.has(victim_id), "aresta mais fraca foi a vítima")
	nb3.synapses.erase(victim_id)  # já removida; garante limpeza se falhou
	for id in nb3.synapses.keys():
		if str(id).begins_with(pad_id + ">"):
			nb3.synapses.erase(id)

	# 16) recall readonly não produz efeitos colaterais
	var seed_id := ""
	for id in nb3.concepts.keys():
		if str(nb3.concepts[id].get("name", "")) == "Semente teste":
			seed_id = id
	_check(seed_id != "", "conceito 'Semente teste' existe para teste readonly")
	if seed_id != "":
		var a0 := int(nb3.concepts[seed_id].get("activations", 0))
		nb3.recall_for_agent(_needs_dict(1.0, 0.0, 1.0, 1.0, 1.0), "", ["Semente teste"], 6, true)
		_check(int(nb3.concepts[seed_id].get("activations", 0)) == a0,
			"recall readonly não incrementa activations")
		nb3.recall_for_agent(_needs_dict(1.0, 0.0, 1.0, 1.0, 1.0), "", ["Semente teste"], 6, false)
		_check(int(nb3.concepts[seed_id].get("activations", 0)) == a0 + 1,
			"recall normal incrementa activations")

	# 17) similaridade temática para dedup de pesquisa
	_check(nb3.topic_similarity("redes neurais", "rede neural") >= 0.8,
		"tópicos equivalentes detectados como similares")
	_check(nb3.topic_similarity("inteligência artificial", "culinária japonesa") < 0.5,
		"tópicos distintos não confundidos")

	nb.queue_free()
	nb2.queue_free()
	nb3.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ".tmp"))

# ============================================================
# OLLAMA — streaming, sem timeout artificial, cancelamento
# ============================================================

func _test_ollama() -> void:
	print("-- Ollama --")
	var ollama = get_node("/root/Ollama")
	var available: bool = await ollama.is_available()
	if not available:
		_skip("Ollama", "serviço indisponível em localhost:11434")
		return

	# 2) streaming: chunks progressivos
	var chunks: Array[String] = []
	var collector := func(kind: String, id: int, delta: String) -> void:
		if kind == "generate":
			chunks.append(delta)
	ollama.stream_chunk.connect(collector)
	var gid: int = ollama.generate("Conte de 1 a 10, um número por linha.")
	_check(gid > 0, "generate() retornou request_id")
	var gres: Dictionary = await ollama.wait_result(gid)
	ollama.stream_chunk.disconnect(collector)
	_check(gres.get("ok", false), "generate completou", str(gres.get("error", "")))
	_check(chunks.size() > 1, "resposta chegou em múltiplos chunks (streaming)", str(chunks.size()))
	_check(float(gres.get("duration_ms", 0)) > 0, "duração registrada: %dms" % int(gres.get("duration_ms", 0)))

	# 1) sem timeout artificial: geração longa permanece ativa além de 3s
	var gid2: int = ollama.generate("Escreva um texto corrido de pelo menos 300 palavras sobre o oceano.")
	_check(gid2 > 0, "segunda generate aceita (canal livre)")
	await get_tree().create_timer(3.0).timeout
	_check(ollama.is_busy("generate"), "geração longa ainda ativa após 3s (sem timeout artificial)")
	var gres2: Dictionary = await ollama.wait_result(gid2)
	_check(gres2.get("ok", false) or gres2.get("error_kind") == OllamaClient.ErrorKind.CONNECTION,
		"geração longa concluiu ou falhou por conexão (não por timeout)", str(gres2.get("error", "")))

	# 3) cancelamento explícito
	var gid3: int = ollama.generate("Escreva um texto muito longo sobre a história do universo.")
	_check(gid3 > 0, "terceira generate aceita")
	await get_tree().create_timer(1.5).timeout
	ollama.cancel(gid3)
	var cres: Dictionary = await ollama.wait_result(gid3)
	_check(int(cres.get("error_kind", -1)) == OllamaClient.ErrorKind.CANCELLED,
		"cancelamento retornou CANCELLED", str(cres))

	# log de gerações persistido
	_check(ollama.generation_log.size() >= 2, "log de gerações registrado", str(ollama.generation_log.size()))
	_check(FileAccess.file_exists("user://data/ollama_generations.json"), "log persistido em JSON")

	# chat JSON (formato de decisão)
	var messages := [{"role": "user", "content": "Responda apenas JSON: {\"ok\": true}"}]
	var cid: int = ollama.chat(messages)
	_check(cid > 0, "chat() retornou request_id")
	var cres2: Dictionary = await ollama.wait_result(cid)
	_check(cres2.get("ok", false), "chat completou", str(cres2.get("error", "")))
	_check(cres2.get("parsed") is Dictionary, "chat retornou JSON parseado")

# ============================================================
# RESEARCHER + OBSERVER (eventos reais)
# ============================================================

func _test_researcher() -> void:
	print("-- Researcher / Research Observer --")
	var ollama = get_node("/root/Ollama")
	var available: bool = await ollama.is_available()
	if not available:
		_skip("Researcher pipeline", "Ollama indisponível")
		return

	var path := "user://test_research_neural_%d.json" % randi()
	var nb = NeuralBrain.new()
	nb.save_path = path
	nb.load_data()

	var r = Researcher.new()
	add_child(r)  # _ready conecta autoloads reais
	r._neural = nb  # isola o cérebro do teste

	var events: Array[String] = []
	var payloads := {}
	r.research_event.connect(func(t: String, d: Dictionary) -> void:
		events.append(t)
		payloads[t] = d)

	var res: Dictionary = await r.research("redes neurais")
	_check(res is Dictionary, "research() retornou resultado")
	_check(events.size() > 0 and events[0] == "research_started", "primeiro evento é research_started", str(events))
	_check(events.has("query_generated"), "evento query_generated emitido")
	_check(events.has("research_completed") or events.has("research_failed"),
		"evento terminal emitido", str(events))
	if res.get("ok", false):
		_check(events.has("source_found"), "fontes reais encontradas (Wikipedia)")
		_check(events.has("content_read"), "conteúdo real lido")
		_check(events.has("knowledge_extracted"), "conhecimento extraído via Ollama")
		_check(nb.concept_count() + nb.synapse_count() > 0 or int(res.get("concepts", 0)) == 0,
			"extração registrada (conceitos=%s relações=%s)" % [res.get("concepts", 0), res.get("relations", 0)])
	else:
		print("  [INFO] pesquisa falhou honestamente: ", res.get("error", "?"))

	# 5) histórico persistente
	_check(FileAccess.file_exists("user://data/research_history.json"),
		"histórico de pesquisa persistido")
	var r2 = Researcher.new()
	add_child(r2)
	r2._neural = nb
	_check(r2.history.size() == r.history.size(), "histórico recarregado sem perda", "%d vs %d" % [r2.history.size(), r.history.size()])

	r.queue_free()
	r2.queue_free()
	nb.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ".tmp"))

# ============================================================
# INTEGRAÇÃO — Ollama + Neural + World + Agent
# ============================================================

func _test_integration() -> void:
	print("-- Integração --")
	var agent = Agent.new()
	add_child(agent)
	# _ready() faz await em is_available; aguarda inicialização
	for i in 600:
		if agent.needs != null and agent.memory != null:
			break
		await get_tree().process_frame

	# 12) fiação: agent usa os autoloads reais
	_check(agent._neural == get_node("/root/Neural"), "agent._neural é o autoload Neural")
	_check(agent._ollama == get_node("/root/Ollama"), "agent._ollama é o autoload Ollama")
	_check(agent._world == get_node("/root/World"), "agent._world é o autoload World")

	# percepção inclui contexto neural para o prompt
	var perc: Dictionary = agent._build_perception()
	_check(perc.has("neural_context"), "percepção inclui neural_context")
	_check(perc.has("needs") and perc.has("nearby_objects"), "percepção inclui needs e objetos")

	# experiência real via o caminho que _finish_action usa
	var nb = get_node("/root/Neural")
	var had: bool = nb.synapses.has("dormir>energia>recupera")
	var reinf_before := 0
	if had:
		reinf_before = int(nb.synapses["dormir>energia>recupera"]["reinforcements"])
	nb.learn_experience("sleep", "bed", 60.0,
		_needs_dict(0.4, 0.6, 0.5, 0.5, 0.5), _needs_dict(0.9, 0.3, 0.5, 0.5, 0.6), null)
	_check(nb.synapses.has("dormir>energia>recupera"), "Neural Brain registrou Dormir->Energia")
	if had:
		# confiança pode estar saturada (0.95) em dados reais — conta reforços
		_check(int(nb.synapses["dormir>energia>recupera"]["reinforcements"]) > reinf_before,
			"repetição reforçou sinapse existente")

	# brain_state existe e é string válida
	_check(["idle", "thinking", "generating", "executing"].has(agent.brain_state),
		"brain_state válido: %s" % agent.brain_state)

	agent.queue_free()

func _summary() -> void:
	print("=== RESULTADO: %d pass, %d fail, %d skip ===" % [_passed, _failed, _skipped])

extends CharacterBody3D
class_name Agent
## Corpo + mente da agente Nova.
## O cérebro (Ollama) decide EM MOMENTOS-CHAVE, nunca por frame.
## Este script executa as ações escolhidas e alimenta o próximo ciclo.

enum State { IDLE, GOTO, SLEEPING, RESEARCHING, EXERCISING, SITTING, OBSERVING }

signal thought_logged(text: String)
signal action_started(action: String, target: String)
signal action_finished(action: String, result: Dictionary)

var needs: Needs
var memory: Memory
var cognition: Cognition
var researcher: Researcher
var _ollama  # autoload /root/Ollama (acesso via node path: resolve em qualquer contexto)
var _world   # autoload /root/World
var _neural  # autoload /root/Neural
var personality: Dictionary = {}
var config: Dictionary = {}

var state: State = State.IDLE
var current_action: Dictionary = {}
var target_node: Node3D = null
var target_position := Vector3.ZERO
var action_elapsed := 0.0
var action_duration := 0.0
var decision_in_progress := false
var heartbeat_timer := 0.0
var _last_decide_msec := 0
const DECIDE_COOLDOWN_MS := 4000
var ollama_available := false
var _research_done := false

# ---- estado cognitivo (Thinking / Generating / Executing / Idle) ----
var brain_state := "idle"
var _chat_req := -1
var _chat_got_chunk := false
var _gen_active := 0
var _needs_before: Dictionary = {}
var _last_action_id := ""
var _decision_epoch := 0  # incrementa quando um reflexo invalida decisão em voo
var _sleep_energy_start := -1.0  # energia ao deitar — early-wake exige ganho real
var _sleep_pending := false      # exausta mas termina a ação atual antes de dormir
var _state_save_timer := 0.0
const STATE_SAVE_INTERVAL := 10.0

const SPEED := 3.0
const ARRIVE_DIST := 0.6
const INTERACT_DIST := 1.6

func _ready() -> void:
	_ollama = get_node("/root/Ollama")
	_world = get_node("/root/World")
	_neural = get_node("/root/Neural")
	needs = Needs.new()
	needs.name = "Needs"
	add_child(needs)
	memory = Memory.new()
	memory.name = "Memory"
	add_child(memory)
	cognition = Cognition.new()
	cognition.name = "Cognition"
	add_child(cognition)
	researcher = Researcher.new()
	researcher.name = "Researcher"
	add_child(researcher)
	researcher.add_to_group("researcher")
	# streaming do Ollama: acompanha fase da geração sem bloquear
	_ollama.request_started.connect(_on_ollama_started)
	_ollama.stream_chunk.connect(_on_ollama_chunk)
	_ollama.request_finished.connect(_on_ollama_finished)
	_load_configs()
	add_to_group("agents")
	call_deferred("_restore_simulation_state")
	ollama_available = await _ollama.is_available()
	memory.add_event("spawn", {"pos": [snappedf(global_position.x, 0.1), snappedf(global_position.z, 0.1)]})
	# primeira decisão após curto delay para o mundo estabilizar
	get_tree().create_timer(2.0).timeout.connect(decide)

func _load_configs() -> void:
	personality = _read_json("res://data/personality.json")
	config = _read_json("res://data/agent_config.json")

func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

# ---------------- Loop principal ----------------

func _physics_process(delta: float) -> void:
	if state == State.GOTO:
		_move_toward(target_position, delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
	velocity.y -= 9.8 * delta
	if is_on_floor() and state == State.GOTO and velocity.y < 0.0:
		velocity.y = 0.0
	move_and_slide()

func _process(delta: float) -> void:
	# ações temporizadas progridem mesmo em State.IDLE (ação "idle")
	if current_action.size() > 0 and state != State.GOTO:
		action_elapsed += delta
		_apply_state_effects(delta)
		# desperta quando a energia satura — não perde tempo dormindo "de sobra".
		# exige ganho real: se já estava cheia ao deitar, não encerra no 1º frame
		var rested := needs.energy >= 0.98 \
			and _sleep_energy_start >= 0.0 \
			and needs.energy > _sleep_energy_start + 0.01
		var duration_elapsed := action_elapsed >= action_duration
		var research_finished := state != State.RESEARCHING or _research_done
		var done := (duration_elapsed and research_finished) \
			or (state == State.SLEEPING and rested)
		if done:
			_finish_action()
	# heartbeat: reavalia periodicamente quando livre
	heartbeat_timer += delta
	var hb := float(config.get("decision", {}).get("heartbeat_interval", 40.0))
	if heartbeat_timer >= hb:
		heartbeat_timer = 0.0
		_check_decision_triggers()
	# necessidade crítica força reavaliação
	_check_urgent_needs(delta)
	_update_brain_state()
	_state_save_timer += delta
	if _state_save_timer >= STATE_SAVE_INTERVAL:
		_state_save_timer = 0.0
		_save_simulation_state()

func _exit_tree() -> void:
	_save_simulation_state()

func _save_simulation_state() -> void:
	if needs == null or _world == null or not is_inside_tree():
		return
	var object_states := {}
	for obj in get_tree().get_nodes_in_group("interactables"):
		if not (obj is Node3D):
			continue
		var object_id := str(obj.get("object_id"))
		var state_data := {}
		for property_name in ["is_occupied", "is_on", "research_progress", "lift_count", "state_info"]:
			var value = obj.get(property_name)
			if value != null:
				state_data[property_name] = value
		object_states[object_id] = state_data
	var payload := {
		"version": 1,
		"saved_at": Time.get_unix_time_from_system(),
		"world_elapsed_seconds": _world.elapsed_seconds,
		"agent": {
			"position": [global_position.x, global_position.y, global_position.z],
			"rotation_y": rotation.y,
			"needs": needs.snapshot(),
			"current_action": current_action,
			"state": int(state),
			"action_elapsed": action_elapsed,
			"action_duration": action_duration,
			"needs_before": _needs_before,
			"last_action_id": _last_action_id
		},
		"objects": object_states
	}
	get_node("/root/Database").save_json("simulation_state", payload)

func _restore_simulation_state() -> void:
	var interrupted_research_target := ""
	var payload = get_node("/root/Database").load_json("simulation_state")
	if not (payload is Dictionary) or int(payload.get("version", 0)) != 1:
		return
	_world.elapsed_seconds = maxf(0.0, float(payload.get("world_elapsed_seconds", 0.0)))
	var saved_agent = payload.get("agent", {})
	if saved_agent is Dictionary:
		var pos = saved_agent.get("position", [])
		if pos is Array and pos.size() == 3:
			global_position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		rotation.y = float(saved_agent.get("rotation_y", rotation.y))
		var saved_needs = saved_agent.get("needs", {})
		if saved_needs is Dictionary:
			for key in ["energy", "boredom", "curiosity", "conditioning", "wellbeing"]:
				if saved_needs.has(key):
					needs.set(key, clampf(float(saved_needs[key]), 0.0, 1.0))
		current_action = saved_agent.get("current_action", {}) if saved_agent.get("current_action", {}) is Dictionary else {}
		action_elapsed = maxf(0.0, float(saved_agent.get("action_elapsed", 0.0)))
		action_duration = maxf(0.0, float(saved_agent.get("action_duration", 0.0)))
		_needs_before = saved_agent.get("needs_before", {}) if saved_agent.get("needs_before", {}) is Dictionary else {}
		_last_action_id = str(saved_agent.get("last_action_id", ""))
		state = clampi(int(saved_agent.get("state", State.IDLE)), State.IDLE, State.OBSERVING)
		if not current_action.is_empty():
			var target_id := str(current_action.get("target", "none"))
			target_node = _find_target_node(target_id)
			if target_node != null and state == State.GOTO:
				target_position = target_node.global_position + _interaction_offset(target_node)
			elif state == State.RESEARCHING:
				# Requisições HTTP/LLM não sobrevivem ao processo: encerra pesquisa interrompida.
				interrupted_research_target = target_id
				current_action = {}
				_needs_before = {}
				state = State.IDLE
			else:
				if state == State.GOTO:
					current_action = {}
					state = State.IDLE
					target_node = null
	var saved_objects = payload.get("objects", {})
	if saved_objects is Dictionary:
		for obj in get_tree().get_nodes_in_group("interactables"):
			var object_id := str(obj.get("object_id"))
			var object_data = saved_objects.get(object_id, {})
			if object_data is Dictionary:
				for property_name in object_data.keys():
					if property_name in ["is_occupied", "is_on", "research_progress", "lift_count", "state_info"]:
						obj.set(property_name, object_data[property_name])
	if interrupted_research_target != "":
		var interrupted_object := _find_target_node(interrupted_research_target)
		if interrupted_object != null and interrupted_object.has_method("finish_interaction"):
			interrupted_object.finish_interaction(self)
		target_node = null
	# consistência: estado de ação sem ação válida volta para IDLE
	if current_action.is_empty() and state != State.IDLE and state != State.GOTO:
		state = State.IDLE

func _update_brain_state() -> void:
	if _chat_req > 0:
		brain_state = "generating" if _chat_got_chunk else "thinking"
	elif _gen_active > 0:
		brain_state = "generating"
	elif state == State.GOTO or (current_action.size() > 0 and state != State.IDLE):
		brain_state = "executing"
	elif current_action.size() > 0:
		brain_state = "executing"
	else:
		brain_state = "idle"

func _on_ollama_started(kind: String, _id: int) -> void:
	if kind == "generate":
		_gen_active += 1

func _on_ollama_chunk(kind: String, id: int, _delta: String) -> void:
	if kind == "chat" and id == _chat_req:
		_chat_got_chunk = true

func _on_ollama_finished(kind: String, id: int, _result: Dictionary) -> void:
	if kind == "generate":
		_gen_active = maxi(0, _gen_active - 1)
	if kind == "chat" and id == _chat_req:
		_chat_req = -1
		_chat_got_chunk = false

func _check_decision_triggers() -> void:
	if decision_in_progress:
		return
	# heartbeat só decide quando a agente está realmente livre (sem ação em curso)
	if current_action.is_empty():
		decide()

var _urgent_check_accum := 0.0
func _check_urgent_needs(delta: float) -> void:
	_urgent_check_accum += delta
	if _urgent_check_accum < 1.0:
		return
	_urgent_check_accum = 0.0
	var snap := needs.snapshot()
	# colapso fisiológico: energia esgotada força sono.
	# Com ação em andamento, primeiro ela termina — o corpo entra em
	# "conserving" (não gasta mais energia) e o sono vem ao concluir,
	# em vez de cancelar a pesquisa/exercício no meio.
	var energy := float(snap.get("energy", 1.0))
	if energy <= 0.05 and state != State.SLEEPING \
			and str(current_action.get("action", "")) != "sleep":
		var busy := not current_action.is_empty() and state != State.IDLE
		if energy <= 0.01 or not busy:
			_force_sleep_reflex()
		elif not _sleep_pending:
			_sleep_pending = true
			needs.conserving = true
			memory.add_event("sleep_pending", {
				"energy": energy,
				"action": str(current_action.get("action", ""))})
		return
	var threshold := float(config.get("decision", {}).get("urgent_need_threshold", 0.25))
	for k in snap.keys():
		# boredom e curiosity são impulsos (valor alto = precisa agir);
		# as demais são déficits (valor baixo = precisa agir)
		var badness: float = float(snap[k]) if k in ["boredom", "curiosity"] \
			else (1.0 - float(snap[k]))
		if badness >= (1.0 - threshold):
			if not decision_in_progress and state != State.SLEEPING:
				decide()
			return

# ---------------- Movimento ----------------

func _move_toward(dest: Vector3, delta: float) -> void:
	var to_target := dest - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist <= ARRIVE_DIST:
		velocity.x = 0.0
		velocity.z = 0.0
		_arrive()
		return
	var dir := to_target.normalized()
	# rotaciona suavemente para o alvo
	var target_angle := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_angle, 10.0 * delta)
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED

func _arrive() -> void:
	if state == State.GOTO:
		_interact_with_target()
		_start_action_state()
		_save_simulation_state()

func _interact_with_target() -> void:
	if target_node == null or not is_instance_valid(target_node):
		return
	if target_node.has_method("interact"):
		target_node.interact(self)

func _release_target() -> void:
	if target_node != null and is_instance_valid(target_node) and target_node.has_method("finish_interaction"):
		target_node.finish_interaction(self)

# ---------------- Ações ----------------

func _start_action_state() -> void:
	var action := str(current_action.get("action", "idle"))
	match action:
		"sleep":
			state = State.SLEEPING
			needs.conserving = false
			_sleep_energy_start = needs.energy
		"research":
			state = State.RESEARCHING
			_research_done = false
			var topic := str(current_action.get("topic", "inteligência artificial"))
			_do_research(topic)
		"exercise":
			state = State.EXERCISING
		"sit":
			state = State.SITTING
		_:
			# idle/observe não precisam de objeto: executam direto
			_begin_timed_state()
	action_elapsed = 0.0

func _begin_timed_state() -> void:
	var action := str(current_action.get("action", "idle"))
	if action == "observe":
		state = State.OBSERVING
	else:
		# "idle" e qualquer ação sem estado próprio viram espera temporizada
		state = State.IDLE
	action_elapsed = 0.0

## Gasto de energia respeita "conserving": com sleep pendente o corpo
## não gasta mais — só termina a ação e dorme.
func _energy_delta(amount: float) -> void:
	if needs.conserving and amount < 0.0:
		return
	needs.modify("energy", amount)

func _apply_state_effects(delta: float) -> void:
	match state:
		State.SLEEPING:
			# recupera energia proporcionalmente à duração planejada
			var rate: float = 1.2 / maxf(action_duration, 1.0)
			needs.modify("energy", rate * delta)
			needs.modify("boredom", -0.002 * delta)
		State.EXERCISING:
			needs.modify("conditioning", 0.004 * delta)
			_energy_delta(-0.003 * delta)
			needs.modify("wellbeing", 0.001 * delta)
		State.SITTING:
			needs.modify("boredom", -0.0015 * delta)
			needs.modify("energy", 0.0008 * delta)
		State.RESEARCHING:
			needs.modify("curiosity", -0.002 * delta)
			_energy_delta(-0.0015 * delta)
			needs.modify("boredom", -0.001 * delta)
		State.OBSERVING:
			needs.modify("curiosity", 0.001 * delta)
			needs.modify("boredom", -0.0005 * delta)

func _finish_action() -> void:
	var action := str(current_action.get("action", "idle"))
	_release_target()
	var after := needs.snapshot()
	var result := {
			"action": action,
			"target": str(current_action.get("target", "none")),
			"duration": action_elapsed,
			"needs_after": after
		}
	# Neural Brain aprende com a experiência real (antes -> depois)
	if _needs_before.size() > 0 and _neural != null:
		_neural.learn_experience(
			action, str(current_action.get("target", "none")), action_elapsed,
			_needs_before, after, current_action.get("goal"))
	_last_action_id = action
	_needs_before = {}
	# efeitos colaterais de conclusão
	match action:
		"sleep":
			memory.add_event("sleep", {"energy_gained": result["needs_after"]["energy"]})
			memory.reinforce("sleep", 0.05)
		"research":
			# research_done já é registrado por _research_async com detalhes
			# (fontes/conceitos); aqui só reforça a preferência da ação
			memory.reinforce("research", 0.08)
		"exercise":
			memory.add_event("exercise", {"conditioning": result["needs_after"]["conditioning"]})
			memory.reinforce("exercise", 0.05)
		"sit":
			memory.add_event("sit", {})
		"observe":
			memory.add_event("observe", {"objects_seen": _visible_objects().size()})
		"idle":
			memory.add_event("idle", {})
	action_finished.emit(action, result)
	memory.save_data()
	current_action = {}
	target_node = null
	state = State.IDLE
	_save_simulation_state()
	# ciclo: termina -> observa resultado -> decide próxima
	decide()

func _do_research(topic: String) -> void:
	_research_async(topic)

func _research_async(topic: String) -> void:
	var res: Dictionary = await researcher.research(topic)
	if res.get("ok", false):
		# confiança proporcional à corroboração: mais fontes independentes
		# sustentando o tema => conhecimento mais confiável.
		# Sem extração via LLM (degraded), o "summary" é texto bruto da fonte:
		# confiança baixa, nunca corroborada.
		var kconf := minf(0.9, 0.5 + 0.1 * int(res.get("sources", 0)))
		if bool(res.get("degraded", false)):
			kconf = minf(kconf, 0.3)
		memory.add_knowledge(topic, str(res.get("summary", "")), kconf)
		memory.add_event("research_done", {
			"topic": topic, "sources": res.get("sources", 0),
			"concepts": res.get("concepts", 0)
		})
	else:
		memory.add_event("research_failed", {"topic": topic, "error": res.get("error", "")})
	_research_done = true
	# A atividade de pesquisa só termina depois que o pipeline real termina.
	if str(current_action.get("action", "")) == "research" and action_elapsed >= action_duration:
		_finish_action()

# ---------------- Percepção ----------------

func _visible_objects() -> Array:
	var out := []
	var range_m := float(config.get("sensors", {}).get("vision_range", 8.0))
	for node in get_tree().get_nodes_in_group("interactables"):
		var d := global_position.distance_to(node.global_position)
		if d <= range_m:
			out.append({
				"id": node.get("object_id"),
				"name": node.get("display_name"),
				"type": node.get("object_type"),
				"distance": snappedf(d, 0.1),
				"state": node.get("state_info") if node.get("state_info") != null else ""
			})
	return out

func _build_perception() -> Dictionary:
	var neural_ctx := {}
	if _neural != null:
		neural_ctx = _neural.recall_for_agent(
			needs.snapshot(), _last_action_id, memory.active_goals())
	return {
		"time": _world.clock_string(),
		"position": [snappedf(global_position.x, 0.1), snappedf(global_position.z, 0.1)],
		"needs": needs.snapshot(),
		"current_action": current_action,
		"nearby_objects": _visible_objects(),
		"state": State.keys()[state],
		"personality": personality.get("traits", {}),
		"neural_context": neural_ctx,
		"recent_actions": _recent_action_ids(6),
	}

## Últimas ações decididas (mais recente primeiro) — o modelo vê a repetição.
func _recent_action_ids(n: int) -> Array:
	var out: Array = []
	var events: Array = memory.events
	for i in range(events.size() - 1, -1, -1):
		var e: Dictionary = events[i]
		if str(e.get("type", "")) == "decision":
			out.append(str(e.get("data", {}).get("action", "?")))
			if out.size() >= n:
				break
	return out

## Quantas vezes seguidas a ação aparece no fim do histórico de decisões.
func _action_streak(action_id: String) -> int:
	var streak := 0
	var events: Array = memory.events
	for i in range(events.size() - 1, -1, -1):
		var e: Dictionary = events[i]
		if str(e.get("type", "")) != "decision":
			continue
		if str(e.get("data", {}).get("action", "")) == action_id:
			streak += 1
		else:
			break
	return streak

## Tópicos de pesquisa de fallback quando uma ação alternativa precisa
## de tema e o LLM não forneceu um válido.
const FALLBACK_TOPICS := [
	"inteligência artificial", "redes neurais", "aprendizado de máquina",
	"psicologia cognitiva", "filosofia da mente", "neurociência"
]

func _suggest_topic() -> String:
	var candidates: Array = []
	for t in FALLBACK_TOPICS:
		if _similar_known_topic(t) == "":
			candidates.append(t)
	if candidates.is_empty():
		return FALLBACK_TOPICS[randi() % FALLBACK_TOPICS.size()]
	return str(candidates[randi() % candidates.size()])

## Retorna o tópico já pesquisado mais similar ao texto (ou "" se inédito).
func _similar_known_topic(topic: String) -> String:
	if _neural == null:
		return ""
	for known in memory.knowledge_topics():
		if known is String and known != "" \
				and _neural.topic_similarity(topic, known) >= 0.8:
			return known
	return ""

## Escolhe ação alternativa para a necessidade mais urgente, evitando a banida.
func _pick_diverse_action(banned: String) -> Dictionary:
	var urgent := needs.most_urgent()
	var snap := needs.snapshot()
	var action := "idle"
	var target := "none"
	match urgent:
		"energy":
			action = "sleep"
			target = "bed"
		"boredom":
			if snap["curiosity"] > 0.5:
				action = "research"
				target = "computer"
			else:
				action = "sit"
				target = "chair"
		"curiosity":
			action = "research"
			target = "computer"
		"conditioning":
			action = "exercise"
			target = "weights"
		_:
			action = "exercise"
			target = "weights"
	if action == banned:
		if banned == "research":
			action = "exercise"
			target = "weights"
		else:
			action = "research"
			target = "computer"
	var out := {"action": action, "target": target, "duration": 60.0}
	if action == "research":
		out["topic"] = _suggest_topic()
	return out

# ---------------- Decisão (cérebro) ----------------

func decide() -> void:
	if decision_in_progress or not current_action.is_empty():
		return
	# sono pendente: ação concluída com energia crítica — dorme sem LLM
	if _sleep_pending:
		_sleep_pending = false
		needs.conserving = false
		_apply_decision({
			"thought": "Estou exausta — preciso dormir agora.",
			"action": "sleep", "target": "bed",
			"duration_seconds": 90.0, "topic": "", "goal": null,
			"reflex": true
		})
		return
	if Time.get_ticks_msec() - _last_decide_msec < DECIDE_COOLDOWN_MS:
		return
	_last_decide_msec = Time.get_ticks_msec()
	# Trava antes do await: impede duas decisões simultâneas durante o check HTTP.
	decision_in_progress = true
	var epoch := _decision_epoch
	ollama_available = await _ollama.is_available()
	if epoch != _decision_epoch:
		decision_in_progress = false
		return
	if not ollama_available:
		decision_in_progress = false
		_fallback_decide()
		return
	var perception := _build_perception()
	var memory_summary := memory.summarize(
		int(config.get("memory", {}).get("recent_events_in_prompt", 12))
	)
	var messages := PromptBuilder.build_decision_messages(perception, memory_summary)
	# streaming: sem timeout artificial — o modelo decide o ritmo
	var req_id: int = _ollama.chat(messages)
	if req_id < 0:
		decision_in_progress = false
		_fallback_decide()
		return
	_chat_req = req_id
	_chat_got_chunk = false
	var res: Dictionary = await _ollama.wait_result(req_id)
	decision_in_progress = false
	_chat_req = -1
	_chat_got_chunk = false
	# resposta obsoleta: um reflexo fisiológico assumiu o controle entretanto
	if epoch != _decision_epoch:
		return
	if not res.get("ok", false):
		ollama_available = await _ollama.is_available(true)
		_fallback_decide()
		return
	var data = res.get("parsed", {})
	if not (data is Dictionary) or data.is_empty():
		ollama_available = await _ollama.is_available(true)
		_fallback_decide()
		return
	_apply_decision(data)

func _force_sleep_reflex() -> void:
	# corpo assume: cancela decisão e pesquisa pendentes antes de dormir.
	_decision_epoch += 1
	_sleep_pending = false
	needs.conserving = false
	if state == State.RESEARCHING and researcher != null:
		researcher.cancel()
	if _chat_req > 0:
		_ollama.cancel(_chat_req)
	decision_in_progress = false
	memory.add_event("reflex", {"reason": "energy_exhausted", "energy": needs.energy})
	_apply_decision({
		"thought": "Estou exausta demais para continuar — meu corpo me força a dormir.",
		"action": "sleep", "target": "bed",
		"duration_seconds": 90.0, "topic": "", "goal": null,
		"reflex": true
	})

func _apply_decision(data: Dictionary) -> void:
	if not current_action.is_empty():
		_release_target()
	# Não permita que JSON livre do LLM invente ações ou associe alvos incompatíveis.
	var allowed_targets := {
		"sleep": "bed", "research": "computer", "exercise": "weights",
		"sit": "chair", "idle": "none", "observe": "none"
	}
	var requested_action := str(data.get("action", ""))
	var requested_target := str(data.get("target", ""))
	if not allowed_targets.has(requested_action) or str(allowed_targets.get(requested_action, "")) != requested_target:
		memory.add_event("invalid_decision", {
			"action": requested_action.substr(0, 80),
			"target": requested_target.substr(0, 80)
		})
		_fallback_decide()
		return
	# ação interrompida ainda produziu efeitos: registra a experiência parcial
	if current_action.size() > 0 and _needs_before.size() > 0 and _neural != null:
		_neural.learn_experience(
			str(current_action.get("action", "")),
			str(current_action.get("target", "none")), action_elapsed,
			_needs_before, needs.snapshot(), current_action.get("goal"))
	_needs_before = {}
	var thought := str(data.get("thought", ""))
	var action := str(data.get("action", "idle"))
	var target := str(data.get("target", "none"))
	var duration := clampf(float(data.get("duration_seconds", 30.0)),
		float(config.get("decision", {}).get("min_action_seconds", 15.0)),
		float(config.get("decision", {}).get("max_action_seconds", 240.0)))
	var forced_topic := ""
	# saciedade: não volta a dormir sem estar cansada — evita loop de sono.
	# alinhado à política do prompt (dormir < ~0.4; zona cinza até 0.65).
	# O substituto é contextual (necessidade urgente), não sempre observe.
	if action == "sleep" and needs.energy >= 0.65:
		var alt := _pick_diverse_action("sleep")
		memory.add_event("decision_adjusted", {
			"requested": "sleep", "energy": needs.energy,
			"substitute": str(alt["action"])})
		action = str(alt["action"])
		target = str(alt["target"])
		duration = float(alt["duration"])
		forced_topic = str(alt.get("topic", ""))
	# anti-loop: mesma ação 3+ vezes seguidas força alternativa pela necessidade
	var streak := _action_streak(action)
	if streak >= 3:
		var alt := _pick_diverse_action(action)
		memory.add_event("loop_broken", {
			"streak": streak, "from": action, "to": str(alt["action"])})
		action = str(alt["action"])
		target = str(alt["target"])
		duration = float(alt["duration"])
		forced_topic = str(alt.get("topic", ""))
	# curiosidade saturada: é um impulso, não déficit — se o modelo insiste
	# em ações passivas com curiosity no máximo e não pesquisou há pouco,
	# a pesquisa é forçada (mesmo padrão do guard de saciedade do sono)
	if action in ["sit", "idle", "observe"] and needs.curiosity >= 0.9:
		var researched_recently := false
		var decisions_seen := 0
		for i in range(memory.events.size() - 1, -1, -1):
			var e: Dictionary = memory.events[i]
			if str(e.get("type", "")) != "decision":
				continue
			decisions_seen += 1
			if str(e.get("data", {}).get("action", "")) == "research":
				researched_recently = true
				break
			if decisions_seen >= 8:
				break
		if not researched_recently:
			memory.add_event("decision_adjusted", {
				"requested": action, "reason": "curiosity_saturated",
				"curiosity": needs.curiosity, "substitute": "research"})
			action = "research"
			target = "computer"
			duration = minf(duration, 120.0)
			forced_topic = _suggest_topic()
	# pesquisa sem tópico válido não pode executar (geraria fontes aleatórias)
	if action == "research":
		var topic_raw: Variant = data.get("topic")
		var llm_topic := str(topic_raw) if topic_raw is String else ""
		var topic_str := forced_topic if forced_topic != "" else llm_topic
		if topic_str.strip_edges().length() < 3:
			memory.add_event("decision_adjusted", {
				"requested": "research", "reason": "empty_topic"})
			action = "observe"
			target = "none"
			duration = minf(duration, 30.0)
			forced_topic = ""
		else:
			# anti-repetição temática: tópico muito similar a um já pesquisado
			# é substituído por sugestão inédita (evita re-pesquisar o mesmo)
			var dup_of := _similar_known_topic(topic_str)
			if dup_of != "":
				var fresh := _suggest_topic()
				if _similar_known_topic(fresh) == "":
					memory.add_event("decision_adjusted", {
						"requested": "research", "reason": "topic_repeat",
						"original": topic_str.left(60), "substitute": fresh})
					forced_topic = fresh
				else:
					forced_topic = topic_str
			else:
				forced_topic = topic_str
	if thought != "":
		thought_logged.emit(thought)
		memory.add_event("thought", {"text": thought})
	var goal: Variant = data.get("goal")
	if goal is String and goal != "":
		memory.add_goal(goal)
	var topic_v: Variant = data.get("topic")
	var final_topic := forced_topic if forced_topic != "" \
		else (str(topic_v) if topic_v is String else "")
	current_action = {
		"action": action,
		"target": target,
		"duration_seconds": duration,
		"topic": final_topic,
		"goal": goal if goal is String else "",
		"reflex": bool(data.get("reflex", false)),
		"decided_at": _world.clock_string()
	}
	_needs_before = needs.snapshot()
	# resolve objeto alvo
	target_node = _find_target_node(target)
	if target_node != null and action != "idle" and action != "observe":
		action_duration = duration
		# ponto de interação: em frente ao objeto
		var offset := _interaction_offset(target_node)
		target_position = target_node.global_position + offset
		state = State.GOTO
	else:
		# ação sem deslocamento
		action_duration = duration
		_begin_timed_state()
	action_started.emit(action, target)
	# pensamento já foi gravado como evento "thought" — não duplicar aqui
	memory.add_event("decision", {
		"action": action, "target": target,
		"duration": duration
	})
	_save_simulation_state()

func _find_target_node(target_id: String) -> Node3D:
	if target_id == "" or target_id == "none":
		return null
	for node in get_tree().get_nodes_in_group("interactables"):
		if str(node.get("object_id")) == target_id:
			return node
	return null

func _interaction_offset(obj: Node3D) -> Vector3:
	# fica à frente do objeto, do lado do agente
	var dir := (global_position - obj.global_position)
	dir.y = 0.0
	if dir.length() < 0.01:
		dir = Vector3(0, 0, 1)
	return dir.normalized() * INTERACT_DIST

# ---------------- Fallback sem Ollama ----------------

func _fallback_decide() -> void:
	var urgent := needs.most_urgent()
	var snap := needs.snapshot()
	var action := "idle"
	var target := "none"
	match urgent:
		"energy":
			action = "sleep"
			target = "bed"
		"boredom":
			if snap["curiosity"] > 0.5:
				action = "research"
				target = "computer"
			else:
				action = "observe"
		"curiosity":
			action = "research"
			target = "computer"
		"conditioning":
			action = "exercise"
			target = "weights"
	if action == "idle" and randf() < 0.3:
		action = "observe"
	current_action = {
		"action": action, "target": target,
		"duration_seconds": 45.0,
		"topic": _suggest_topic() if action == "research" else "",
		"decided_at": _world.clock_string(),
		"fallback": true
	}
	_needs_before = needs.snapshot()
	target_node = _find_target_node(target)
	if target_node != null:
		action_duration = 45.0
		target_position = target_node.global_position + _interaction_offset(target_node)
		state = State.GOTO
	else:
		action_duration = 45.0
		_begin_timed_state()
	action_started.emit(action, target)
	memory.add_event("fallback_decision", {"action": action, "urgent_need": urgent})
	_save_simulation_state()

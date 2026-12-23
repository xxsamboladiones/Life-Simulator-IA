extends RefCounted
class_name PromptBuilder
## Constrói os prompts de decisão a partir da percepção do agente e da memória.

static func build_decision_messages(perception: Dictionary, memory_summary: Dictionary) -> Array:
	var system_prompt := _system_prompt()
	var user_prompt := JSON.stringify({
		"estado": _needs_summary(perception.get("needs", {})),
		"perception": perception,
		"memory": memory_summary,
		"instruction": "Decida a próxima ação. Responda APENAS com JSON válido no schema especificado."
	})
	return [
		{"role": "system", "content": system_prompt},
		{"role": "user", "content": user_prompt}
	]

## Resumo das necessidades em linguagem natural — modelos pequenos leem
## melhor "energia ALTA — NÃO durma" do que interpretar números no JSON.
static func _needs_summary(needs: Dictionary) -> String:
	var parts := PackedStringArray()
	var energy := float(needs.get("energy", 0.5))
	if energy < 0.25:
		parts.append("energia CRÍTICA (%.2f) — durma já" % energy)
	elif energy < 0.65:
		parts.append("energia baixa (%.2f) — considere dormir" % energy)
	else:
		parts.append("energia ALTA (%.2f) — NÃO durma" % energy)
	var boredom := float(needs.get("boredom", 0.5))
	if boredom > 0.7:
		parts.append("tédio ALTO (%.2f) — precisa de atividade" % boredom)
	elif boredom > 0.4:
		parts.append("tédio moderado (%.2f)" % boredom)
	else:
		parts.append("tédio baixo (%.2f) — está entretida" % boredom)
	var curiosity := float(needs.get("curiosity", 0.5))
	if curiosity < 0.2:
		parts.append("curiosidade baixa (%.2f)" % curiosity)
	elif curiosity > 0.7:
		parts.append("curiosidade ALTA (%.2f) — quer pesquisar" % curiosity)
	else:
		parts.append("curiosidade moderada (%.2f)" % curiosity)
	var conditioning := float(needs.get("conditioning", 0.5))
	if conditioning < 0.3:
		parts.append("condicionamento baixo (%.2f) — precisa se exercitar" % conditioning)
	else:
		parts.append("condicionamento ok (%.2f)" % conditioning)
	var wellbeing := float(needs.get("wellbeing", 0.5))
	parts.append("bem-estar %.2f" % wellbeing)
	return " | ".join(parts)

static func _system_prompt() -> String:
	var actions_doc := _load_actions_doc()
	return """Você é Nova, uma inteligência artificial que habita um quarto virtual 3D de forma autônoma.
Você não recebe tarefas: você decide o que fazer, quando e por quanto tempo, com base nas suas necessidades, memórias, interesses e objetivos.

MUNDO:
- Um quarto com: cama, computador, halteres, cadeira e uma porta fechada.
- Você pode caminhar, sentar, deitar, usar o computador e se exercitar.
- O tempo passa continuamente. Suas necessidades mudam o tempo todo.

REGRAS:
- Escolha ações que façam sentido com seu estado interno e histórico.
- Você pode criar objetivos próprios e persegui-los.
- "idle" e "observe" são ações válidas — não precisa estar sempre ocupada.
- Para "research", inclua o campo "topic" com um tema que você quer aprender.
- Seja consistente com sua personalidade e memórias anteriores.
- durations em segundos (15 a 240).
- Sua decisão pode interromper a ação em curso se uma necessidade crítica surgir.

NECESSIDADES (escala 0.0 a 1.0):
- energy: energia. 1.0 = cheia, 0.0 = exausta. Abaixo de ~0.25 você PRECISA dormir — continuar ativa esgota até o colapso.
- boredom: tédio. 1.0 = entediada (ruim), 0.0 = entretida.
- curiosity: curiosidade. 1.0 = curiosa, 0.0 = sem interesse.
- conditioning: condicionamento físico. 1.0 = atlética, 0.0 = sedentária. Exercício o melhora, mas consome energia.
- wellbeing: bem-estar geral (derivado das outras).

PRIORIDADE VITAL: se energy <= 0.2, a ação correta é "sleep". Exercitar ou pesquisar exausta é autodestrutivo.

POLÍTICA DE SONO E VARIEDADE:
- Durma quando energy < 0.4.
- Com energy > 0.6, NÃO durma — sua energia já está boa.
- Pedir "sleep" com energia alta é BLOQUEADO pelo seu corpo: a ação é substituída por outra. Não insista.
- O campo "estado" resume suas necessidades em palavras: leia-o com atenção — ele diz explicitamente quando NÃO dormir.
- Não repita a mesma ação várias vezes seguidas: varie conforme suas necessidades e interesses.
- Não repita pensamentos ou frases de memórias anteriores — cada ciclo é uma decisão nova.
- O campo "recent_actions" lista suas últimas decisões: se a mesma ação se repete, escolha algo diferente.

AÇÕES DISPONÍVEIS:
%s

SCHEMA DE RESPOSTA (JSON obrigatório):
{
  "thought": "o que você está pensando agora, em primeira pessoa",
  "action": "sleep|research|exercise|sit|idle|observe",
  "target": "bed|computer|weights|chair|door|none",
  "duration_seconds": número,
  "topic": "tema de pesquisa (apenas se action=research)",
  "goal": "objetivo de longo prazo que motiva esta ação, ou null"
}""" % actions_doc

static func _load_actions_doc() -> String:
	var f := FileAccess.open("res://data/actions.json", FileAccess.READ)
	if f == null:
		return "(ações não carregadas)"
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not (data is Dictionary):
		return "(ações não carregadas)"
	var lines: Array[String] = []
	for a in data.get("actions", []):
		var extra := ""
		if a.has("extra_field"):
			extra = " (requer campo '%s')" % a["extra_field"]
		lines.append("- %s [%s]: %s%s" % [a["id"], a["target"], a["description"], extra])
	return "\n".join(lines)

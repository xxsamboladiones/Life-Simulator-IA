extends Node
class_name OllamaClient
## Cliente Ollama com STREAMING real via HTTPClient (não HTTPRequest).
## - Sem timeout artificial em gerações (cancelamento é explícito via cancel()).
## - Respostas NDJSON processadas progressivamente (stream_chunk).
## - Não bloqueia a thread principal: poll em _process.
## - Erros tipados: CONNECTION, HTTP, PARSE, CANCELLED, BUSY, EMPTY.
## - Controle de concorrência: 1 chat + 1 generate simultâneos.
## - Log de todas as gerações (duração, status, erro) persistido em JSON.

signal request_started(kind: String, request_id: int)
signal stream_chunk(kind: String, request_id: int, delta: String)
signal request_finished(kind: String, request_id: int, result: Dictionary)
signal availability_changed(available: bool)
signal availability_check_finished(available: bool)

enum ErrorKind { NONE, BUSY, CONNECTION, HTTP, PARSE, CANCELLED, EMPTY }

var base_url: String = "http://127.0.0.1:11434"
var model: String = "qwen2.5:3b"

const MAX_CONCURRENT := 2
const LOG_CAP := 100

var generation_log: Array = []

var _requests := {}        # id -> request dict
var _finished := {}        # id -> result dict (para wait_result)
var _next_id := 0
var _tags_http: HTTPRequest
var _cache: Dictionary = {"checked": false, "ok": false, "msec": 0}
var _tags_epoch := 0
var _tags_done_epoch := -1
var _tags_ok := false
var _tags_check_in_progress := false
var _tags_completed_count := 0

func _ready() -> void:
	_tags_http = HTTPRequest.new()
	add_child(_tags_http)
	_tags_http.request_completed.connect(_on_tags_completed)
	_load_config()
	_load_log()

func _load_config() -> void:
	var f := FileAccess.open("res://data/agent_config.json", FileAccess.READ)
	if f == null:
		return
	var cfg = JSON.parse_string(f.get_as_text())
	f.close()
	if cfg is Dictionary and cfg.has("ollama"):
		base_url = cfg["ollama"].get("base_url", base_url)
		model = cfg["ollama"].get("model", model)

# ---------------- Loop de polling (não bloqueia) ----------------

func _process(_delta: float) -> void:
	for id in _requests.keys():
		_poll_request(id)

func _poll_request(id: int) -> void:
	var req = _requests.get(id)
	if req == null:
		return
	var c: HTTPClient = req["client"]
	c.poll()  # obrigatório: drive a máquina de estados do HTTPClient
	match c.get_status():
		HTTPClient.STATUS_CONNECTED:
			if not req["sent"]:
				_send_request(req)
		HTTPClient.STATUS_REQUESTING:
			pass
		HTTPClient.STATUS_BODY:
			var code := c.get_response_code()
			if code != 200:
				_finish_request(id, _err(ErrorKind.HTTP, "HTTP %d" % code, req))
				return
			_read_body(req)
		HTTPClient.STATUS_CONNECTION_ERROR, \
		HTTPClient.STATUS_CANT_CONNECT, \
		HTTPClient.STATUS_CANT_RESOLVE, \
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			_finish_request(id, _err(ErrorKind.CONNECTION, "falha de conexão com %s" % base_url, req))
		HTTPClient.STATUS_DISCONNECTED:
			if not req["done"] and not req.get("cancelled", false):
				# conexão caiu antes do done:true
				if req["content"].length() > 0:
					_finish_request(id, _err(ErrorKind.CONNECTION, "conexão encerrada antes do done", req, req["content"]))
				else:
					_finish_request(id, _err(ErrorKind.CONNECTION, "conexão encerrada sem resposta", req))

func _send_request(req: Dictionary) -> void:
	req["sent"] = true
	var c: HTTPClient = req["client"]
	var err := c.request(HTTPClient.METHOD_POST, req["path"], req["headers"], req["body"])
	if err != OK:
		_finish_request(int(req["id"]), _err(ErrorKind.CONNECTION, "request() falhou: %d" % err, req))

func _read_body(req: Dictionary) -> void:
	var c: HTTPClient = req["client"]
	var chunk := c.read_response_body_chunk()
	if chunk.size() > 0:
		# PackedByteArray tem copy-on-write: precisa escrever de volta no dict
		var buf: PackedByteArray = req["buffer"]
		buf.append_array(chunk)
		req["buffer"] = buf
		_drain_lines(req)

func _find_byte(buf: PackedByteArray, b: int) -> int:
	for i in buf.size():
		if buf[i] == b:
			return i
	return -1

func _drain_lines(req: Dictionary) -> void:
	var buf: PackedByteArray = req["buffer"]
	while true:
		var idx := _find_byte(buf, 10)  # '\n'
		if idx < 0:
			break
		var line_bytes := buf.slice(0, idx)
		buf = buf.slice(idx + 1)
		var line := line_bytes.get_string_from_utf8().strip_edges()
		if line.is_empty():
			continue
		var json = JSON.parse_string(line)
		if not (json is Dictionary):
			continue
		# Ollama stream: {"message":{"content":"..."},"done":false} ou {"response":"...","done":false}
		var delta := ""
		if req["kind"] == "chat":
			var msg = json.get("message", {})
			if msg is Dictionary:
				delta = str(msg.get("content", ""))
		else:
			delta = str(json.get("response", ""))
		if delta != "":
			req["content"] += delta
			req["got_chunk"] = true
			stream_chunk.emit(req["kind"], req["id"], delta)
		if json.get("done", false):
			req["done"] = true
			req["eval_count"] = int(json.get("eval_count", 0))
			req["prompt_eval_count"] = int(json.get("prompt_eval_count", 0))
			var id: int = req["id"]
			_finish_request(id, _ok(req))
			return
	req["buffer"] = buf

func _ok(req: Dictionary) -> Dictionary:
	var duration := Time.get_ticks_msec() - int(req["start"])
	var result := {
		"ok": true,
		"kind": req["kind"],
		"content": req["content"],
		"duration_ms": duration,
		"eval_count": int(req.get("eval_count", 0)),
		"prompt_eval_count": int(req.get("prompt_eval_count", 0)),
		"error_kind": ErrorKind.NONE,
		"error": ""
	}
	# chat com format=json: tenta parsear o content acumulado
	if req["kind"] == "chat" and req.get("use_json", true):
		var parsed = JSON.parse_string(_strip_json_fences(req["content"]))
		if parsed is Dictionary:
			result["parsed"] = parsed
	return result

func _strip_json_fences(text: String) -> String:
	var t := text.strip_edges()
	if t.begins_with("```"):
		var lines := t.split("\n")
		lines.remove_at(0)
		if lines.size() > 0 and lines[lines.size() - 1].strip_edges() == "```":
			lines.remove_at(lines.size() - 1)
		t = "\n".join(lines)
	return t

func _err(kind: int, msg: String, req: Dictionary, partial := "") -> Dictionary:
	return {
		"ok": false,
		"kind": req["kind"],
		"content": partial if partial != "" else req["content"],
		"duration_ms": Time.get_ticks_msec() - int(req["start"]),
		"eval_count": 0,
		"prompt_eval_count": 0,
		"error_kind": kind,
		"error": msg
	}

func _finish_request(id: int, result: Dictionary) -> void:
	if not _requests.has(id):
		return
	var req = _requests[id]
	req["client"].close()
	_requests.erase(id)
	_finished[id] = result
	_log_generation(result)
	request_finished.emit(result["kind"], id, result)

# ---------------- API pública ----------------

func _has_kind(kind: String) -> bool:
	for id in _requests.keys():
		if _requests[id]["kind"] == kind:
			return true
	return false

## Chat com o modelo (streaming). Retorna request_id (>0) ou -1 se ocupado.
## Resultado via wait_result(id) ou signal request_finished.
func chat(messages: Array, use_json_format: bool = true) -> int:
	if _has_kind("chat") or _requests.size() >= MAX_CONCURRENT:
		return -1
	_next_id += 1
	var id := _next_id
	var payload := {
		"model": model,
		"messages": messages,
		"stream": true,
		"keep_alive": "30m",
		# num_ctx 4096: alinhado ao limite configurado no Ollama (default do
		# servidor). Cobre o maior prompt do sistema (extração ~6k chars de
		# corpus ≈ 2k tokens + instruções + saída JSON) com margem.
		"options": {"temperature": 0.7, "num_ctx": 4096, "num_predict": 1024}
	}
	if use_json_format:
		payload["format"] = "json"
	var host_port := _parse_base()
	_requests[id] = {
		"id": id, "kind": "chat", "client": _new_client(host_port),
		"path": "/api/chat",
		"headers": PackedStringArray(["Content-Type: application/json"]),
		"body": JSON.stringify(payload),
		"sent": false, "done": false, "got_chunk": false,
		"buffer": PackedByteArray(), "content": "",
		"start": Time.get_ticks_msec(), "use_json": use_json_format,
		"eval_count": 0, "prompt_eval_count": 0
	}
	request_started.emit("chat", id)
	return id

## Geração de texto livre (streaming). Retorna request_id ou -1.
func generate(prompt: String) -> int:
	if _has_kind("generate") or _requests.size() >= MAX_CONCURRENT:
		return -1
	_next_id += 1
	var id := _next_id
	var payload := {
		"model": model,
		"prompt": prompt,
		"stream": true,
		"keep_alive": "30m",
		"options": {"temperature": 0.8, "num_ctx": 4096}
	}
	var host_port := _parse_base()
	_requests[id] = {
		"id": id, "kind": "generate", "client": _new_client(host_port),
		"path": "/api/generate",
		"headers": PackedStringArray(["Content-Type: application/json"]),
		"body": JSON.stringify(payload),
		"sent": false, "done": false, "got_chunk": false,
		"buffer": PackedByteArray(), "content": "",
		"start": Time.get_ticks_msec(), "use_json": false,
		"eval_count": 0, "prompt_eval_count": 0
	}
	request_started.emit("generate", id)
	return id

## Cancela uma requisição explicitamente.
func cancel(id: int) -> void:
	if not _requests.has(id):
		return
	var req = _requests[id]
	req["cancelled"] = true
	req["client"].close()
	_requests.erase(id)
	var result := _err(ErrorKind.CANCELLED, "cancelado pelo usuário", req)
	_finished[id] = result
	_log_generation(result)
	request_finished.emit(result["kind"], id, result)

## Aguarda o resultado de um request_id (corrotina). {} se id inválido.
func wait_result(id: int) -> Dictionary:
	if id <= 0:
		return {}
	while not _finished.has(id):
		await request_finished
	var r: Dictionary = _finished[id]
	_finished.erase(id)
	return r

func is_busy(kind := "") -> bool:
	if kind == "":
		return _requests.size() > 0
	return _has_kind(kind)

func _new_client(host_port: Dictionary) -> HTTPClient:
	var c := HTTPClient.new()
	c.connect_to_host(str(host_port["host"]), int(host_port["port"]))
	return c

func _parse_base() -> Dictionary:
	# "http://localhost:11434" -> {host, port}
	var s := base_url.strip_edges()
	if s.begins_with("http://"):
		s = s.substr(7)
	elif s.begins_with("https://"):
		s = s.substr(8)
	var host := s
	var port := 11434
	var colon := s.find(":")
	if colon >= 0:
		host = s.substr(0, colon)
		port = int(s.substr(colon + 1).split("/")[0])
	return {"host": host, "port": port}

# ---------------- Disponibilidade (check rápido, com timeout) ----------------

const RECHECK_INTERVAL_MS := 60000

func is_available(force := false) -> bool:
	var now := Time.get_ticks_msec()
	if _cache["checked"]:
		var age := now - int(_cache.get("msec", 0))
		if _cache["ok"] or (not force and age < RECHECK_INTERVAL_MS):
			return _cache["ok"]
	# Todas as chamadas concorrentes compartilham o mesmo check HTTP.
	if _tags_check_in_progress:
		return await availability_check_finished
	_tags_check_in_progress = true
	_tags_epoch += 1
	var epoch := _tags_epoch
	_tags_done_epoch = -1
	_tags_ok = false
	var err := _tags_http.request(base_url + "/api/tags", [], HTTPClient.METHOD_GET)
	if err != OK:
		_complete_availability_check(false, now, epoch)
		return false
	var deadline := now + 5000
	while Time.get_ticks_msec() < deadline and _tags_done_epoch != epoch:
		await get_tree().process_frame
	if _tags_done_epoch != epoch:
		# Não deixa uma requisição antiga presa ocupando o HTTPRequest.
		_tags_http.cancel_request()
		# Drena o request_completed do cancelamento antes de liberar o check:
		# sem isso, a conclusão atrasada do request cancelado poderia ser
		# atribuída à verificação seguinte (_on_tags_completed usa o epoch atual).
		var completions_before := _tags_completed_count
		var flush_deadline := Time.get_ticks_msec() + 500
		while Time.get_ticks_msec() < flush_deadline \
				and _tags_completed_count == completions_before:
			await get_tree().process_frame
		_complete_availability_check(false, now, epoch)
		return false
	_complete_availability_check(_tags_ok, now, epoch)
	return _cache["ok"]

func _complete_availability_check(ok: bool, started_at: int, epoch: int) -> void:
	if epoch != _tags_epoch or not _tags_check_in_progress:
		return
	var was: bool = _cache["ok"]
	_cache = {"checked": true, "ok": ok, "msec": started_at}
	_tags_check_in_progress = false
	if was != ok:
		availability_changed.emit(ok)
	availability_check_finished.emit(ok)

func _on_tags_completed(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_tags_completed_count += 1
	if not _tags_check_in_progress:
		return
	_tags_done_epoch = _tags_epoch
	_tags_ok = false
	if response_code != 200:
		return
	var json = JSON.parse_string(body.get_string_from_utf8())
	if json is Dictionary and json.get("models") is Array and json["models"].size() > 0:
		_tags_ok = true

# ---------------- Log de gerações ----------------

func _log_generation(result: Dictionary) -> void:
	generation_log.append({
		"ts": Time.get_unix_time_from_system(),
		"kind": result.get("kind", ""),
		"duration_ms": result.get("duration_ms", 0),
		"ok": result.get("ok", false),
		"error_kind": result.get("error_kind", -1),
		"error": result.get("error", ""),
		"chars": str(result.get("content", "")).length(),
		"eval_count": result.get("eval_count", 0),
		"prompt_eval_count": result.get("prompt_eval_count", 0)
	})
	if generation_log.size() > LOG_CAP:
		generation_log = generation_log.slice(generation_log.size() - LOG_CAP)
	_save_log()

func _save_log() -> void:
	get_node("/root/Database").save_json("ollama_generations", generation_log)

func _load_log() -> void:
	var data = get_node("/root/Database").load_json("ollama_generations")
	if data is Array:
		generation_log = data

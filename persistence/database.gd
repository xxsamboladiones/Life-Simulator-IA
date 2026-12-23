extends Node
## Autoload "Database": persistência de dados do agente em arquivos JSON (user://data/).
## Interface estável: se um plugin SQLite for adicionado depois, basta trocar
## a implementação interna de save_json/load_json.

const DATA_DIR := "user://data"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DATA_DIR))

func _path(key: String) -> String:
	return "%s/%s.json" % [DATA_DIR, key]

func save_json(key: String, data: Variant) -> bool:
	var destination := _path(key)
	var temporary := destination + ".tmp"
	var backup := destination + ".bak"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DATA_DIR))
	var f := FileAccess.open(temporary, FileAccess.WRITE)
	if f == null:
		push_error("Database: falha ao abrir temporário de " + key)
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.flush()
	f.close()
	var abs_destination := ProjectSettings.globalize_path(destination)
	var abs_temporary := ProjectSettings.globalize_path(temporary)
	var abs_backup := ProjectSettings.globalize_path(backup)
	# Resolve backup left by a crash before starting another rotation.
	if FileAccess.file_exists(abs_backup):
		var main_valid := false
		if FileAccess.file_exists(destination):
			var existing := FileAccess.open(destination, FileAccess.READ)
			if existing != null:
				main_valid = JSON.parse_string(existing.get_as_text()) != null
				existing.close()
		if main_valid:
			DirAccess.remove_absolute(abs_backup)
		elif not FileAccess.file_exists(destination):
			DirAccess.rename_absolute(abs_backup, abs_destination)
		else:
			DirAccess.remove_absolute(abs_destination)
			DirAccess.rename_absolute(abs_backup, abs_destination)
	var had_previous := FileAccess.file_exists(destination)
	if had_previous:
		var backup_error := DirAccess.rename_absolute(abs_destination, abs_backup)
		if backup_error != OK:
			DirAccess.remove_absolute(abs_temporary)
			push_error("Database: não foi possível preservar " + key)
			return false
	var promote_error := DirAccess.rename_absolute(abs_temporary, abs_destination)
	if promote_error != OK:
		if had_previous and FileAccess.file_exists(abs_backup):
			DirAccess.rename_absolute(abs_backup, abs_destination)
		push_error("Database: falha ao finalizar " + key)
		return false
	if FileAccess.file_exists(abs_backup):
		DirAccess.remove_absolute(abs_backup)
	return true

func load_json(key: String):
	for candidate in [_path(key), _path(key) + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var f := FileAccess.open(candidate, FileAccess.READ)
		if f == null:
			continue
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed != null:
			if candidate.ends_with(".bak"):
				push_warning("Database: recuperando " + key + " do backup")
			return parsed
	return null

func has_key(key: String) -> bool:
	return FileAccess.file_exists(_path(key))

func delete_key(key: String) -> void:
	var path := _path(key)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

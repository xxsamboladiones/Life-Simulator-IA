extends Node
## Autoload "World": relógio do mundo e estado global da simulação.

var time_scale: float = 1.0
var is_paused: bool = false
var elapsed_seconds: float = 0.0   # tempo de simulação decorrido
var day_length: float = 600.0      # 10 min = 1 dia do quarto

func _process(delta: float) -> void:
	if not is_paused:
		elapsed_seconds += delta * time_scale

func clock_time() -> Dictionary:
	var t := fmod(elapsed_seconds, day_length) / day_length  # 0..1
	var total_minutes := int(t * 24.0 * 60.0)
	var h := total_minutes / 60
	var m := total_minutes % 60
	return {"hour": h, "minute": m, "day": int(elapsed_seconds / day_length) + 1}

func clock_string() -> String:
	var c := clock_time()
	return "%02d:%02d (dia %d)" % [c["hour"], c["minute"], c["day"]]

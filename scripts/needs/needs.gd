extends Node
class_name Needs
## Necessidades simuladas da agente. Decaem/variam continuamente em _process.

var energy: float = 0.9        # energia — dorme para recuperar
var boredom: float = 0.3       # tédio — sobe com o tempo
var curiosity: float = 0.7     # curiosidade — pesquisa e observação influenciam
var conditioning: float = 0.5  # condicionamento físico — exercício melhora
var wellbeing: float = 0.7     # bem-estar — deriva da média das outras
var conserving := false        # corpo economiza energia p/ terminar a ação antes de dormir

var decay_rates: Dictionary = {
	"energy": 0.0012,
	"boredom_rise": 0.0008,
	"curiosity_rise": 0.0006,
	"conditioning_decay": 0.00015,
	"wellbeing_drift": 0.0002,
}

func _ready() -> void:
	_load_config()

func _load_config() -> void:
	var f := FileAccess.open("res://data/agent_config.json", FileAccess.READ)
	if f == null:
		return
	var cfg = JSON.parse_string(f.get_as_text())
	f.close()
	if cfg is Dictionary and cfg.has("needs"):
		for k in cfg["needs"].keys():
			decay_rates[k] = float(cfg["needs"][k])

func _process(delta: float) -> void:
	if not conserving:
		energy = clampf(energy - decay_rates.get("energy", 0.0012) * delta, 0.0, 1.0)
	boredom = clampf(boredom + decay_rates.get("boredom_rise", 0.0008) * delta, 0.0, 1.0)
	# curiosidade é um impulso que se regenera devagar; pesquisar a consome
	curiosity = clampf(curiosity + decay_rates.get("curiosity_rise", 0.0006) * delta, 0.0, 1.0)
	conditioning = clampf(conditioning - decay_rates.get("conditioning_decay", 0.00015) * delta, 0.0, 1.0)
	var avg := (energy + (1.0 - boredom) + curiosity + conditioning) / 4.0
	wellbeing = clampf(lerpf(wellbeing, avg, decay_rates.get("wellbeing_drift", 0.0002) * delta * 60.0), 0.0, 1.0)

const NEED_KEYS := ["energy", "boredom", "curiosity", "conditioning", "wellbeing"]

func modify(need_name: String, amount: float) -> void:
	if need_name in NEED_KEYS:
		set(need_name, clampf(float(get(need_name)) + amount, 0.0, 1.0))

func snapshot() -> Dictionary:
	return {
		"energy": snappedf(energy, 0.01),
		"boredom": snappedf(boredom, 0.01),
		"curiosity": snappedf(curiosity, 0.01),
		"conditioning": snappedf(conditioning, 0.01),
		"wellbeing": snappedf(wellbeing, 0.01),
	}

## Retorna a necessidade mais "ruim" (0-1, maior = pior).
func most_urgent() -> String:
	var scores := {
		"energy": 1.0 - energy,
		"boredom": boredom,
		# curiosidade é impulso (alta = quer pesquisar), não déficit
		"curiosity": curiosity,
		"conditioning": 1.0 - conditioning,
	}
	var worst := "energy"
	for k in scores.keys():
		if scores[k] > scores[worst]:
			worst = k
	return worst

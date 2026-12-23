extends Node
class_name Cognition

var current_goal: String = ""
var decision_queue: Array[String] = []

func _ready() -> void:
	pass

func make_decision(context: Dictionary) -> String:
	# Simple heuristic decision making
	if context.get("hunger", 1.0) < 0.3:
		return "find_food"
	if context.get("energy", 1.0) < 0.2:
		return "rest"
	if context.get("curiosity", 1.0) > 0.8:
		return "explore"
	return "idle"

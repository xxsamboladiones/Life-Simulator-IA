extends Node
class_name Interactor

func _ready() -> void:
	pass

func interact_with_object(agent: Node, target: Node) -> void:
	if target.has_method("interact"):
		target.interact(agent)
	else:
		print("Target does not support interaction.")

func find_nearest_interactable(agent: Node, radius: float = 2.0) -> Node:
	var nearest = null
	var min_dist = radius
	
	for node in get_tree().get_nodes_in_group("interactables"):
		var dist = agent.global_position.distance_to(node.global_position)
		if dist < min_dist:
			min_dist = dist
			nearest = node
	return nearest

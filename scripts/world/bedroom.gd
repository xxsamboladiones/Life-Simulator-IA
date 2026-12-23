extends Node3D
class_name Bedroom

func _ready() -> void:
	print("Bedroom initialized")
	_build_dressing()

## Decorativos sem colisão: tapete sob a cama e janela na parede norte.
func _build_dressing() -> void:
	# tapete sob a cama
	MeshKit.box(self, Vector3(2.3, 0.015, 1.7), Vector3(2.75, 0.008, -2.75),
		Color(0.38, 0.26, 0.24), Vector3.ZERO, 0.0, 1.0)
	MeshKit.box(self, Vector3(1.9, 0.017, 1.3), Vector3(2.75, 0.009, -2.75),
		Color(0.5, 0.36, 0.3), Vector3.ZERO, 0.0, 1.0)

	# janela na parede norte (face interna em z = -4.0)
	var z := -3.975
	var frame := Color(0.85, 0.85, 0.88)
	var cx := -1.5
	var cy := 1.68
	# vidro (levemente emissivo, como luz do dia)
	MeshKit.box(self, Vector3(1.2, 1.0, 0.02), Vector3(cx, cy, z - 0.02),
		Color(0.5, 0.72, 0.95), Vector3.ZERO, 0.0, 0.4,
		Color(0.55, 0.78, 1.0), 0.5)
	# caixilho
	MeshKit.box(self, Vector3(1.34, 0.07, 0.07), Vector3(cx, cy + 0.53, z), frame)
	MeshKit.box(self, Vector3(1.34, 0.07, 0.07), Vector3(cx, cy - 0.53, z), frame)
	MeshKit.box(self, Vector3(0.07, 1.13, 0.07), Vector3(cx - 0.63, cy, z), frame)
	MeshKit.box(self, Vector3(0.07, 1.13, 0.07), Vector3(cx + 0.63, cy, z), frame)
	MeshKit.box(self, Vector3(0.05, 1.0, 0.05), Vector3(cx, cy, z), frame)
	MeshKit.box(self, Vector3(1.2, 0.05, 0.05), Vector3(cx, cy, z), frame)

class_name MeshKit
## Fábrica de primitivas para composição de modelos em código.
## Materiais são cacheados por parâmetros para evitar duplicatas.

static var _mats := {}

static func _mat(color: Color, metallic: float, roughness: float,
		emission: Color, emission_energy: float) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%s|%.2f" % [color.to_html(), metallic, roughness, emission.to_html(), emission_energy]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if emission != Color(0, 0, 0):
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	_mats[key] = m
	return m

## Adiciona um BoxMesh como filho de parent.
## rot em radianos (Euler). Retorna o MeshInstance3D criado.
static func box(parent: Node, size: Vector3, pos: Vector3, color: Color,
		rot := Vector3.ZERO, metallic := 0.0, roughness := 0.9,
		emission := Color(0, 0, 0), emission_energy := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _mat(color, metallic, roughness, emission, emission_energy)
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

## Adiciona um CylinderMesh (eixo Y por padrão; use rot para deitar).
static func cyl(parent: Node, radius: float, height: float, pos: Vector3, color: Color,
		rot := Vector3.ZERO, metallic := 0.0, roughness := 0.9,
		emission := Color(0, 0, 0), emission_energy := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.material = _mat(color, metallic, roughness, emission, emission_energy)
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

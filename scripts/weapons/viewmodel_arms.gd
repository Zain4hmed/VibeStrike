extends Node3D

## Compact low-poly arms. This rig shares the rifle model's transform in rifle.gd,
## so glove size stays proportional when the viewmodel is scaled.

const SLEEVE := Color("#59634d")
const SLEEVE_EDGE := Color("#424a3a")
const GLOVE := Color("#252c29")
const GLOVE_PANEL := Color("#37413a")

func _ready() -> void:
	var sleeve := _material(SLEEVE, 0.92)
	var cuff := _material(SLEEVE_EDGE, 0.94)
	var glove := _material(GLOVE, 0.88)
	var glove_panel := _material(GLOVE_PANEL, 0.84)

	# Forearm shapes taper visually through overlapping rounded capsules instead
	# of the old block hands and oversized, straight tube geometry.
	_add_capsule_segment("SupportSleeve", Vector3(-0.56, -0.43, -0.17), Vector3(-0.10, -0.02, -0.085), 0.060, sleeve)
	_add_capsule_segment("SupportCuff", Vector3(-0.13, -0.045, -0.09), Vector3(-0.055, 0.005, -0.075), 0.064, cuff)
	_add_hand("SupportGlove", Vector3(-0.025, 0.018, -0.07), glove, glove_panel, true)

	_add_capsule_segment("FiringSleeve", Vector3(0.49, -0.47, 0.31), Vector3(0.07, -0.015, 0.12), 0.064, sleeve)
	_add_capsule_segment("FiringCuff", Vector3(0.105, -0.035, 0.135), Vector3(0.035, 0.005, 0.115), 0.066, cuff)
	_add_hand("FiringGlove", Vector3(0.018, 0.012, 0.105), glove, glove_panel, false)

func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material

func _add_capsule_segment(node_name: String, start: Vector3, end: Vector3, radius: float, material: Material) -> void:
	var axis := end - start
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = axis.length() + radius * 1.7
	capsule.radial_segments = 10
	capsule.rings = 4
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	mesh.mesh = capsule
	mesh.material_override = material
	mesh.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), (start + end) * 0.5)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)

func _add_hand(node_name: String, center: Vector3, glove: Material, panel: Material, support: bool) -> void:
	var palm := SphereMesh.new()
	palm.radius = 0.064 if support else 0.068
	palm.height = 0.105
	var palm_node := MeshInstance3D.new()
	palm_node.name = node_name + "Palm"
	palm_node.mesh = palm
	palm_node.scale = Vector3(1.0, 0.68, 1.25)
	palm_node.position = center
	palm_node.rotation_degrees = Vector3(-12.0, 0.0, 12.0 if support else -10.0)
	palm_node.material_override = glove
	palm_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(palm_node)

	# Short rounded fingers curl around the grip/support surface.
	for finger_index in 4:
		var finger_x := (float(finger_index) - 1.5) * 0.025
		var finger_start := center + Vector3(finger_x, -0.012, -0.028)
		var finger_end := finger_start + Vector3(0.0, -0.025, -0.043)
		_add_capsule_segment("%sFinger%d" % [node_name, finger_index], finger_start, finger_end, 0.012, glove)

	var knuckle := SphereMesh.new()
	knuckle.radius = 0.042
	knuckle.height = 0.025
	var knuckle_node := MeshInstance3D.new()
	knuckle_node.name = node_name + "KnucklePanel"
	knuckle_node.mesh = knuckle
	knuckle_node.scale = Vector3(1.0, 0.65, 1.0)
	knuckle_node.position = center + Vector3(0.0, 0.035, -0.004)
	knuckle_node.material_override = panel
	knuckle_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(knuckle_node)

extends Node

const MAX_BULLET_HOLES := 64
const BULLET_HOLE_RADIUS := 0.027

var _bullet_holes: Array[Node3D] = []

func classify_surface(collider: Object) -> String:
	var node := collider as Node
	while node != null:
		if node.has_meta("impact_surface"):
			var tagged := String(node.get_meta("impact_surface")).to_lower()
			if tagged in ["metal", "concrete"]:
				return tagged
		if node.name.to_lower().contains("metal") or node.name.to_lower().contains("container"):
			return "metal"
		if node is MeshInstance3D:
			var material: Material = (node as MeshInstance3D).get_active_material(0)
			if material is StandardMaterial3D and (material as StandardMaterial3D).metallic >= 0.55:
				return "metal"
		node = node.get_parent()
	return "concrete"

func spawn_environment_hit(position: Vector3, surface_normal: Vector3, surface_type: String = "concrete") -> void:
	if get_tree().current_scene == null:
		return
	while _bullet_holes.size() >= MAX_BULLET_HOLES:
		var oldest: Node3D = _bullet_holes.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	var normal := surface_normal.normalized()
	if normal.length_squared() < 0.5:
		normal = Vector3.UP
	var impact := Node3D.new()
	impact.name = "BulletHoleDecal"
	get_tree().current_scene.add_child(impact)
	impact.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)), position + normal * 0.003)
	_bullet_holes.append(impact)

	var hole := MeshInstance3D.new()
	hole.name = "BulletHole"
	var hole_mesh := CylinderMesh.new()
	hole_mesh.top_radius = BULLET_HOLE_RADIUS
	hole_mesh.bottom_radius = BULLET_HOLE_RADIUS
	hole_mesh.height = 0.002
	hole_mesh.radial_segments = 12
	hole_mesh.rings = 1
	hole.mesh = hole_mesh
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var hole_material := StandardMaterial3D.new()
	hole_material.albedo_color = Color("#181615") if surface_type == "metal" else Color("#252321")
	hole_material.roughness = 1.0
	hole.material_override = hole_material
	impact.add_child(hole)

	var spark_count := 6 if surface_type == "metal" else 4
	var burst := _make_burst(spark_count, Color("#ffd38a") if surface_type == "metal" else Color("#aaa397"), 0.22, 1.7)
	var burst_root := Node3D.new()
	burst_root.name = "SurfaceImpactParticles"
	get_tree().current_scene.add_child(burst_root)
	burst_root.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)), position + normal * 0.012)
	burst_root.add_child(burst)
	burst.emitting = true
	get_tree().create_timer(0.55).timeout.connect(burst_root.queue_free)

func spawn_player_hit(position: Vector3, headshot: bool = false) -> void:
	if get_tree().current_scene == null:
		return
	var burst := _make_burst(12 if headshot else 9, Color("#ff4654") if headshot else Color("#db2638"), 0.2, 2.8)
	burst.name = "ConfirmedPlayerHitParticles"
	get_tree().current_scene.add_child(burst)
	burst.global_position = position
	burst.emitting = true
	get_tree().create_timer(0.45).timeout.connect(burst.queue_free)

func _make_burst(amount: int, tint: Color, particle_lifetime: float, max_speed: float) -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.name = "ImpactParticles"
	particles.amount = amount
	particles.lifetime = particle_lifetime
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 0.018
	particles.direction = Vector3.UP
	particles.spread = 65.0
	particles.initial_velocity_min = max_speed * 0.32
	particles.initial_velocity_max = max_speed
	particles.gravity = Vector3(0.0, -1.8, 0.0)
	particles.scale_amount_min = 0.025
	particles.scale_amount_max = 0.055
	particles.color = tint
	var particle_mesh := SphereMesh.new()
	particle_mesh.radius = 0.5
	particle_mesh.height = 1.0
	particles.mesh = particle_mesh
	return particles

extends Node

const MAX_BULLET_HOLES := 64
const BULLET_HOLE_RADIUS := 0.027

var _bullet_holes: Array[Node3D] = []

func classify_surface(collider: Object) -> String:
	var node := collider as Node
	while node != null:
		if node.has_meta("impact_surface"):
			var tagged := String(node.get_meta("impact_surface")).to_lower()
			if tagged in ["metal", "concrete", "gate"]:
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
	var survival := get_tree().get_first_node_in_group("offline_survival")
	if survival:
		_surface(survival,position,normal,surface_type)
		return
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
	var survival := get_tree().get_first_node_in_group("offline_survival")
	if survival:
		var camera := get_viewport().get_camera_3d()
		var toward := position.direction_to(camera.global_position) if camera else Vector3.UP
		# A bright directional fan over a darker, slower spray.
		var side := toward.cross(Vector3.UP).normalized()*randf_range(-0.85,0.85)
		var fan := (toward*0.48+side+Vector3.UP*0.55).normalized()
		_spray(survival,position,fan,Color("#dc142c"),25 if headshot else 17,5.1 if headshot else 3.9,0.39,false)
		_mist(survival,position+toward*0.06,headshot)
		_spray(survival,position,Vector3.UP,Color("#630817"),10,2.6,0.54,false)
		var ray := PhysicsRayQueryParameters3D.create(position,position-toward*1.5+Vector3.DOWN*2.5,1)
		var hit := get_viewport().world_3d.direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and hit.normal.y>0.75:
			_mark(survival,hit.position,hit.normal,"blood",randf_range(0.095,0.18))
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

# Reuse low-poly meshes across shots. Each impact mark is a single draw.
var meshes := {}

func _surface(owner_node:Node3D, at:Vector3, normal:Vector3, surface:String) -> void:
	var metal := surface=="metal"
	if surface!="gate":
		_mark(owner_node,at,normal,"steel" if metal else "stone",randf_range(0.083,0.115))
	_spray(owner_node,at,normal,Color("#ffd169"),13 if metal else 4,7.0 if metal else 4.3,0.28,true)
	_spray(owner_node,at,normal,Color("#b9a28b"),6 if metal else 11,2.7,0.39,false)

func _mark(parent:Node3D, at:Vector3, normal:Vector3, kind:String, radius:float) -> void:
	while _bullet_holes.size() >= MAX_BULLET_HOLES:
		var old = _bullet_holes.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	if not meshes.has(kind):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var edge := Color("#c1b09b") if kind=="stone" else Color("#a3a6ab")
		var blood := kind=="blood"
		var center := Color("#480714") if blood else Color("#100e0d")
		var rng := RandomNumberGenerator.new()
		rng.seed = 723
		var rim: Array[Vector3] = []
		for i in 24:
			var reach := rng.randf_range(0.33 if blood else 0.72,1.2)
			rim.append(Vector3.RIGHT.rotated(Vector3.UP,TAU*i/24.0)*reach)
		for i in 24:
			var a := rim[i]
			var b := rim[(i+1)%24]
			var tint := Color("#780d19") if blood else edge.darkened(rng.randf_range(0.1,0.62))
			for point in [Vector3.ZERO,a*0.61,b*0.61,a*0.61,a,b,b,b*0.61,a*0.61]:
				tool.set_color(center if point.length()<0.74 else tint)
				tool.add_vertex(point)
		var mat := StandardMaterial3D.new()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.vertex_color_use_as_albedo = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tool.set_material(mat)
		meshes[kind] = tool.commit()
	var mark := MeshInstance3D.new()
	mark.mesh = meshes[kind]
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mark)
	var basis := Basis(Quaternion(Vector3.UP,normal)).rotated(normal,randf()*TAU)
	mark.global_transform = Transform3D(basis.scaled(Vector3.ONE*radius),at+normal*(0.012 if kind=="blood" else 0.024))
	_bullet_holes.append(mark)

func _spray(parent:Node3D, at:Vector3, axis:Vector3, tint:Color, count:int, speed:float, duration:float, spark:bool) -> void:
	var blood := tint.r>tint.g*2.0 and not spark
	var key := "spark" if spark else ("blood_drop" if blood else "drop")
	if not meshes.has(key):
		var mesh:PrimitiveMesh
		if blood:
			var droplet := SphereMesh.new()
			droplet.radial_segments = 5
			droplet.rings = 2
			droplet.radius = 0.4
			droplet.height = 1.85
			mesh = droplet
		else:
			var chip := BoxMesh.new()
			chip.size = Vector3(0.28,3.4,0.28) if spark else Vector3(0.7,1.2,0.7)
			mesh = chip
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if spark:
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mesh.material = mat
		meshes[key] = mesh
	var fx := CPUParticles3D.new()
	fx.emitting = false
	fx.mesh = meshes[key]
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.amount = count
	fx.one_shot = true
	fx.explosiveness = 0.96
	fx.lifetime = duration
	fx.direction = axis
	fx.spread = 66
	fx.gravity = Vector3.DOWN*12
	fx.particle_flag_align_y = true
	fx.initial_velocity_min = speed*0.35
	fx.initial_velocity_max = speed
	fx.scale_amount_min = 0.016
	fx.scale_amount_max = 0.046
	fx.color = tint
	parent.add_child(fx)
	fx.global_position = at + axis*0.025
	fx.finished.connect(fx.queue_free)
	fx.emitting = true

func _mist(parent:Node3D, at:Vector3, headshot:bool) -> void:
	if not meshes.has("mist"):
		var image := Image.create(64,64,false,Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 42
		for x in 64:
			for y in 64:
				var r := Vector2(x-32,y-32).length()/32.0
				var density := maxf(0.0,1.0-r)*rng.randf_range(0.1,1.0)
				image.set_pixel(x,y,Color(0.68,0.012,0.035,density))
		image.generate_mipmaps()
		var material := StandardMaterial3D.new()
		material.albedo_texture = ImageTexture.create_from_image(image)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		material.billboard_keep_scale = true
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var quad := QuadMesh.new()
		quad.material = material
		meshes["mist"] = quad
	var puff := MeshInstance3D.new()
	puff.mesh = meshes.mist
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(puff)
	puff.global_position = at
	puff.scale = Vector3.ONE*0.28
	var tween := puff.create_tween().set_parallel()
	tween.tween_property(puff,"scale",Vector3.ONE*(1.45 if headshot else 1.0),0.22)
	tween.tween_property(puff,"transparency",1.0,0.25)
	tween.chain().tween_callback(puff.queue_free)

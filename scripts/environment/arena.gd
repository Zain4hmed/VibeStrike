extends Node3D

const GRASS_TEXTURE: Texture2D = preload("res://assets/maps/training_ground/grass_tile.png")
const DIRT_TEXTURE: Texture2D = preload("res://assets/maps/training_ground/dirt_tile.png")
const GRAVEL_TEXTURE: Texture2D = preload("res://assets/maps/training_ground/gravel_tile.png")
const CONCRETE_TEXTURE: Texture2D = preload("res://assets/maps/training_ground/concrete_tile.png")

var _grass_material: StandardMaterial3D
var _dirt_material: StandardMaterial3D
var _gravel_material: StandardMaterial3D
var _concrete_material: StandardMaterial3D

func _ready():
	_build()

func mat(c):
	var m=StandardMaterial3D.new(); m.albedo_color=c; m.roughness=0.82; return m

func box(n,p,s,c,solid=true,parent=self):
	var b=StaticBody3D.new(); b.name=n; b.position=p; parent.add_child(b)
	var mesh=MeshInstance3D.new(); mesh.name="SurfaceMesh"; var bm=BoxMesh.new(); bm.size=s; mesh.mesh=bm; mesh.material_override=mat(c); b.add_child(mesh)
	if solid:
		var cs=CollisionShape3D.new(); var sh=BoxShape3D.new(); sh.size=s; cs.shape=sh; b.add_child(cs)
	return b

func _build():
	var we=WorldEnvironment.new(); var e=Environment.new(); e.background_mode=Environment.BG_SKY
	var sky=Sky.new(); var sm=ProceduralSkyMaterial.new(); sm.sky_top_color=Color("#47789d"); sm.sky_horizon_color=Color("#b8c6c4"); sm.ground_bottom_color=Color("#596352"); sm.ground_horizon_color=Color("#a4af9f"); sm.sun_angle_max=24.0; sm.use_debanding=true; sky.sky_material=sm; e.sky=sky; e.ambient_light_source=Environment.AMBIENT_SOURCE_SKY; e.ambient_light_energy=0.72; we.environment=e; add_child(we)
	var sun=DirectionalLight3D.new(); sun.rotation_degrees=Vector3(-48,-28,0); sun.light_color=Color("#fff0d6"); sun.light_energy=1.05; sun.shadow_enabled=true; sun.directional_shadow_max_distance=65.0; add_child(sun)
	_grass_material = _ground_material(GRASS_TEXTURE, Color.WHITE, 30.0)
	_dirt_material = _patch_material(DIRT_TEXTURE)
	_gravel_material = _patch_material(GRAVEL_TEXTURE)
	_concrete_material = _ground_material(CONCRETE_TEXTURE, Color.WHITE, 8.0)
	var floor=box("Concrete combat floor",Vector3(0,-.35,0),Vector3(62,.7,62),Color("#42494b"))
	(floor.get_node("SurfaceMesh") as MeshInstance3D).material_override=_grass_material
	# Invisible collision bounds keep players in the compact arena without exposing a box-shaped horizon.
	for p in [Vector3(0,2.5,-31.5),Vector3(0,2.5,31.5),Vector3(-31.5,2.5,0),Vector3(31.5,2.5,0)]:
		var boundary: StaticBody3D = box("Arena boundary",p,Vector3(64,5,.5) if abs(p.z)>0 else Vector3(.5,5,64),Color.TRANSPARENT)
		(boundary.get_node("SurfaceMesh") as MeshInstance3D).visible=false
	_build_distant_landscape()
	var blue_spawn=box("Blue spawn",Vector3(0,.03,24),Vector3(17,.05,9),Color.WHITE,false)
	var blue_spawn_mat := _concrete_material.duplicate() as StandardMaterial3D
	blue_spawn_mat.albedo_color=Color("#8da0a2")
	(blue_spawn.get_node("SurfaceMesh") as MeshInstance3D).material_override=blue_spawn_mat
	var red_spawn=box("Red spawn",Vector3(0,.04,-24),Vector3(17,.05,9),Color.WHITE,false)
	var red_spawn_mat := _concrete_material.duplicate() as StandardMaterial3D
	red_spawn_mat.albedo_color=Color("#a58c7e")
	(red_spawn.get_node("SurfaceMesh") as MeshInstance3D).material_override=red_spawn_mat
	for x in [-24,24]:
		for z in [-15,15]: box("Flank lane divider",Vector3(x,1.15,z),Vector3(1,2.3,10),Color("#59615c"))
		for z in [-22,-8,8,22]: box("Divider buttress",Vector3(x,1.3,z),Vector3(2.8,2.6,.5),Color("#394346"))
	for z in [-12,12]:
		box("Crossfire wall",Vector3(-12,1,z),Vector3(12,2,.8),Color("#59615c")); box("Crossfire wall",Vector3(12,1,z),Vector3(12,2,.8),Color("#59615c"))
	for sp in [[Vector3(-18,1.35,-8),Color("#40555b")],[Vector3(18,1.35,8),Color("#40555b")],[Vector3(18,1.35,-8),Color("#59604b")],[Vector3(-18,1.35,8),Color("#59604b")]]:
		var c=box("Shipping container",sp[0],Vector3(10,2.7,3),sp[1])
		for k in range(5): box("Container rib",Vector3(-4+k*2,0,1.54),Vector3(.12,2.4,.08),Color("#ad7048"),false,c)
	box("Central platform",Vector3(0,.65,0),Vector3(13,1.3,8),Color("#535c5c"))
	# Accessible, low profile approaches to the central platform.
	for x in [-5,5]:
		var ramp: StaticBody3D = box("Accessible ramp",Vector3(x,.28,6.0),Vector3(3.0,.56,4.0),Color("#66706d"))
		ramp.rotation.x = deg_to_rad(-8.0)
	for p in [Vector3(-9,.75,-3),Vector3(9,.75,3),Vector3(-9,.75,3),Vector3(9,.75,-3),Vector3(-4,.65,-16),Vector3(4,.65,16),Vector3(-4,.65,16),Vector3(4,.65,-16)]: box("Concrete barricade",p,Vector3(4,1.5,1.2),Color("#73766e"))
	for x in [-14,14]:
		for z in [-20,20]: box("Olive crate",Vector3(x,.7,z),Vector3(1.5,1.4,1.5),Color("#59604b"))
	_build_training_props()
	for side in [-1,1]:
		var sign=Label3D.new(); sign.text="BLUE TEAM / SPAWN" if side==1 else "RED TEAM / SPAWN"; sign.position=Vector3(0,3.4,side*25); sign.font_size=48; sign.modulate=Color("#299be4") if side==1 else Color("#ed5144"); add_child(sign)
	for x in [-2,2]: box("Lane stripe",Vector3(x,.02,0),Vector3(.12,.03,52),Color("#a3a18a"),false)
	_add_ground_surface_variation()

func _build_training_props() -> void:
	# Low, offset sandbag cover gives both side lanes useful approach choices.
	for side in [-1.0, 1.0]:
		for z in [-17.0, -5.0, 7.0, 19.0]:
			var bags: StaticBody3D = box("Sandbag cover",Vector3(side*20.0,0.48,z),Vector3(4.0,0.96,1.25),Color("#887b5a"))
			bags.rotation.y = deg_to_rad(8.0*side)
		for z in [-13.0, 13.0]:
			box("Training barrel",Vector3(side*14.5,0.58,z),Vector3(1.0,1.16,1.0),Color("#495f57"))
	# Short watch platform; surrounding cover and its limited height stop it dominating the map.
	box("Watchtower supports",Vector3(-20.0,2.1,0.0),Vector3(2.0,4.2,2.0),Color("#514d3f"))
	box("Watchtower deck",Vector3(-20.0,4.25,0.0),Vector3(5.0,0.45,5.0),Color("#65685c"))
	for side in [-1.0, 1.0]:
		box("Watchtower rail",Vector3(-20.0+side*2.3,4.8,0.0),Vector3(.18,0.7,5.0),Color("#59615a"))
	for i in range(5):
		box("Tower step",Vector3(-16.8,0.3+i*0.36,-1.7+i*0.62),Vector3(2.0,.18,.72),Color("#77796c"))
	# Small shoot house and warehouse facades use door-sized gaps, not solid sightline blockers.
	for side in [-1.0, 1.0]:
		var bx: float = side*12.0
		box("Shoot house left wall",Vector3(bx-3.0,1.45,-21.0),Vector3(.5,2.9,8.0),Color("#72786d"))
		box("Shoot house right wall",Vector3(bx+3.0,1.45,-21.0),Vector3(.5,2.9,8.0),Color("#72786d"))
		box("Shoot house rear wall",Vector3(bx,1.45,-25.0),Vector3(6.0,2.9,.5),Color("#777d72"))
		box("Shoot house lintel",Vector3(bx,2.65,-17.0),Vector3(6.0,.5,.5),Color("#777d72"))
		for z in [-19.0,-23.0]:
			box("Urban training window",Vector3(bx,1.9,z),Vector3(3.2,.18,.42),Color("#3a4545"))
	for x in [-27.0,27.0]:
		for z in [-10.0,10.0]:
			_add_distant_tree(Vector3(x,0,z),0.75)

func _build_distant_landscape() -> void:
	# Faceted low-poly ridges and tree silhouettes sit beyond the invisible boundary; no collision is added.
	var ridge_material: StandardMaterial3D = mat(Color("#697969"))
	ridge_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for index in range(12):
		var ridge := MeshInstance3D.new()
		ridge.name = "DistantHill_%02d" % index
		var mesh := SphereMesh.new()
		mesh.radius = 1.0
		mesh.height = 2.0
		mesh.radial_segments = 8
		mesh.rings = 4
		ridge.mesh = mesh
		ridge.position = Vector3(-72.0 + index*13.0, -4.0 + sin(index*1.7)*3.0, -55.0 if index % 2 == 0 else 55.0)
		ridge.scale = Vector3(10.0 + float(index%4)*2.0, 13.0 + float(index%3)*3.0, 8.0)
		ridge.material_override = ridge_material
		ridge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ridge)
		if index % 2 == 0:
			_add_distant_tree(ridge.position + Vector3(5.0,2.5,2.0),1.0)
	_build_cloud_banks()

func _build_cloud_banks() -> void:
	var cloud_material := StandardMaterial3D.new()
	cloud_material.albedo_color = Color(0.88,0.92,0.9,0.72)
	cloud_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cloud_material.roughness = 1.0
	cloud_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for index in range(8):
		var bank := Node3D.new()
		bank.name = "DistantCloud_%02d" % index
		var side := -1.0 if index % 2 == 0 else 1.0
		bank.position = Vector3(-84.0 + float(index)*24.0, 27.0 + float(index%3)*4.0, side*72.0)
		add_child(bank)
		for lobe in range(3):
			var cloud_lobe := MeshInstance3D.new()
			var cloud_mesh := SphereMesh.new()
			cloud_mesh.radius = 1.0
			cloud_mesh.height = 2.0
			cloud_mesh.radial_segments = 10
			cloud_mesh.rings = 5
			cloud_lobe.mesh = cloud_mesh
			cloud_lobe.position = Vector3(float(lobe-1)*5.0, sin(float(index+lobe))*1.2, float(lobe%2)*1.5)
			cloud_lobe.scale = Vector3(8.0 + float((index+lobe)%3)*2.0, 1.4, 3.0)
			cloud_lobe.material_override = cloud_material
			cloud_lobe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bank.add_child(cloud_lobe)

func _add_distant_tree(tree_position: Vector3, tree_scale: float) -> void:
	var tree := Node3D.new()
	tree.position = tree_position
	tree.scale = Vector3.ONE*tree_scale
	add_child(tree)
	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = .2
	trunk_mesh.bottom_radius = .32
	trunk_mesh.height = 2.4
	trunk.mesh = trunk_mesh
	trunk.position.y = 1.2
	trunk.material_override = mat(Color("#4b4839"))
	trunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tree.add_child(trunk)
	for layer in range(3):
		var crown := MeshInstance3D.new()
		var crown_mesh := PrismMesh.new()
		crown_mesh.size = Vector3(2.2-layer*.35,2.0,2.2-layer*.35)
		crown.mesh = crown_mesh
		crown.position.y = 2.3+layer*.9
		crown.material_override = mat(Color("#465d4b") if layer%2==0 else Color("#52694f"))
		crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tree.add_child(crown)

func _ground_material(texture: Texture2D, tint: Color, repeat_count: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture=texture
	material.albedo_color=tint
	material.roughness=0.98
	material.uv1_scale=Vector3(repeat_count,repeat_count,1.0)
	return material

func _patch_material(texture: Texture2D) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture=texture
	material.albedo_color=Color.WHITE
	material.roughness=0.96
	material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo=true
	material.cull_mode=BaseMaterial3D.CULL_DISABLED
	return material

func _add_ground_surface_variation() -> void:
	var dirt_surface := SurfaceTool.new()
	var gravel_surface := SurfaceTool.new()
	var concrete_surface := SurfaceTool.new()
	dirt_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	gravel_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	concrete_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dirt_patches: Array[Vector4] = [
		Vector4(-18,-8,7,4.4),Vector4(18,-8,7,4.4),Vector4(18,8,7,4.4),Vector4(-18,8,7,4.4),
		Vector4(-12,-12,5.4,2.8),Vector4(12,-12,5.4,2.8),Vector4(-12,12,5.4,2.8),Vector4(12,12,5.4,2.8),
		Vector4(-9,-3,3.5,2.4),Vector4(9,-3,3.5,2.4),Vector4(-9,3,3.5,2.4),Vector4(9,3,3.5,2.4),
		Vector4(-4,-16,3.5,2.6),Vector4(4,-16,3.5,2.6),Vector4(-4,16,3.5,2.6),Vector4(4,16,3.5,2.6),
		Vector4(-14,-20,2.8,2.8),Vector4(14,-20,2.8,2.8),Vector4(-14,20,2.8,2.8),Vector4(14,20,2.8,2.8)
	]
	for index in dirt_patches.size():
		_append_irregular_patch(dirt_surface,dirt_patches[index],index+11)
	_append_irregular_patch(concrete_surface,Vector4(0,0,8.4,5.8),37)
	_append_gravel_path(gravel_surface)
	_add_surface_mesh("Worn Dirt Patches",dirt_surface,_dirt_material)
	_add_surface_mesh("Training Gravel Path",gravel_surface,_gravel_material)
	_add_surface_mesh("Central Concrete Apron",concrete_surface,_patch_material(CONCRETE_TEXTURE))

func _append_irregular_patch(surface: SurfaceTool, patch: Vector4, seed: int) -> void:
	const POINTS := 18
	var center := Vector2(patch.x,patch.y)
	var points: Array[Vector3] = []
	for index in POINTS:
		var angle := -TAU*float(index)/float(POINTS)
		var variation := 0.82 + 0.12*sin(float(index*3+seed)*1.71) + 0.06*cos(float(index*5+seed)*0.83)
		points.append(Vector3(center.x+cos(angle)*patch.z*variation,0.012,center.y+sin(angle)*patch.w*variation))
	var center_point := Vector3(center.x,0.012,center.y)
	for index in POINTS:
		var next := (index+1)%POINTS
		_add_surface_triangle(surface,center_point,0.82,points[index],0.0,points[next],0.0,0.34)

func _append_gravel_path(surface: SurfaceTool) -> void:
	const SEGMENTS := 24
	const RAILS := 4
	var previous: Array[Vector3] = []
	for station in range(SEGMENTS+1):
		var t := float(station)/float(SEGMENTS)
		var z := lerpf(-27.0,27.0,t)
		var center_x := 1.15*sin(z*0.17)+0.55*sin(z*0.43)
		var width := 2.7+0.35*sin(z*0.29)
		var current: Array[Vector3] = []
		for rail in RAILS:
			var across := float(rail)/float(RAILS-1)*2.0-1.0
			current.append(Vector3(center_x+across*width,0.014,z))
		if station > 0:
			for rail in RAILS-1:
				var alpha0 := 0.0 if rail == 0 else 0.78
				var alpha1 := 0.0 if rail+1 == RAILS-1 else 0.78
				_add_surface_triangle(surface,previous[rail],alpha0,current[rail],alpha0,previous[rail+1],alpha1,0.42)
				_add_surface_triangle(surface,current[rail],alpha0,current[rail+1],alpha1,previous[rail+1],alpha1,0.42)
		previous=current

func _add_surface_triangle(surface: SurfaceTool, a: Vector3, alpha_a: float, b: Vector3, alpha_b: float, c: Vector3, alpha_c: float, uv_scale: float) -> void:
	_add_surface_vertex(surface,a,alpha_a,uv_scale)
	_add_surface_vertex(surface,b,alpha_b,uv_scale)
	_add_surface_vertex(surface,c,alpha_c,uv_scale)

func _add_surface_vertex(surface: SurfaceTool, point: Vector3, opacity: float, uv_scale: float) -> void:
	surface.set_normal(Vector3.UP)
	surface.set_color(Color(1,1,1,opacity))
	surface.set_uv(Vector2(point.x*uv_scale,point.z*uv_scale))
	surface.add_vertex(point)

func _add_surface_mesh(mesh_name: String, surface: SurfaceTool, material: Material) -> void:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name=mesh_name
	mesh_instance.mesh=surface.commit()
	mesh_instance.material_override=material
	mesh_instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_instance)

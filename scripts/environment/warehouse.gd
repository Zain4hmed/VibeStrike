extends Node3D

const BASE := "res://assets/maps/warehouse/"
var materials := {}
var meshes := {}

func _material(key: String) -> StandardMaterial3D:
	if materials.has(key):
		return materials[key]
	var mat := StandardMaterial3D.new()
	if key.begins_with("#"):
		mat.albedo_color = Color(key)
		if key == "#fff4cd":
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.albedo_texture = load(BASE + key + ".png")
	mat.roughness = 0.85
	materials[key] = mat
	return mat

func _part(asset: String, pos: Vector3, size: Vector3, finish: String, turn := false, solid := false) -> void:
	var node := MeshInstance3D.new()
	if not meshes.has(asset):
		if asset == "":
			meshes[asset] = BoxMesh.new()
		else:
			meshes[asset] = load(BASE + asset + ".obj")
	node.mesh = meshes[asset]
	node.material_override = _material(finish)
	node.position = pos
	if turn:
		node.rotation.y = PI / 2
		node.scale = Vector3(size.z, size.y, size.x)
	else:
		node.scale = size
	add_child(node)
	if solid:
		var body := StaticBody3D.new()
		if finish.begins_with("Metal"):
			body.set_meta("impact_surface","metal")
		body.position = pos
		add_child(body)
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		col.shape = box
		body.add_child(col)

func _ready() -> void:
	var sky := Sky.new()
	var dusk := ProceduralSkyMaterial.new()
	dusk.sky_top_color = Color("#172341")
	dusk.sky_horizon_color = Color("#e39372")
	dusk.ground_horizon_color = dusk.sky_horizon_color
	dusk.ground_bottom_color = Color("#273044")
	sky.sky_material = dusk
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#99afd9")
	env.ambient_light_energy = 0.48
	env.fog_enabled = true
	env.fog_light_color = Color("#9894aa")
	env.fog_light_energy = 0.6
	env.fog_density = 0.034
	env.fog_sky_affect = 0.28
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-14,-58,0)
	sun.light_color = Color("#ffad71")
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 48
	add_child(sun)
	var grass := _material("#879f68")
	grass.albedo_texture = preload("res://assets/maps/training_ground/grass_tile.png")
	grass.uv1_scale = Vector3(24,18,1)
	_part("",Vector3(0,-0.25,0),Vector3(60,0.5,46),"#879f68",false,true)
	_material("Concrete_Sidewalk").uv1_scale = Vector3(12,1,1)
	_material("Concrete_Smooth").uv1_scale = Vector3(5,5,1)
	_part("",Vector3(0,0.004,0),Vector3(46,0.012,3.8),"Concrete_Sidewalk")
	_part("Floor_Basic_4u2",Vector3(0,-0.075,0),Vector3(21.6,0.2,21.6),"Concrete_Smooth")
	for side in [-1,1]:
		var color := "#235a9c" if side < 0 else "#a43d3d"
		_part("",Vector3(23*side,0.01,0),Vector3(7.8,0.02,13.8),color)
		_part("",Vector3(23*side,0,0),Vector3(3.8,0.01,34),"#bbad90")
		_part("",Vector3(0,0.003,17*side),Vector3(49.8,0.012,3.8),"Concrete_Sidewalk")
		_part("",Vector3(29.5*side,1.6,0),Vector3(0.4,3.2,45),"#536056",false,true)
		_part("",Vector3(0,1.6,22.6*side),Vector3(59,3.2,0.4),"#536056",false,true)
		for i in 4:
			_part("Wall_Basic_1u",Vector3(5.4*i-8.1,3,10.8*side),Vector3(5.4,6,0.34),"Brick_Painted_GreenHalf",true,true)
		for end in [-1,1]:
			for i in 2:
				_part("Wall_Basic_1u",Vector3(side*10.8,3,end*(4.5+4.2*i)),Vector3(0.34,6,4.2),"Brick_Painted_GreenHalf",false,true)
			_part("Column_Basic_1u",Vector3(side*10.8,3,end*2.5),Vector3(0.48,6,0.48),"Concrete_Smooth_GreenStripes",false,true)
			for i in 4:
				_part("CardboardBox_01",Vector3(end*12.6+i-1.5,0.95,side*19.65),Vector3(1,1.9,2),"CardboardBoxes",false,true)
		_part("Bay_Frame_1u",Vector3(side*10.8,2.35,0),Vector3(0.52,4.7,4.95),"Metal_Corroded")
		_part("",Vector3(side*10.8,5.3,0),Vector3(0.4,1.4,4.8),color,false,true)
		for row in [-7.3,-2.85,4.4,8.7]:
			var center := Vector3(side*5.6,1.5,row)
			_part("Shelf_Warehouse_Simple",center,Vector3(5.8,3,1.26),"Metal_Corroded",true,true)
			for i in 5:
				if i != 2:
					_part("CardboardBox_02",center+Vector3(i-2,-0.96,0),Vector3(0.92,0.87,0.94),"CardboardBoxes")
	_part("",Vector3(0,6.1,0),Vector3(22.4,0.22,22.4),"#424c52")
	for z in [-8,-4,0,4,8]:
		_part("Girder_4u",Vector3(0,5.65,z),Vector3(21.6,0.62,0.22),"Metal_Corroded",true)
		for x in [-6,0,6]:
			_part("Light_Warehouse_01",Vector3(x,5.1,z),Vector3(1.9,0.5,0.4),"#fff4cd",true)


	for z in [-6, 0, 6]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(0, 4.6, z)
		lamp.light_color = Color("#ffdb9d")
		lamp.omni_range = 10
		lamp.light_energy = 2.3
		add_child(lamp)

	_batch_repeated_props()

func _batch_repeated_props() -> void:
	# Keep physics independent and group only identical mesh/material pairs.
	var groups := {}
	for item in get_children():
		if item is MeshInstance3D and item.mesh is not BoxMesh:
			var key := Vector2i(item.mesh.get_instance_id() & 0x7fffffff,item.material_override.get_instance_id() & 0x7fffffff)
			if not groups.has(key): groups[key] = []
			groups[key].append(item)
	for items in groups.values():
		if items.size()<4: continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = items[0].mesh
		batch.instance_count = items.size()
		var draw := MultiMeshInstance3D.new()
		draw.multimesh = batch
		draw.material_override = items[0].material_override
		for i in items.size():
			batch.set_instance_transform(i,items[i].transform)
			items[i].queue_free()
		add_child(draw)

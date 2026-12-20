extends Node3D
const Survival = preload("res://scripts/ui/survival_style.gd")

const KIT := "res://assets/maps/forgotten/"
var stair_centers: Array[Vector2i] = []
var cells := {}

var windows: Array = []
var actions: Array = []
var points := 500
var player
var swarm
var prompt := Button.new()
var held := false
var repair := 0.0
var focus = null
var cache := {}


func part(key: String, at: Vector3, yaw := 0.0, size := Vector3.ONE, parent: Node = self) -> Node3D:
	if not cache.has(key):
		cache[key] = load(KIT + key + ".gltf")
	var item := cache[key].instantiate() as Node3D
	parent.add_child(item)
	item.position = at
	item.rotation.y = yaw
	item.scale = size
	return item

# Group static repeated geometry into small sectors for frustum culling.
# Doors, barricades and physics shapes remain individual nodes.
var sectors := {}

func _tile(key:String, at:Vector3, yaw:=0.0) -> void:
	var sector := Vector2i(floori(at.x/12),floori(at.z/12))
	if not sectors.has(key):
		sectors[key] = {}
	if not sectors[key].has(sector):
		sectors[key][sector] = []
	sectors[key][sector].append(Transform3D(Basis(Vector3.UP,yaw),at))

func _build_tiles() -> void:
	for key in sectors:
		var template := part(key,Vector3.ZERO)
		var source := template as MeshInstance3D
		if source == null:
			source = template.find_children("*","MeshInstance3D",true,false)[0]
		var local := global_transform.affine_inverse()*source.global_transform
		for transforms in sectors[key].values():
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = source.mesh
			batch.instance_count = transforms.size()
			for i in transforms.size():
				batch.set_instance_transform(i,transforms[i]*local)
			var draw := MultiMeshInstance3D.new()
			draw.multimesh = batch
			add_child(draw)
		template.free()
	sectors.clear()

func block(at: Vector3, size: Vector3, parent: Node = self) -> StaticBody3D:
	var body := StaticBody3D.new()
	parent.add_child(body)
	body.position = at
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	body.add_child(col)
	return body

func zone(x0:int,z0:int,x1:int,z1:int,key:String) -> void:
	for x in range(x0+1,x1,2):
		for z in range(z0+1,z1,2):
			cells[Vector2i(x,z)] = key

func sign_at(text:String, at:Vector3, parent:Node=self) -> Label3D:
	var label := Label3D.new()
	parent.add_child(label)
	label.position = at
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 50
	label.modulate = Color("#ffda8a")
	label.visibility_range_end = 10
	return label

func gate(title:String,x:int,z:int,price:int,side:=false,width:=4.0) -> void:
	var node := Node3D.new()
	add_child(node)
	node.position = Vector3(x,0,z)
	node.rotation.y = PI/2 if side else 0
	var leaf := part("Door_1_Flat",Vector3(-width*0.5,0,0),0,Vector3(width/1.02,1.38,1),node)
	var body := block(Vector3(0,1.5,0),Vector3(width,3,0.25),node)
	body.set_meta("impact_surface","gate")
	var tag := sign_at(title + ("  -  %d" % price if price else ""),Vector3(0,2.2,0),node)
	actions.append({"node":node,"title":title,"price":price,"leaf":leaf,"body":body,"tag":tag,"open":false,"width":width})

func window(at:Vector3,angle:float,area:String) -> void:
	var node := Node3D.new()
	add_child(node)
	node.position = at
	node.rotation.y = angle
	part("Wall_Plaster_Window_Wide_Flat",Vector3.ZERO,0,Vector3.ONE,node)
	block(Vector3(0,0.42,0),Vector3(2,0.84,0.3),node)
	block(Vector3(0,2.8,0),Vector3(2,0.5,0.3),node)
	var boards := []
	for i in 4:
		var board := part("Floor_WoodDark",Vector3(0,1.08+i*0.39,-0.36),0,Vector3(0.98,1,0.125),node)
		board.rotation.x = PI/2
		board.rotation.z = 0.06 if i%2 else -0.06
		boards.append(board)
	var marker := Marker3D.new()
	node.add_child(marker)
	marker.position.z = 1.25
	var w := {"node":node,"boards":boards,"hp":4,"area":area,"marker":marker,"title":"Repair window","price":0}
	windows.append(w)
	actions.append(w)

func furnish(x:float,z:float,y:=0.0,bench:=false) -> void:
	var h := 0.48 if bench else 0.9
	var depth := 0.44 if bench else 1.1
	part("Floor_WoodDark",Vector3(x,y+h,z),0,Vector3(1.25,1,depth/2))
	for dx in [-0.88,0.88]:
		part("Prop_Crate",Vector3(x+dx,y,z),0,Vector3(0.32,h,depth*0.74))
	block(Vector3(x,y+h/2,z),Vector3(2.5,h,depth))

func upper(cx:int,cz:int,cost:int) -> void:
	stair_centers.append(Vector2i(cx+5,cz))

	for x in range(-7,8,2):
		for z in range(-7,8,2):
			if x == 5 and z in [-3,-1,1]:
				continue
			_tile("Floor_WoodDark",Vector3(cx+x,3,cz+z))
			block(Vector3(cx+x,2.94,cz+z),Vector3(2,0.12,2))
	for z in range(-7,8,2):
		for x in [-2,2]:
			if z in [-5,5]:
				continue
			_tile("Wall_Plaster_WoodGrid",Vector3(cx+x,3,cz+z),PI/2)
			block(Vector3(cx+x,4.5,cz+z),Vector3(0.24,3,2))
	part("Stair_Interior_Solid",Vector3(cx+5,0,cz+2),0,Vector3(1.14,1,1.5))
	var ramp := block(Vector3(cx+5,1.405,cz-1),Vector3(2,0.23,6.84))
	ramp.rotation.x = atan(0.5)
	for x in [4,6]:
		block(Vector3(cx+x,1.5,cz),Vector3(0.16,3,8))
		for z in [-3,-1,1,3]:
			part("Wall_Plaster_Straight",Vector3(cx+x,0,cz+z),PI/2)
	block(Vector3(cx+5,1.5,cz-4),Vector3(2,3,0.2))
	_tile("Wall_Plaster_WoodGrid",Vector3(cx+5,0,cz-4))
	gate("Upper floor",cx+5,cz+4,cost,false,2)
	for x in [-5,5]:
		furnish(cx+x,cz-6,3,true)
	for x in [-7,-5,-3,-1,1,3]:
		if x not in [-5,-3,1]:
			_tile("Wall_Plaster_WoodGrid",Vector3(cx+x,0,cz+4))
			block(Vector3(cx+x,1.5,cz+4),Vector3(2,3,0.25))
	gate("Storage",cx-3,cz+4,0,false,2)
	_tile("Wall_Plaster_WoodGrid",Vector3(cx,0,cz+5),PI/2)
	block(Vector3(cx,1.5,cz+5),Vector3(0.24,3,2))
	part("Prop_Crate",Vector3(cx-6,0,cz+6))
	part("Prop_Chimney",Vector3(cx,0,cz+7))
	furnish(cx+2,cz+6)

func _ready() -> void:
	add_to_group("village_actions")
	_lighting()
	zone(-8,20,8,36,"Tavern")
	zone(-2,10,2,20,"Road")
	zone(-10,-10,10,10,"Square")
	zone(-2,-20,2,-10,"Road")
	zone(-26,-18,26,-14,"Road")
	zone(-8,-36,8,-20,"Chapel")
	zone(8,-34,16,-20,"Yard")
	zone(-28,-8,-12,8,"Forge")
	zone(12,-8,28,8,"Manor")
	for x in [-20,20]:
		zone(x-2,-14,x+2,-8,"Road")
		zone(-12 if x<0 else 10,-2,-10 if x<0 else 12,2,"Road")
	for cell in cells:
		var key:String = cells[cell]
		var inside := key in ["Tavern","Forge","Manor","Chapel"]
		var at := Vector3(cell.x,0,cell.y)
		_tile("Floor_WoodDark" if key in ["Tavern","Manor"] else "Floor_Brick",at)
		for dir in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var other:String = cells.get(cell+dir*2,"")
			var pos := at + Vector3(dir.x,0,dir.y)
			var angle := atan2(dir.x,dir.y)
			if inside and other != key:
				var opening:bool = (dir.y != 0 and absf(pos.x-round(pos.x/20)*20)<2) or (dir.x != 0 and absf(pos.z)<2)
				if key in ["Tavern","Manor"]:
					part("Wall_Plaster_Window_Wide_Flat" if int(abs(pos.x+pos.z))%4==1 else "Wall_Plaster_WoodGrid",pos+Vector3.UP*3,angle)
					block(pos+Vector3.UP*4.5,Vector3(2,3,0.3) if dir.y else Vector3(0.3,3,2))
				if other and (opening or (key=="Chapel" and pos.x==8 and absf(pos.z+28)<2)):
					continue
			elif other:
				continue
			var entry:bool = (key=="Tavern" and ((dir.x and pos.z==23) or (pos.z==36 and absf(pos.x)==3))) or (key in ["Forge","Manor"] and absf(pos.x)==28 and absf(pos.z)==5) or (key=="Chapel" and pos.z==-36 and absf(pos.x)==5)
			if entry:
				window(pos,angle,key)
				continue
			var wall := "Wall_UnevenBrick_Straight" if inside else "Prop_MetalFence_Simple"
			if key=="Chapel" and dir.x and cell.y%4==-1:
				wall="Wall_UnevenBrick_Window_Thin_Round"
			_tile(wall,pos,angle)
			var barrier := block(pos+Vector3.UP*1.5,Vector3(2,3,0.32) if dir.y else Vector3(0.32,3,2))
			if not inside:
				barrier.set_meta("impact_surface","metal")
			if not inside and (cell.x+cell.y)%6==0:
				part("Prop_Vine1",pos+Vector3.UP*2.4,angle)
	var terrain := MeshInstance3D.new()
	terrain.mesh = PlaneMesh.new()
	terrain.mesh.size = Vector2(80,90)
	var earth := StandardMaterial3D.new()
	earth.albedo_texture = preload("res://assets/maps/training_ground/grass_tile.png")
	earth.uv1_scale = Vector3(26,30,1)
	terrain.material_override = earth
	terrain.position.y = -0.04
	add_child(terrain)
	for side in [-1,1]:
		for z in [-25,12,20]:
			var pos := Vector3(19*side,0,z)
			for offset in range(-5,6,2):
				_tile("Wall_Plaster_WoodGrid",pos+Vector3(offset,0,0))
				part("Wall_Plaster_Window_Wide_Flat",pos+Vector3(offset,3,0))
			part("Roof_RoundTiles_6x12",pos+Vector3.UP*6,0,Vector3(1,0.7,1),self).rotation.y = PI/2
	block(Vector3(0,-0.22,0),Vector3(70,0.4,80))
	for center in [Vector3(0,6,28),Vector3(-20,3,0),Vector3(20,6,0),Vector3(0,3,-28)]:
		part("Roof_RoundTiles_6x12",center,0,Vector3(2.5,0.85,1.36))
		for side in [-1,1]:
			part("Roof_Front_Brick6",center+Vector3(0,0,side*8),0 if side==1 else PI,Vector3(2.6,0.86,1))
		var lamp := OmniLight3D.new()
		add_child(lamp)
		lamp.position = Vector3(center.x,2.55,center.z)
		lamp.light_color = Color("#ffc47a")
		lamp.omni_range = 11
		lamp.light_energy = 2.4
	upper(0,28,250)
	upper(20,0,350)
	gate("Village Square",0,20,350)
	gate("Blacksmith",-12,0,500,true)
	gate("Residential Manor",12,0,500,true)
	gate("West alley",-20,-8,250)
	gate("East alley",20,-8,250)
	gate("Chapel",0,-20,750)
	gate("Graveyard",8,-28,0,true)
	for x in [-4,4]:
		furnish(x,-30,0,true)
		furnish(x,-27,0,true)
		furnish(x,-24,0,true)
		furnish(2 if x > 0 else x,25)
		furnish(2 if x > 0 else x,26.3,0,true)
		furnish(22 if x > 0 else 16,2)
		part("Prop_Wagon",Vector3(x*1.7,0,6))
		block(Vector3(x*1.7,0.8,5),Vector3(2,1.6,4))
		furnish(x,-6)
		part("Roof_RoundTiles_6x12",Vector3(x,2.5,-6),0,Vector3(0.54,0.3,0.22))
		for dx in [-1.5,1.5]:
			part("Prop_Chimney",Vector3(x+dx,0,-6),0,Vector3(0.2,0.82,0.2))
	for i in 16:
		var a := i*TAU/16
		part("Prop_Brick1",Vector3(sin(a)*1.3,0.46,cos(a)*1.3),a,Vector3(1.7,4,2))
	block(Vector3(0,0.45,0),Vector3(3,0.9,3))
	for x in [10,14]:
		for z in [-31,-27,-23]:
			part("Prop_Brick1",Vector3(x,0.55,z),0,Vector3(2,5,1))
			block(Vector3(x,0.55,z),Vector3(0.8,1.1,0.4))
	furnish(0,-34)
	sign_at("Sanctuary   -   Upgrade site",Vector3(0,1.7,-34))
	sign_at("Armory",Vector3(15,1.8,5))
	furnish(-25,0)
	part("Prop_Chimney",Vector3(-26,0,1))
	for x in [-27,-25,-23,-19]:
		_tile("Wall_Plaster_WoodGrid",Vector3(x,0,4))
		block(Vector3(x,1.5,4),Vector3(2,3,0.25))
	for x in [-26,-24,-22]:
		part("Prop_Crate",Vector3(x,0,6))
	for pos in [Vector3(-6,0,26),Vector3(-23,0,2)]:
		var crate := part("Prop_Crate",pos)
		block(pos+Vector3.UP*0.5,Vector3.ONE)
		sign_at("Ammo - 100",pos+Vector3.UP*1.5)
		actions.append({"node":crate,"title":"60 rounds","price":100})
	for i in 8:
		var marker := Marker3D.new()
		add_child(marker)
		marker.position = Vector3(i%4*1.8-2.7,0.1,28+floori(i/4.0)*1.5)
	_build_tiles()
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(prompt)
	Survival.button(prompt)
	prompt.focus_mode = Control.FOCUS_NONE
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.offset_top = -165
	prompt.offset_bottom = -115
	prompt.button_down.connect(interact.bind(true))
	prompt.button_up.connect(interact.bind(false))
	prompt.hide()

var tapped = null

func interact(pressed:bool) -> bool:
	if not pressed:
		held = false
		return focus != null
	if focus == null or player.is_dead or player.gameplay_suspended:
		return false
	tapped = focus
	held = true
	return true

func _distance(item:Dictionary, at:Vector3) -> float:
	var local:Vector3 = item.node.to_local(at)
	if item.has("leaf"):
		local.x = maxf(0,absf(local.x)-item.width*0.5)
	return local.length()

func _physics_process(delta:float) -> void:
	if not is_instance_valid(player) or player.is_dead or player.gameplay_suspended:
		prompt.hide()
		tapped = null
		focus = null
		held = false
		return
	var nearest = null
	var best := 2.65
	var at:Vector3 = player.global_position
	for item in actions:
		if item.node.global_position.distance_squared_to(at)>25.0:
			continue
		if item.has("hp") and item.node.to_local(at).z > 0:
			continue
		if item.get("open",false) and item.price>0 or item.get("hp",0)==4:
			continue
		var dist:float = _distance(item,at)
		if dist >= 2.65:
			continue
		if nearest != null and nearest.has("leaf") and not item.has("leaf"):
			continue
		if dist < best or (item.has("leaf") and not nearest.has("leaf")):
			nearest = item
			best = dist
	var use_now:bool = tapped != null and tapped == nearest
	tapped = null
	if nearest != focus:
		held = false
		repair = 0
		focus = nearest
	prompt.visible = focus != null
	if not prompt.visible:
		return
	var title:String = focus.title
	if focus.has("hp"):
		title = "Hold to repair  %d/4   %d%%" % [focus.hp,int(repair/0.6*100)]
	elif focus.get("open",false):
		title = "Close " + title
	prompt.text = " E / X    %s   -   %d pts    |    %d available " % [title,focus.price,points]
	if focus.has("hp") or focus.price == 0:
		prompt.text = " E / X    " + title
	if focus.title in ["East alley","West alley"] and not unlocked("Residential Manor" if focus.title=="East alley" else "Blacksmith"):
		prompt.text = "Unlock the main entrance first"
		return
	if points < focus.price:
		prompt.text = "%s   |   Need %d more pts" % [title,focus.price-points]
		return
	if not (held if focus.has("hp") else use_now):
		repair = 0
		return
	if focus.has("hp"):
		repair += delta
		if repair >= 0.6:
			repair = 0
			focus.boards[focus.hp].show()
			focus.hp += 1
			points += 10
		return
	held = false
	if focus.has("leaf"):
		if focus.open:
			for actor in [player]+swarm.get_children():
				if actor is CharacterBody3D and _distance(focus,actor.global_position)<0.65:
					return
		focus.open = not focus.open
		focus.body.get_child(0).disabled = focus.open
		focus.tag.visible = not focus.open
		create_tween().tween_property(focus.leaf,"position:y",-3.2 if focus.open else 0.0,0.4)
		swarm.rebuild_grid()
	else:
		player.rifle.reserve += 60
		player.rifle.ammo_changed.emit(player.rifle.ammo,player.rifle.reserve)
	points -= focus.price

func unlocked(title:String) -> bool:
	for item in actions:
		if item.title == title:
			return item.open
	return false

func reset_match() -> void:
	points = 500
	for item in actions:
		if item.has("leaf"):
			item.open = false
			item.body.get_child(0).disabled = false
			item.leaf.position.y = 0
			item.tag.show()
		if item.has("hp"):
			item.hp = 4
			for board in item.boards:
				board.show()
	swarm.rebuild_grid()

func _lighting() -> void:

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

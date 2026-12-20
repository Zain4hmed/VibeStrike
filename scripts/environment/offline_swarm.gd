extends Node3D

# Solo waves stay small even after many rounds.
const SOLO_MAX_ALIVE := 3
const SOLO_MAX_WAVE_SIZE := 6
const SOLO_SPAWN_INTERVAL := 1.6
const Survival = preload("res://scripts/ui/survival_style.gd")

const Infected = preload("res://scripts/environment/infected.gd")
var village
var routes := preload("res://scripts/environment/village_routes.gd").new()
var grid := AStarGrid2D.new()
var halo_map: Node3D
var supplies: Array[Node3D] = []
var supplied_wave := 0
var kills := 0
var wave := 0
var pending := 0
var break_time := 3.0
var next_spawn := 3.0
var restart := 0.0
var origin: Vector3
var status := Label.new()
var enemies: Array[CharacterBody3D] = []
var ambience := AudioStreamPlayer.new()
var last_display := Vector4i(-1,-1,-1,-1)

func _exit_tree() -> void:
	ambience.stop()
	ambience.stream = null

@onready var player = get_parent()

func _ready() -> void:
	add_to_group("offline_survival")
	var loop := preload("res://assets/audio/undead/warehouse.ogg").duplicate() as AudioStreamOggVorbis
	loop.loop = true
	ambience.stream = loop
	ambience.volume_db = -23
	top_level = true
	global_transform = Transform3D.IDENTITY
	origin = player.global_position
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(ambience)
	ambience.play()
	layer.add_child(status)
	status.set_anchors_preset(Control.PRESET_CENTER_TOP)
	status.offset_left = -195
	status.offset_right = 195
	status.offset_top = 16
	status.offset_bottom = 52
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_stylebox_override("normal", Survival.panel(Survival.GOLD))
	status.add_theme_color_override("font_color", Survival.GOLD)
	status.add_theme_font_size_override("font_size", 17)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if player.get_parent().active_map_id == "forgotten":
		village = player.get_parent().active_map
		village.player = player
		village.swarm = self
	rebuild_grid()
	if halo_map:
		_drop_supplies()

func rebuild_grid() -> void:
	grid.clear()
	grid.region = Rect2i(-34,-39,69,79) if village else Rect2i(-28, -21, 57, 43)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	# Expand arena cover by the capsule radius for clearance.
	var arena = get_parent() if get_parent().has_method("get_navigation_height") else player.get_parent().active_map
	if arena.has_method("get_navigation_height"):
		halo_map = arena
		grid.region = preload("res://scripts/environment/halo_ground.gd").REGION
		grid.update()
		for z in range(grid.region.position.y,grid.region.end.y):
			for x in range(grid.region.position.x,grid.region.end.x):
				var cell := Vector2i(x,z)
				if not is_finite(halo_map.get_navigation_height(cell)):
					grid.set_point_solid(cell)
		return
	for shape in arena.find_children("*", "CollisionShape3D", true, false):
		if not shape.shape is BoxShape3D or shape.disabled:
			continue
		var size: Vector3 = shape.shape.size
		var bounds: AABB = shape.global_transform * AABB(-size * 0.5, size)
		if bounds.end.y < 0.1 or bounds.position.y > 1.85:
			continue
		bounds = bounds.grow(0.48)
		for x in range(ceili(bounds.position.x), floori(bounds.end.x) + 1):
			for z in range(ceili(bounds.position.z), floori(bounds.end.z) + 1):
				if grid.is_in_bounds(x, z):
					grid.set_point_solid(Vector2i(x, z))

	if village:
		routes.build(village, grid)
		for enemy in get_children():
			if enemy is Infected:
				enemy.repath = 0.0
				enemy.path.clear()

func route(start: Vector2, end: Vector2) -> PackedVector2Array:
	var a := Vector2i(start.round()).clamp(grid.region.position, grid.region.end - Vector2i.ONE)
	var b := Vector2i(end.round()).clamp(grid.region.position, grid.region.end - Vector2i.ONE)
	var points := grid.get_point_path(a, b, true)
	if points.size() > 1:
		points.remove_at(0)
	return points

# Shuffle a small deck so each wave includes different silhouettes.
var roster: Array = []

func _enemy() -> CharacterBody3D:
	if roster.is_empty():
		roster = ["", "", "manthing", "monster__pickaxe_gilla", "zombie"]
		roster.shuffle()
	var enemy := Infected.new()
	enemy.kind = roster.pop_back()
	if enemy.kind == "zombie" and enemies.any(func(e): return e.kind == "zombie"):
		enemy.kind = ""
	return enemy

func _spawn() -> void:
	if village:
		var entries := []
		for w in village.windows:
			if w.area=="Tavern" or w.area=="Forge" and village.unlocked("Blacksmith") or w.area=="Manor" and village.unlocked("Residential Manor") or w.area=="Chapel" and village.unlocked("Chapel"):
				entries.append(w)
		entries.shuffle()
		for w in entries:
			var at:Vector3 = w.marker.global_position
			if get_children().any(func(n): return n is CharacterBody3D and (n.entry == w or n.position.distance_to(at)<1.6)):
				continue
			var enemy := _enemy()
			enemy.position = at
			enemy.entry = w
			add_child(enemy)
			enemy.look_at(w.node.global_position)
			pending -= 1
			return
		return
	var pos: Vector3 = player.global_position
	var start := Vector2(pos.x, pos.z)
	for attempt in 32:
		var point := (start + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(10, 21)).round()
		var cell := Vector2i(point)
		if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):
			continue
		var height := 0.04
		if halo_map:
			height = halo_map.get_navigation_height(cell) + 0.05
		var location := Vector3(point.x, height, point.y)
		if not spawn_clear(location) or enemies.any(func(n): return n.position.distance_to(location) < 1.6):
			continue
		var zombie := _enemy()
		zombie.position = location
		add_child(zombie)
		pending -= 1
		zombie.look_at(Vector3(pos.x, location.y, pos.z))
		return

func _physics_process(delta: float) -> void:
	status.visible = not player.gameplay_suspended
	if player.is_dead:
		if restart <= 0:
			_clear_supplies()
			supplied_wave = 0
			roster.clear()
			restart = 3.0
			for child in get_children():
				if child is CharacterBody3D:
					child.queue_free()
		restart -= delta
		status.text = "FALLEN    /    %d KILLS     RESTART IN  %d" % [kills, ceili(restart)]
		if restart <= 0:
			player.respawn_at(origin, 30, 120)
			if village:
				village.reset_match()
			wave = 0
			pending = 0
			break_time = 3.0
			next_spawn = 3
			kills = 0
		return
	if player.gameplay_suspended:
		return
	_collect_supplies()
	var alive := 0
	for child in enemies:
		if child.health > 0:
			alive += 1
	if alive + pending == 0:
		if wave > supplied_wave:
			supplied_wave = wave
			_drop_supplies()
		break_time -= delta
		last_display.x = -1
		status.text = "WAVE %02d   /   %ds     KILLS  %d" % [wave + 1, ceili(break_time), kills]
		if village:
			status.text += "     %d PTS" % village.points
		if break_time > 0:
			return
		wave += 1
		pending = mini(1 + wave, SOLO_MAX_WAVE_SIZE)
		if halo_map:
			player.rifle.reserve = mini(240, player.rifle.reserve + 45)
			player.rifle.ammo_changed.emit(player.rifle.ammo, player.rifle.reserve)
		break_time = 6.0
		next_spawn = 0
	next_spawn -= delta
	var display := Vector4i(wave,alive + pending,kills,village.points if village else 0)
	if display != last_display:
		last_display = display
		var text := "WAVE %02d   /   %d LEFT     KILLS  %d" % [wave, alive + pending, kills]
		status.text = text + ("    %d PTS" % display.w if village else "")
	if next_spawn <= 0 and pending > 0 and alive < SOLO_MAX_ALIVE:
		next_spawn = SOLO_SPAWN_INTERVAL
		_spawn()

func _clear_supplies() -> void:
	for pack in supplies:
		pack.queue_free()
	supplies.clear()

func _drop_supplies() -> void:
	_clear_supplies()
	if halo_map:
		_drop_halo_supplies()
		return
	# Use the same clearance grid as the swarm. Keep one pair inside and one outside.
	for indoor in [true, false]:
		if village and not indoor and not village.unlocked("Village Square"):
			continue
		var cells: Array[Vector2i] = []
		for x in range(-16, 17):
			for z in (range(21,36) if village and indoor else range(-15,16)):
				var cell := Vector2i(x, z)
				if village and (abs(x)>6 if indoor else maxi(absi(x),absi(z))>8):
					continue
				if grid.is_point_solid(cell) or not village and (maxi(absi(x), absi(z)) < 11) != indoor:
					continue
				var point := Vector3(x, 0, z)
				if point.distance_to(player.global_position) > 2.0 and point.distance_to(Vector3(-8.5,0,0)) > 2:
					cells.append(cell)
		cells.shuffle()
		for medical in [true, false]:
			while not cells.is_empty():
				var cell: Vector2i = cells.pop_back()
				var point := Vector3(cell.x, 0.05, cell.y)
				if supplies.any(func(other): return other.position.distance_to(point) < 4):
					continue
				_add_supply(point, medical)
				break

func _add_supply(point: Vector3, medical: bool) -> void:
	var pack := Node3D.new()
	pack.position = point
	pack.set_meta("medical", medical)
	add_child(pack)
	supplies.append(pack)
	_draw_pack(pack, medical)

func _drop_halo_supplies() -> void:
	var center: Vector3 = player.global_position
	for medical in [true, false, true, false]:
		for attempt in 100:
			var offset := Vector2.RIGHT.rotated(randf()*TAU)*randf_range(5,22)
			var cell := Vector2i(roundi(center.x+offset.x),roundi(center.z+offset.y))
			if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):
				continue
			var height: float = halo_map.get_navigation_height(cell)
			if absf(height-center.y)>2:
				continue
			var point := Vector3(cell.x,height+0.05,cell.y)
			if supplies.any(func(other): return other.position.distance_to(point)<4):
				continue
			_add_supply(point,medical)
			break

func _draw_pack(pack: Node3D, medical: bool) -> void:
	var accent := Color("#60ffad") if medical else Color("#ffbf47")
	_piece(pack, Vector3(0,0.16,0), Vector3(0.66,0.31,0.43), Color("#243239"))
	_piece(pack, Vector3(0,0.32,0), Vector3(0.68,0.045,0.45), accent)
	for face in [-0.22, 0.22]:
		if medical:
			_piece(pack, Vector3(0,0.16,face), Vector3(0.22,0.065,0.02), accent)
			_piece(pack, Vector3(0,0.16,face), Vector3(0.065,0.22,0.025), accent)
		else:
			for x in [-0.1,0.0,0.1]:
				_piece(pack, Vector3(x,0.16,face), Vector3(0.05,0.19,0.02), accent)
	var tag := Label3D.new()
	tag.text = "+35 HP" if medical else "+60 AMMO"
	tag.position.y = 0.75
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = accent
	tag.font_size = 48
	tag.outline_size = 10
	pack.add_child(tag)

func _piece(pack: Node3D, at: Vector3, size: Vector3, color: Color) -> void:
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	part.mesh = mesh
	part.position = at
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	part.material_override = mat
	pack.add_child(part)

func _collect_supplies() -> void:
	for pack in supplies:
		if player.global_position.distance_to(pack.global_position) > 1.3:
			continue
		var ray := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP, pack.global_position + Vector3.UP * 0.25, 1)
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		if pack.get_meta("medical"):
			if player.health >= 100:
				continue
			player.set_authoritative_health(mini(100, player.health + 35))
		else:
			player.rifle.reserve = mini(240, player.rifle.reserve + 60)
			player.rifle.ammo_changed.emit(player.rifle.ammo, player.rifle.reserve)
		supplies.erase(pack)
		pack.queue_free()
		break

func spawn_clear(_at:Vector3) -> bool:
	return true

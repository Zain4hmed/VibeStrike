extends "res://scripts/environment/offline_swarm.gd"

# One arena per server. Only the authority runs pathfinding and combat.
var survivors := []
var loot_viewers := []
var loot_clock := 0.0
var replicas := {}
var send_in := 0.0
var retarget_in := 0.0
const GAITS := ["ZombieRun","UAL/Jog_Fwd","UAL/Sprint","UAL/Crouch_Fwd"]
const SWINGS := ["ZombieSwipe","ZombieBite","UAL/Punch_Jab","UAL/Punch_Cross"]
const KINDS := ["","zombie","manthing","monster__pickaxe_gilla"]
const RECORD := 18
var target_load := {}
var room_title := ""
const INTERVAL := 1.0/15.0

func _ready() -> void:
	player = null
	room_title = "WI-FI" if NetworkManager.room=="wifi" else "INTERNET"
	if multiplayer.is_server():
		add_child(status)
		status.hide()
		add_child(ambience)
		rebuild_grid()
		return
	add_to_group("offline_survival")
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(status)
	status.set_anchors_preset(Control.PRESET_CENTER_TOP)
	status.offset_left = -195
	status.offset_right = 195
	status.offset_top = 16
	status.offset_bottom = 52
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_stylebox_override("normal",Survival.panel(Survival.GOLD))
	status.add_theme_color_override("font_color",Survival.GOLD)
	add_child(ambience)
	ambience.stream = preload("res://assets/audio/undead/warehouse.ogg").duplicate()
	ambience.stream.loop = true
	ambience.volume_db = -23
	ambience.play()

func spawn_clear(at:Vector3) -> bool:
	for pawn in survivors:
		if pawn.position.distance_squared_to(at)<36:
			return false
	return true

func _physics_process(delta:float) -> void:
	if not NetworkManager.networked:
		return
	if not multiplayer.is_server(): return
	var pawns:Dictionary = get_tree().current_scene.players
	survivors.clear()
	for id in NetworkManager.player_ids:
		if pawns.has(id) and not pawns[id].is_dead:
			survivors.append(pawns[id])
	if survivors.is_empty():
		for z in enemies:
			z.set_physics_process(false)
			if NetworkManager.player_ids.is_empty(): z.queue_free()
		if NetworkManager.player_ids.is_empty():
			if supplies: _clear_supplies()
			loot_viewers.clear()
			supplied_wave = 0
			wave = 0
			kills = 0
			pending = 0
			break_time = 3
		return
	player = survivors[0]
	if wave==0 and supplies.is_empty() and loot_viewers.is_empty():
		_drop_supplies()
	loot_clock -= delta
	if loot_clock<=0:
		loot_clock = 0.12
		_supplies()
	retarget_in -= delta
	var alive := 0
	var rebalance := retarget_in<=0
	if rebalance:
		retarget_in = 0.4
		target_load.clear()
		for z in enemies:
			if z.health>0 and survivors.has(z.player):
				target_load[z.player] = target_load.get(z.player,0)+1
	for z in enemies:
		if z.health<=0: continue
		alive += 1
		if not z.is_physics_processing(): z.set_physics_process(true)
		if not survivors.has(z.player) or (rebalance and z.attack<=0):
			_target(z)
	if alive+pending==0:
		if wave>0 and wave>supplied_wave:
			supplied_wave = wave
			_drop_supplies()
			loot_viewers.clear()
		break_time -= delta
		if break_time<=0:
			wave += 1
			pending = 3+wave*2+2*(survivors.size()-1)
			for id in NetworkManager.player_ids:
				var ammo:Dictionary = NetworkManager.server_ammo[id]
				ammo.reserve = mini(240,ammo.reserve+45)
				NetworkManager._sync_ammo(id)
			next_spawn = 0
			break_time = 6
	next_spawn -= delta
	if pending>0 and alive<12 and next_spawn<=0:
		player = survivors.pick_random()
		var before := pending
		_spawn()
		alive += before-pending
		next_spawn = maxf(0.35,1.1-wave*0.08)
	send_in -= delta
	if send_in>0: return
	send_in += INTERVAL
	# Full snapshots allow a late join without a separate enemy spawn stream.
	var packet := PackedByteArray()
	packet.resize(RECORD*enemies.size())
	var offset := 0
	for z in enemies:
		packet.encode_u64(offset,z.get_instance_id())
		packet.encode_s16(offset+8,roundi(z.position.x*100))
		packet.encode_s16(offset+10,roundi(z.position.y*100))
		packet.encode_s16(offset+12,roundi(z.position.z*100))
		packet.encode_s16(offset+14,roundi(wrapf(z.rotation.y,-PI,PI)*10000))
		packet[offset+16] = z.health
		var swing := maxi(0,SWINGS.find(z.swing))
		var gait := maxi(0,GAITS.find(z.stride))
		packet[offset+17] = KINDS.find(z.kind) | (4 if z.running else 0) | (8 if z.attack>0 else 0) | (swing<<4) | (gait<<6)
		offset += RECORD
	for id in NetworkManager.player_ids:
		snapshot.rpc_id(id,packet,wave,alive+pending,kills,ceili(break_time))

func _target(z:CharacterBody3D) -> void:
	# Score in metres. Prefer a clear approach, avoid piling onto one pawn
	# and keep a current target when two players run alongside one another.
	if survivors.has(z.player):
		target_load[z.player] = maxi(0,target_load.get(z.player,0)-1)
	var chosen = survivors[0]
	var best := INF
	for candidate in survivors:
		var distance := z.position.distance_to(candidate.position)
		var cost:float = distance + 3.5*target_load.get(candidate,0)
		if candidate==z.player: cost -= 1.7
		if survivors.size()>1:
			var ray := PhysicsRayQueryParameters3D.create(z.position+Vector3.UP,candidate.position+Vector3.UP,1)
			if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
				cost += 7.0
			elif distance<1.55:
				cost = distance-20.0
		if cost<best:
			best = cost
			chosen = candidate
	target_load[chosen] = target_load.get(chosen,0)+1
	if z.player!=chosen:
		z.player = chosen
		z.repath = 0
		z.path.clear()
		z.attack = 0

@rpc("authority","call_remote","unreliable_ordered")
func snapshot(packet:PackedByteArray,round_id:int,left:int,total:int,wait:int) -> void:
	player = get_tree().get_first_node_in_group("player")
	if not player or packet.size()%RECORD!=0: return
	var display := Vector4i(round_id,left,total,NetworkManager.player_ids.size())
	if last_display!=display or left==0:
		last_display = display
		status.text = "%s   WAVE %02d    %s    %d KILLS    %d/8" % [room_title,round_id,("%d LEFT"%left if left else "NEXT IN %ds"%wait),total,NetworkManager.player_ids.size()]
	var seen := {}
	for offset in range(0,packet.size(),RECORD):
		var id := packet.decode_u64(offset)
		seen[id] = true
		var at := Vector3(packet.decode_s16(offset+8),packet.decode_s16(offset+10),packet.decode_s16(offset+12))*0.01
		var yaw := packet.decode_s16(offset+14)*0.0001
		var hp := packet[offset+16]
		var flags := packet[offset+17]
		var running := bool(flags&4)
		var attacking := bool(flags&8)
		if not replicas.has(id):
			if hp<=0: continue
			var enemy := Infected.new()
			enemy.kind = KINDS[flags&3]
			enemy.position = at
			enemy.rotation.y = yaw
			add_child(enemy)
			enemy.set_physics_process(false)
			enemy.collision_layer = 0
			enemy.collision_mask = 0
			for area in enemy.get_children():
				if area is Area3D: area.collision_layer = 0
			replicas[id] = {"node":enemy,"attacking":false}
		var state:Dictionary = replicas[id]
		var z = state.node
		if not is_instance_valid(z): continue
		# Skip skeleton work outside the camera. Retain spatial audio and motion.
		var camera := get_viewport().get_camera_3d()
		if camera:
			var offset_to_enemy:Vector3 = at+Vector3.UP-camera.global_position
			z.animation.active = offset_to_enemy.length_squared()<9 or -camera.global_basis.z.dot(offset_to_enemy.normalized())>0.18
		state.at = at
		state.yaw = yaw
		if hp<z.health:
			z.apply_damage(z.health-hp,"body",player.global_position)
		if z.health<=0: continue
		var stride:String = GAITS[flags>>6] if running or flags>>6==3 else "ZombieWalk"
		if running!=z.running or stride!=z.stride:
			z.running = running
			z._choose_gait()
			z.stride = stride
			if stride in ["UAL/Jog_Fwd","UAL/Sprint"]: z.pace = 1.0
		if attacking and not state.attacking:
			var swing:String = SWINGS[(flags>>4)&3]
			z.sounds.vocal("bite" if swing=="ZombieBite" else "swipe")
			if z.variant: z._lunge()
			else: z._play(swing)
		state.attacking = attacking

	for id in replicas.keys():
		if not seen.has(id):
			if is_instance_valid(replicas[id].node): replicas[id].node.queue_free()
			replicas.erase(id)

func _process(delta:float) -> void:
	if not NetworkManager.networked or multiplayer.is_server(): return
	var weight := 1.0-exp(-delta*22)
	for id in replicas:
		var state:Dictionary = replicas[id]
		var z = state.node
		if not is_instance_valid(z): continue
		var moving:bool = z.position.distance_squared_to(state.at)>0.001
		z.position = z.position.lerp(state.at,weight)
		z.rotation.y = lerp_angle(z.rotation.y,state.yaw,weight)
		if z.flash>0:
			z.flash -= delta
			z.tint.albedo_color.a = clampf(z.flash*4,0,0.82)
			if z.flash<=0:
				for mesh in z.surfaces: mesh.material_overlay = null
		z.hurt -= delta
		if z.health>0 and z.hurt<=0 and not state.attacking:
			z._move_clip()
			if moving: z.sounds.chase(delta,z.running,z.pace)

func _supplies() -> void:
	for pack in supplies.duplicate():
		for pawn in survivors:
			if pawn.global_position.distance_squared_to(pack.global_position)>1.96: continue
			var ray := PhysicsRayQueryParameters3D.create(pawn.global_position+Vector3.UP,pack.global_position+Vector3.UP*0.25,1)
			if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): continue
			var id:int = pawn.peer_identifier
			if pack.get_meta("medical"):
				if pawn.health>=100: continue
				var hp := mini(100,pawn.health+35)
				NetworkManager.server_health[id] = hp
				NetworkManager.replicate_player_health.rpc(id,hp,-2)
			else:
				var ammo:Dictionary = NetworkManager.server_ammo[id]
				if ammo.reserve>=240: continue
				ammo.reserve = mini(240,ammo.reserve+60)
				NetworkManager._sync_ammo(id)
			supplies.erase(pack)
			pack.queue_free()
			loot_viewers.clear()
			break
	for id in NetworkManager.player_ids:
		if loot_viewers.has(id): continue
		var items := PackedVector3Array()
		for pack in supplies:
			items.append(Vector3(pack.position.x,pack.position.y+(100.0 if pack.get_meta("medical") else 0.0),pack.position.z))
		show_supplies.rpc_id(id,items)
		loot_viewers.append(id)

@rpc("authority","call_remote","reliable")
func show_supplies(items:PackedVector3Array) -> void:
	_clear_supplies()
	for item in items:
		var pack := Node3D.new()
		var medical: bool = item.y > 50.0
		pack.position = Vector3(item.x,item.y-(100.0 if medical else 0.0),item.z)
		add_child(pack)
		supplies.append(pack)
		_draw_pack(pack,medical)

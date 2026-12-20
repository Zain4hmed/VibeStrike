extends Node

signal status_changed(message: String)
signal player_count_changed(count: int)

const DEFAULT_PORT := 9080
const MAX_PLAYERS := 8
const MAGAZINE_CAPACITY := 30
const STARTING_RESERVE := 120
const RELOAD_DURATION := 2.0
const MAX_HEALTH := 100
const BODY_DAMAGE := 25
const HEADSHOT_DAMAGE := 50
const FRIENDLY_FIRE_ENABLED := false
const COOP := "coop"
const NETWORK_PROTOCOL_VERSION := 8
const NETWORK_BUILD_ID := "halo-movement-12"
const HANDSHAKE_TIMEOUT := 5.0
const TRAINING_MAP_ID := "training_ground"
@export_range(1.0, 10.0, 0.5) var respawn_delay_seconds := 3.0
@export_range(0.0, 5.0, 0.25) var spawn_protection_seconds := 2.0
@export_range(10.0, 180.0, 5.0) var dropped_weapon_lifetime := 45.0
@export_range(1, 20, 1) var kills_to_win := 5
var status := "Offline"
var dedicated := false
var hosting := false
var networked := false
var wants_coop := false
var room := "wifi"
const LAN_PORT := 9081
const INTERNET_PORT := 9082
var selected_map := TRAINING_MAP_ID
var max_players := MAX_PLAYERS
var player_ids: Array[int] = []
var loadouts := {}
var server_ammo: Dictionary = {}
var server_health: Dictionary = {}
var player_teams: Dictionary = {}
var player_kills: Dictionary = {}
var player_deaths: Dictionary = {}
var team_scores := [0, 0] # 0 blue, 1 red
var match_finished := false
var team_preference := -1 # -1 automatic, 0 blue, 1 red
var dropped_weapons: Dictionary = {}
var spawn_protection_until: Dictionary = {}
var _death_awarded: Dictionary = {}
var _next_drop_id := 1
var shot_cooldowns: Dictionary = {}
var reload_tokens: Dictionary = {}
var spawn_slots: Dictionary = {}
var movement_send_rate := 0.0
var snapshot_receive_rate := 0.0
var snapshot_send_rate := 0.0
var rtt_msec := -1.0
var _movement_sent_count := 0
var _snapshot_received_count := 0
var _snapshot_sent_count := 0
var _rate_clock := 0.0
var _ping_clock := 0.0
var _pending_pings: Dictionary = {}
var _state_sequences: Dictionary = {}
var _last_sent_states: Dictionary = {}
var _handshake_pending := false
var _handshake_clock := 0.0
var _server_map_ready := false
var _pending_spawn_data: Dictionary = {}

func _ready() -> void:
	set_process(true)
	var args := OS.get_cmdline_user_args()
	var port := DEFAULT_PORT
	var join_address := ""
	for arg in args:
		if arg == "--server":
			dedicated = true
		elif arg.begins_with("--port="):
			port = clampi(arg.trim_prefix("--port=").to_int(), 1, 65535)
		elif arg.begins_with("--join="):
			join_address = arg.trim_prefix("--join=")
		elif arg.begins_with("--map="):
			selected_map = _normalize_map_id(arg.trim_prefix("--map="))
	if "--internet" in args:
		room = "internet"
		selected_map = COOP
		if port == DEFAULT_PORT: port = INTERNET_PORT
	if dedicated:
		start_dedicated_server(port)
	elif not join_address.is_empty():
		join_game(join_address, port)

func note_movement_sent() -> void:
	_movement_sent_count += 1

func note_snapshot_sent() -> void:
	_snapshot_sent_count += 1

func _process(delta: float) -> void:
	if _handshake_pending:
		_handshake_clock += delta
		if _handshake_clock >= HANDSHAKE_TIMEOUT:
			_fail_connection("Server compatibility check timed out. Restart the server from the current project and reload this client.")
	_rate_clock += delta
	_ping_clock += delta
	if _rate_clock >= 1.0:
		movement_send_rate = float(_movement_sent_count) / _rate_clock
		snapshot_receive_rate = float(_snapshot_received_count) / _rate_clock
		snapshot_send_rate = float(_snapshot_sent_count) / _rate_clock
		_movement_sent_count = 0
		_snapshot_received_count = 0
		_snapshot_sent_count = 0
		_rate_clock = 0.0
	if networked and not multiplayer.is_server() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and _ping_clock >= 2.0:
		_ping_clock = 0.0
		var nonce := Time.get_ticks_usec()
		_pending_pings[nonce] = nonce
		ping_request.rpc_id(1, nonce)

func start_dedicated_server(port: int = DEFAULT_PORT) -> Error:
	var peer := WebSocketMultiplayerPeer.new()
	var result := peer.create_server(port, "127.0.0.1" if room=="internet" else "0.0.0.0")
	if result != OK:
		_set_status("Server failed to start: %s" % error_string(result))
		return result
	multiplayer.multiplayer_peer = peer
	networked = true
	dedicated = true
	hosting = true
	player_ids.clear()
	spawn_slots.clear()
	loadouts.clear()
	server_ammo.clear()
	server_health.clear()
	player_teams.clear()
	_reset_match_state()
	shot_cooldowns.clear()
	reload_tokens.clear()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_set_status("Dedicated server listening on port %d (build %s, map %s)" % [port, NETWORK_BUILD_ID, selected_map])
	return OK

func host_game(port: int = DEFAULT_PORT, map_id: String = TRAINING_MAP_ID) -> Error:
	var peer := WebSocketMultiplayerPeer.new()
	var result := peer.create_server(port, "0.0.0.0")
	if result != OK:
		_set_status("Host failed to start: %s" % error_string(result))
		return result
	multiplayer.multiplayer_peer = peer
	networked = true
	hosting = true
	dedicated = false
	selected_map = _normalize_map_id(map_id)
	player_ids.clear()
	spawn_slots.clear()
	loadouts.clear()
	server_ammo.clear()
	server_health.clear()
	player_teams.clear()
	_reset_match_state()
	shot_cooldowns.clear()
	reload_tokens.clear()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	get_tree().call_group("game_root", "set_active_map", selected_map)
	_spawn_player(1, team_preference)
	_set_status("Hosting on port %d (map %s)" % [port, selected_map])
	return OK

func join_game(address: String, port: int = DEFAULT_PORT, coop := false) -> Error:
	var peer := WebSocketMultiplayerPeer.new()
	wants_coop = coop
	var clean_address := address.strip_edges()
	if clean_address.begins_with("ws://") or clean_address.begins_with("wss://"):
		clean_address = clean_address.trim_prefix("ws://").trim_prefix("wss://")
	var endpoint := "ws://%s:%d" % [clean_address, port]
	if address.begins_with("wss://"):
		endpoint = address
	var result := peer.create_client(endpoint)
	if result != OK:
		_set_status("Could not start connection: %s" % error_string(result))
		return result
	multiplayer.multiplayer_peer = peer
	networked = true
	hosting = false
	dedicated = false
	_server_map_ready = false
	_pending_spawn_data.clear()
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
		multiplayer.connection_failed.connect(_on_connection_failed)
		multiplayer.server_disconnected.connect(_on_server_disconnected)
	_set_status("Joining Halo Arena..." if coop else "Connecting to %s:%d..." % [clean_address,port])
	return OK

func disconnect_from_game() -> void:
	if multiplayer.multiplayer_peer is WebSocketMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	networked = false
	hosting = false
	dedicated = false
	player_ids.clear()
	spawn_slots.clear()
	loadouts.clear()
	server_ammo.clear()
	server_health.clear()
	player_teams.clear()
	player_kills.clear()
	player_deaths.clear()
	dropped_weapons.clear()
	spawn_protection_until.clear()
	_death_awarded.clear()
	team_scores = [0, 0]
	match_finished = false
	_handshake_pending = false
	_server_map_ready = false
	_pending_spawn_data.clear()
	get_tree().call_group("game_root", "clear_network_players")
	get_tree().call_group("game_root", "clear_weapon_pickups")
	dropped_weapons.clear()
	_set_status("Disconnected")
	player_count_changed.emit(0)

func _on_connected_to_server() -> void:
	_handshake_pending = true
	_handshake_clock = 0.0
	_set_status("Connected; checking server build…")
	client_hello.rpc_id(1, NETWORK_PROTOCOL_VERSION, NETWORK_BUILD_ID + "/" + room, team_preference)

func _on_connection_failed() -> void:
	_fail_connection("Connection failed")

func _on_server_disconnected() -> void:
	_fail_connection("Server disconnected")

func _fail_connection(message: String) -> void:
	_handshake_pending = false
	if multiplayer.multiplayer_peer is WebSocketMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	networked = false
	hosting = false
	dedicated = false
	player_ids.clear()
	spawn_slots.clear()
	loadouts.clear()
	server_ammo.clear()
	server_health.clear()
	player_teams.clear()
	player_kills.clear()
	player_deaths.clear()
	dropped_weapons.clear()
	spawn_protection_until.clear()
	_death_awarded.clear()
	team_scores = [0, 0]
	match_finished = false
	_server_map_ready = false
	_pending_spawn_data.clear()
	get_tree().call_group("game_root", "clear_network_players")
	get_tree().call_group("game_root", "clear_weapon_pickups")
	dropped_weapons.clear()
	player_count_changed.emit(0)
	_set_status(message)

func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	# Admit and spawn only after this peer's protocol hello has been validated.
	_set_status("Peer %d connected; checking compatibility" % peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	player_ids.erase(peer_id)
	spawn_slots.erase(peer_id)
	loadouts.erase(peer_id)
	server_ammo.erase(peer_id)
	server_health.erase(peer_id)
	player_teams.erase(peer_id)
	player_kills.erase(peer_id)
	player_deaths.erase(peer_id)
	spawn_protection_until.erase(peer_id)
	_death_awarded.erase(peer_id)
	shot_cooldowns.erase(peer_id)
	reload_tokens.erase(peer_id)
	remove_player(peer_id)
	# Let WebSocketMultiplayerPeer finish pruning the closed socket before sending
	# roster updates; clients may disconnect at nearly the same instant.
	call_deferred("_broadcast_roster_after_disconnect", peer_id)
	_set_status("Peer %d disconnected" % peer_id)

func _broadcast_roster_after_disconnect(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	for connected_peer_id in multiplayer.get_peers():
		remove_player.rpc_id(connected_peer_id, peer_id)
	replicate_match_state.rpc(_make_match_state())

func _spawn_player(peer_id: int, preferred_team: int = -1, respawn: bool = false) -> void:
	if peer_id in player_ids:
		return
	if not respawn:
		player_ids.append(peer_id)
		player_teams[peer_id] = _choose_team(preferred_team)
		player_kills[peer_id] = 0
		player_deaths[peer_id] = 0
	server_ammo[peer_id] = {"mag": MAGAZINE_CAPACITY, "reserve": STARTING_RESERVE}
	server_health[peer_id] = MAX_HEALTH
	var spawn_pos := get_spawn_position(peer_id)
	spawn_protection_until[peer_id] = Time.get_ticks_msec() / 1000.0 + spawn_protection_seconds
	spawn_player.rpc(peer_id, spawn_pos, MAGAZINE_CAPACITY, STARTING_RESERVE, int(player_teams.get(peer_id, 0)))
	player_count_changed.emit(player_ids.size())
	replicate_match_state.rpc(_make_match_state())
	_set_status("Peer %d joined (%d/%d)" % [peer_id, player_ids.size(), max_players])

func get_spawn_position(peer_id: int) -> Vector3:
	# Peer IDs are random/non-contiguous. Deriving spawn positions from peer_id
	# modulo capacity can put separate players in the same slot. Allocate the
	# first free slot and retain it until that peer disconnects.
	var team := int(player_teams.get(peer_id, posmod(int(spawn_slots.get(peer_id, 0)), 2)))
	var points := [Vector3(-7,0.1,24), Vector3(7,0.1,24), Vector3(-13,0.1,24), Vector3(13,0.1,24), Vector3(-7,0.1,-24), Vector3(7,0.1,-24), Vector3(-13,0.1,-24), Vector3(13,0.1,-24)]
	if not spawn_slots.has(peer_id):
		var occupied: Dictionary = {}
		for existing_peer in spawn_slots:
			if int(player_teams.get(existing_peer, -1)) == team:
				occupied[int(spawn_slots[existing_peer])] = true
		var assigned_slot := -1
		var start_slot := 0 if team == 0 else 4
		for candidate in range(start_slot, start_slot + (8 if selected_map==COOP else 4)):
			if not occupied.has(candidate):
				assigned_slot = candidate
				break
		if assigned_slot < 0:
			assigned_slot = start_slot + posmod(spawn_slots.size(), 4)
		spawn_slots[peer_id] = assigned_slot
	if selected_map == COOP:
		var positions := [
			Vector3(-25,0.19,-6), Vector3(-23,0.19,-4),
			Vector3(-25,0.19,0), Vector3(-23,0.19,0),
			Vector3(-25,0.19,4), Vector3(-23,0.19,4),
			Vector3(-25,0.19,6), Vector3(-23,0.19,8)]
		return positions[int(spawn_slots[peer_id])]
	return points[int(spawn_slots[peer_id])]

@rpc("authority", "call_local", "reliable")
func spawn_player(peer_id: int, spawn_pos: Vector3, magazine: int = MAGAZINE_CAPACITY, reserve: int = STARTING_RESERVE, team: int = 0) -> void:
	# Different reliable RPC methods may be observed in a different order on
	# startup. Never create a player on a client until the server map is ready.
	if networked and not multiplayer.is_server() and not _server_map_ready:
		_pending_spawn_data[peer_id] = {"position": spawn_pos, "magazine": magazine, "reserve": reserve, "team": team}
		return
	if not peer_id in player_ids:
		player_ids.append(peer_id)
	player_teams[peer_id] = team
	get_tree().call_group("game_root", "spawn_network_player", peer_id, spawn_pos, true, team)
	if peer_id == multiplayer.get_unique_id():
		var local_player := get_tree().get_first_node_in_group("player")
		if local_player:
			local_player.rifle.set_network_ammo(magazine, reserve)
			local_player.set_authoritative_health(MAX_HEALTH)
		if not multiplayer.is_server():
			_handshake_pending = false
			_set_status("Spawned as peer %d" % peer_id)
	player_count_changed.emit(player_ids.size())

@rpc("authority", "call_remote", "reliable")
func remove_player(peer_id: int) -> void:
	player_ids.erase(peer_id)
	player_teams.erase(peer_id)
	player_kills.erase(peer_id)
	player_deaths.erase(peer_id)
	get_tree().call_group("game_root", "remove_network_player", peer_id)
	player_count_changed.emit(player_ids.size())

@rpc("any_peer", "call_remote", "reliable")
func client_hello(protocol_version: int, build_id: String, preferred_team: int = -1) -> void:
	if not multiplayer.is_server():
		return
	var requester := multiplayer.get_remote_sender_id()
	if protocol_version != NETWORK_PROTOCOL_VERSION or build_id != NETWORK_BUILD_ID + "/" + room:
		reject_client.rpc_id(requester, "Incompatible game build. Reload the Web export and restart the dedicated server from C:\\Development\\fps-arena.")
		await get_tree().create_timer(0.5).timeout
		if multiplayer.multiplayer_peer is WebSocketMultiplayerPeer:
			multiplayer.multiplayer_peer.disconnect_peer(requester)
		return
	if requester in player_ids:
		server_hello.rpc_id(requester, NETWORK_PROTOCOL_VERSION, NETWORK_BUILD_ID, selected_map, int(player_teams.get(requester, 0)))
		return
	if player_ids.size() >= max_players:
		reject_client.rpc_id(requester, "Server is full (%d players maximum)." % max_players)
		await get_tree().create_timer(0.5).timeout
		if multiplayer.multiplayer_peer is WebSocketMultiplayerPeer:
			multiplayer.multiplayer_peer.disconnect_peer(requester)
		return
	var assigned_team := _choose_team(preferred_team)
	server_hello.rpc_id(requester, NETWORK_PROTOCOL_VERSION, NETWORK_BUILD_ID, selected_map, assigned_team)
	# Server alone allocates and broadcasts all player spawns after admission.
	for peer_id in player_ids:
		_send_player_spawn(requester, peer_id)
	for drop_id in dropped_weapons:
		var drop: Dictionary = dropped_weapons[drop_id]
		replicate_weapon_pickup_created.rpc_id(requester, int(drop_id), int(drop.owner), drop.position, int(drop.mag), int(drop.reserve))
	replicate_match_state.rpc_id(requester, _make_match_state())
	_spawn_player(requester, assigned_team)

func _send_player_spawn(recipient_id: int, peer_id: int) -> void:
	var ammo: Dictionary = server_ammo.get(peer_id, {"mag": MAGAZINE_CAPACITY, "reserve": STARTING_RESERVE})
	rpc_id(recipient_id, "spawn_player", peer_id, get_spawn_position(peer_id), int(ammo.mag), int(ammo.reserve), int(player_teams.get(peer_id, 0)))

@rpc("authority", "call_remote", "reliable")
func server_hello(protocol_version: int, build_id: String, authoritative_map_id: String, assigned_team: int) -> void:
	if protocol_version != NETWORK_PROTOCOL_VERSION or build_id != NETWORK_BUILD_ID:
		_fail_connection("Incompatible server build. Update the dedicated server and Web export together.")
		return
	var game_root := get_tree().get_first_node_in_group("game_root")
	if wants_coop and authoritative_map_id != COOP:
		_fail_connection("Incompatible room. Choose a zombie server.")
		return
	selected_map = authoritative_map_id
	if game_root == null or not game_root.has_method("set_active_map") or not game_root.set_active_map(authoritative_map_id):
		_fail_connection("The server selected an unavailable map. Update this game build.")
		return
	_server_map_ready = true
	player_teams[multiplayer.get_unique_id()] = assigned_team
	var pending_spawns := _pending_spawn_data.duplicate()
	_pending_spawn_data.clear()
	for peer_id in pending_spawns:
		var spawn: Dictionary = pending_spawns[peer_id]
		spawn_player(int(peer_id), spawn.position, int(spawn.magazine), int(spawn.reserve), int(spawn.team))

func _normalize_map_id(_map_id: String) -> String:
	return COOP if _map_id==COOP else TRAINING_MAP_ID

@rpc("authority", "call_remote", "reliable")
func reject_client(reason: String) -> void:
	_fail_connection(reason)

func _on_client_input(peer_id: int, input_sequence: int, movement: Vector2, yaw: float, pitch: float, jumping: bool, sprinting: bool, stance_request: int) -> void:
	if not multiplayer.is_server():
		return
	if stance_request < 0 or stance_request > 3:
		return
	if not peer_id in player_ids or input_sequence < 1 or not movement.is_finite() or not is_finite(yaw) or not is_finite(pitch):
		return
	var current_player := get_tree().get_first_node_in_group("player_%d" % peer_id)
	if current_player == null or current_player.is_dead or input_sequence <= current_player.network_input_sequence:
		return
	movement = movement.limit_length(1.0)
	yaw = wrapf(yaw, -PI, PI)
	pitch = clampf(pitch, -1.48, 1.48)
	get_tree().call_group("game_root", "set_peer_input", peer_id, movement, yaw, pitch, jumping, sprinting, input_sequence, stance_request)

func process_authoritative_fire(peer_id: int, requested_direction: Vector3 = Vector3.ZERO) -> void:
	if not multiplayer.is_server() or not peer_id in player_ids or match_finished:
		return
	if reload_tokens.has(peer_id):
		_sync_ammo(peer_id)
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < float(shot_cooldowns.get(peer_id, 0.0)):
		_sync_ammo(peer_id)
		return
	var ammo: Dictionary = server_ammo.get(peer_id, {"mag":MAGAZINE_CAPACITY,"reserve":STARTING_RESERVE})
	if int(ammo.mag) <= 0:
		_sync_ammo(peer_id)
		return
	var shooter := get_tree().get_first_node_in_group("player_%d" % peer_id)
	if shooter == null:
		return
	if not server_health.has(peer_id):
		server_health[peer_id] = MAX_HEALTH

	var camera := shooter.get_node_or_null("Head/Camera3D") as Camera3D
	if camera == null:
		return
	var origin := camera.global_position
	var direction := -camera.global_transform.basis.z.normalized()
	if not origin.is_finite() or not direction.is_finite() or direction.length_squared() < 0.9 or origin.distance_to(shooter.global_position) > 2.2:
		return
	if requested_direction != Vector3.ZERO:
		if not requested_direction.is_finite() or requested_direction.length_squared() < 0.9 or requested_direction.length_squared() > 1.1:
			_sync_ammo(peer_id)
			return
		requested_direction = requested_direction.normalized()
		if requested_direction.dot(direction) < cos(deg_to_rad(15.0)):
			_sync_ammo(peer_id)
			return
		direction = requested_direction

	if shooter.is_dead:
		return
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 110.0)
	query.collision_mask = 1 | 2
	query.collide_with_areas = true
	var excluded: Array[RID] = [shooter.get_rid(), shooter.get_node("BodyHitbox").get_rid(), shooter.get_node("HeadHitbox").get_rid()]
	for dummy in get_tree().get_nodes_in_group("targets"):
		if dummy is CollisionObject3D:
			excluded.append(dummy.get_rid())
	query.exclude = excluded
	var hit: Dictionary = shooter.get_world_3d().direct_space_state.intersect_ray(query)

	var fire_rate: float = 850.0 if loadouts.get(peer_id,{}).get("slot",0)==1 else shooter.rifle.fire_rate_rpm
	ammo.mag = int(ammo.mag) - 1
	server_ammo[peer_id] = ammo
	shot_cooldowns[peer_id] = now + 60.0 / maxf(1.0, fire_rate)
	if shooter.local_control:
		shooter.rifle.play_fire_feedback()
	replicate_weapon_fire.rpc(peer_id)

	if not hit.is_empty():
		var collider: Object = hit.collider
		if collider is Area3D:
			var hitbox := collider as Area3D
			var target = hitbox.get_parent()
			if target != null and target.has_method("apply_damage"):
				var hit_zone := "head" if hitbox.name == "HeadHitbox" else "body"
				var damage := HEADSHOT_DAMAGE if hit_zone == "head" else BODY_DAMAGE
				if selected_map == COOP and target.is_in_group("infected"):
					var remaining:int = target.apply_damage(damage,hit_zone,origin)
					_notify_confirmed_damage(-1,hit.position,damage,hit_zone)
					_notify_shooter_hit(peer_id,-2 if remaining==0 else -1,hit_zone)
				elif target.is_in_group("targets"):
					var was_active: bool = target.active
					target.apply_damage(damage, hit_zone)
					if was_active:
						_notify_confirmed_damage(-1, hit.position, damage, hit_zone)
					_notify_shooter_hit(peer_id, -1, hit_zone)
				else:
					var target_peer_id := int(target.peer_identifier)
					var protected := now < float(spawn_protection_until.get(target_peer_id, 0.0))
					if selected_map != COOP and target_peer_id != peer_id and player_ids.has(target_peer_id) and teams_can_damage(int(player_teams.get(peer_id, -1)), int(player_teams.get(target_peer_id, -2)), protected, target.is_dead):
						var new_health: int = target.apply_damage(damage, hit_zone)
						server_health[target_peer_id] = new_health
						replicate_player_health.rpc(target_peer_id, new_health, peer_id)
						_notify_confirmed_damage(target_peer_id, hit.position, damage, hit_zone)
						_notify_shooter_hit(peer_id, target_peer_id, hit_zone)
						if new_health <= 0:
							_handle_player_elimination(peer_id, target_peer_id, hit_zone)
		elif collider is StaticBody3D and not (collider as Node).is_in_group("targets"):
			# Impact coordinates are produced only by the authoritative server raycast.
			# Each peer creates its own short-lived local decal from this confirmed event.
			var surface_type := ImpactEffects.classify_surface(collider)
			replicate_environment_impact.rpc(hit.position, hit.normal, surface_type)

	_sync_ammo(peer_id)

func _notify_confirmed_damage(target_peer_id: int, target_position: Vector3, damage: int, hit_zone: String) -> void:
	if networked and multiplayer.is_server():
		confirmed_damage_number.rpc(target_peer_id, target_position, damage, hit_zone)
	else:
		get_tree().call_group("hud", "show_damage_number", target_position, damage, hit_zone == "head")

@rpc("authority", "call_local", "reliable")
func confirmed_damage_number(target_peer_id: int, target_position: Vector3, damage: int, hit_zone: String) -> void:
	if dedicated: return
	ImpactEffects.spawn_player_hit(target_position, hit_zone == "head")
	get_tree().call_group("hud", "show_damage_number", target_position, damage, hit_zone == "head")

@rpc("authority", "call_local", "reliable")
func replicate_environment_impact(position: Vector3, normal: Vector3, surface_type: String) -> void:
	if not position.is_finite() or not normal.is_finite() or surface_type not in ["concrete", "metal"]:
		return
	if normal.length_squared() < 0.5 or normal.length_squared() > 1.5:
		return
	if dedicated: return
	ImpactEffects.spawn_environment_hit(position, normal.normalized(), surface_type)

func _notify_shooter_hit(shooter_peer_id: int, target_id: int, hit_zone: String) -> void:
	if shooter_peer_id == 1:
		get_tree().call_group("hud", "show_server_confirmed_hit", target_id, hit_zone)
	else:
		shot_confirmed.rpc_id(shooter_peer_id, target_id, hit_zone)

func _sync_ammo(peer_id: int, reload_completed: bool = false) -> void:
	var ammo: Dictionary = server_ammo.get(peer_id, {"mag":MAGAZINE_CAPACITY,"reserve":STARTING_RESERVE})
	if selected_map==COOP and peer_id!=1:
		update_ammo.rpc_id(peer_id,peer_id,int(ammo.mag),int(ammo.reserve),reload_completed)
	else:
		rpc("update_ammo", peer_id, int(ammo.mag), int(ammo.reserve), reload_completed)

func _server_reload(peer_id: int) -> void:
	if not multiplayer.is_server() or not peer_id in player_ids:
		return
	var player := get_tree().get_first_node_in_group("player_%d" % peer_id)
	if player == null or player.is_dead or match_finished:
		return
	var ammo: Dictionary = server_ammo.get(peer_id, {"mag":MAGAZINE_CAPACITY,"reserve":STARTING_RESERVE})
	if int(ammo.mag) >= MAGAZINE_CAPACITY or int(ammo.reserve) <= 0 or reload_tokens.has(peer_id):
		return
	var token := Time.get_ticks_msec()
	reload_tokens[peer_id] = token
	await get_tree().create_timer(RELOAD_DURATION).timeout
	if not server_ammo.has(peer_id) or reload_tokens.get(peer_id) != token:
		return
	var amount := mini(MAGAZINE_CAPACITY - int(ammo.mag), int(ammo.reserve))
	ammo.mag = int(ammo.mag) + amount
	ammo.reserve = int(ammo.reserve) - amount
	server_ammo[peer_id] = ammo
	reload_tokens.erase(peer_id)
	_sync_ammo(peer_id, true)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func submit_movement(input_sequence: int, movement: Vector2, yaw: float, pitch: float, jumping: bool, sprinting: bool, stance_request: int) -> void:
	if multiplayer.is_server():
		_on_client_input(multiplayer.get_remote_sender_id(), input_sequence, movement, yaw, pitch, jumping, sprinting, stance_request)

@rpc("any_peer", "call_remote", "reliable")
func request_fire(shot_direction: Vector3) -> void:
	if multiplayer.is_server():
		process_authoritative_fire(multiplayer.get_remote_sender_id(), shot_direction)

@rpc("authority", "call_local", "reliable")
func update_ammo(peer_id: int, magazine: int, reserve: int, reload_completed: bool) -> void:
	if multiplayer.get_unique_id() != peer_id:
		return
	var player := get_tree().get_first_node_in_group("player")
	if player:
		player.rifle.set_network_ammo(magazine, reserve)
		if reload_completed:
			player.rifle.finish_network_reload()

@rpc("authority", "call_remote", "unreliable")
func replicate_weapon_fire(peer_id: int) -> void:
	var shooter := get_tree().get_first_node_in_group("player_%d" % peer_id)
	if shooter and not shooter.local_control:
		shooter.show_remote_weapon_fire()

@rpc("authority", "call_local", "reliable")
func replicate_player_health(peer_id: int, health_value: int, attacker_peer_id: int) -> void:
	var target := get_tree().get_first_node_in_group("player_%d" % peer_id)
	if target and target.has_method("set_authoritative_health"):
		target.set_authoritative_health(health_value)
	if attacker_peer_id!=-2 and peer_id == multiplayer.get_unique_id():
		get_tree().call_group("hud", "damage_received", attacker_peer_id)

func _handle_player_elimination(killer_id: int, victim_id: int, hit_zone: String) -> void:
	if not multiplayer.is_server() or _death_awarded.has(victim_id) or match_finished:
		return
	_death_awarded[victim_id] = true
	reload_tokens.erase(victim_id)
	var victim := get_tree().get_first_node_in_group("player_%d" % victim_id)
	if victim == null:
		return
	if selected_map == COOP:
		replicate_death.rpc(victim_id,killer_id,respawn_delay_seconds)
		_respawn_after_delay(victim_id)
		return
	_drop_weapon(victim_id, victim.global_position)
	player_deaths[victim_id] = int(player_deaths.get(victim_id, 0)) + 1
	var awarded: bool = killer_id != victim_id and player_ids.has(killer_id) and int(player_teams.get(killer_id, -1)) != int(player_teams.get(victim_id, -2))
	if awarded:
		player_kills[killer_id] = int(player_kills.get(killer_id, 0)) + 1
		var team := int(player_teams.get(killer_id, 0))
		team_scores[team] = int(team_scores[team]) + 1
		match_finished = has_team_won(int(team_scores[team]), kills_to_win)
	var killer_name := "Environment" if killer_id < 0 else "P%d" % killer_id
	replicate_kill_feed.rpc(killer_name, "P%d" % victim_id, "Rifle", hit_zone == "head")
	replicate_death.rpc(victim_id, killer_id, respawn_delay_seconds)
	replicate_match_state.rpc(_make_match_state())
	if not match_finished:
		_respawn_after_delay(victim_id)

func _respawn_after_delay(peer_id: int) -> void:
	await get_tree().create_timer(respawn_delay_seconds).timeout
	if not multiplayer.is_server() or match_finished or not player_ids.has(peer_id):
		return
	_death_awarded.erase(peer_id)
	var player := get_tree().get_first_node_in_group("player_%d" % peer_id)
	if player == null:
		return
	spawn_slots.erase(peer_id)
	var position := get_spawn_position(peer_id)
	server_health[peer_id] = MAX_HEALTH
	server_ammo[peer_id] = {"mag": MAGAZINE_CAPACITY, "reserve": STARTING_RESERVE}
	spawn_protection_until[peer_id] = Time.get_ticks_msec() / 1000.0 + spawn_protection_seconds
	replicate_player_respawn.rpc(peer_id, position, MAGAZINE_CAPACITY, STARTING_RESERVE)
	replicate_match_state.rpc(_make_match_state())

func _drop_weapon(peer_id: int, position: Vector3) -> void:
	var ammo: Dictionary = server_ammo.get(peer_id, {"mag": 0, "reserve": 0})
	if int(ammo.mag) <= 0 and int(ammo.reserve) <= 0:
		return
	_create_weapon_drop(peer_id, position, int(ammo.mag), int(ammo.reserve))
	server_ammo[peer_id] = {"mag": 0, "reserve": 0}

func _create_weapon_drop(owner_id: int, position: Vector3, magazine: int, reserve: int) -> void:
	if magazine <= 0 and reserve <= 0:
		return
	var drop_id := _next_drop_id
	_next_drop_id += 1
	var drop_data := {"owner": owner_id, "position": position, "mag": magazine, "reserve": reserve}
	dropped_weapons[drop_id] = drop_data
	replicate_weapon_pickup_created.rpc(drop_id, owner_id, position, magazine, reserve)
	_expire_weapon_drop(drop_id)

func _expire_weapon_drop(drop_id: int) -> void:
	await get_tree().create_timer(dropped_weapon_lifetime).timeout
	if dropped_weapons.has(drop_id):
		dropped_weapons.erase(drop_id)
		replicate_weapon_pickup_removed.rpc(drop_id)

@rpc("any_peer", "call_remote", "reliable")
func request_weapon_pickup(drop_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	_try_weapon_pickup(peer_id, drop_id)

func request_pickup_for_local(drop_id: int) -> void:
	if not networked:
		return
	if multiplayer.is_server():
		_try_weapon_pickup(multiplayer.get_unique_id(), drop_id)
	else:
		request_weapon_pickup.rpc_id(1, drop_id)

func request_nearest_pickup_for_local() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var nearest_id := -1
	var nearest_distance := 3.0
	for drop_id in dropped_weapons:
		var drop: Dictionary = dropped_weapons[drop_id]
		if int(drop.get("owner", -1)) == player.peer_identifier:
			continue
		var drop_position: Vector3 = drop.get("position", Vector3.ZERO)
		var distance: float = player.global_position.distance_to(drop_position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_id = int(drop_id)
	if nearest_id >= 0:
		request_pickup_for_local(nearest_id)

func _try_weapon_pickup(peer_id: int, drop_id: int) -> void:
	if not player_ids.has(peer_id) or not dropped_weapons.has(drop_id) or reload_tokens.has(peer_id) or match_finished:
		return
	var player := get_tree().get_first_node_in_group("player_%d" % peer_id)
	var drop: Dictionary = dropped_weapons[drop_id]
	if player == null or player.is_dead or int(drop.owner) == peer_id or int(player_teams.get(peer_id, -1)) == int(player_teams.get(int(drop.owner), -2)) or player.global_position.distance_to(drop.position) > 3.0:
		return
	var held: Dictionary = server_ammo.get(peer_id, {"mag": 0, "reserve": 0})
	# Atomically exchange the current rifle for the pickup; both ammunition
	# stacks remain represented by exactly one inventory or world drop.
	_create_weapon_drop(peer_id, player.global_position, int(held.mag), int(held.reserve))
	server_ammo[peer_id] = {"mag": int(drop.mag), "reserve": int(drop.reserve)}
	dropped_weapons.erase(drop_id)
	replicate_weapon_pickup_removed.rpc(drop_id)
	_sync_ammo(peer_id)

@rpc("authority", "call_local", "reliable")
func replicate_weapon_pickup_created(drop_id: int, owner_id: int, position: Vector3, magazine: int, reserve: int) -> void:
	dropped_weapons[drop_id] = {"owner": owner_id, "position": position, "mag": magazine, "reserve": reserve}
	get_tree().call_group("game_root", "spawn_weapon_pickup", drop_id, owner_id, position, magazine, reserve)

@rpc("authority", "call_local", "reliable")
func replicate_weapon_pickup_removed(drop_id: int) -> void:
	dropped_weapons.erase(drop_id)
	get_tree().call_group("game_root", "remove_weapon_pickup", drop_id)

@rpc("authority", "call_local", "reliable")
func replicate_death(victim_id: int, killer_id: int, countdown: float) -> void:
	var victim := get_tree().get_first_node_in_group("player_%d" % victim_id)
	if victim and victim.has_method("set_dead_state"):
		victim.set_dead_state()
	get_tree().call_group("hud", "show_respawn_countdown", victim_id, killer_id, countdown)

@rpc("authority", "call_local", "reliable")
func replicate_player_respawn(peer_id: int, position: Vector3, magazine: int, reserve: int) -> void:
	var player := get_tree().get_first_node_in_group("player_%d" % peer_id)
	if player and player.has_method("respawn_at"):
		player.respawn_at(position, magazine, reserve)

@rpc("authority", "call_local", "reliable")
func replicate_kill_feed(killer: String, victim: String, weapon: String, headshot: bool) -> void:
	get_tree().call_group("hud", "add_kill_feed_entry", killer, victim, weapon, headshot)

@rpc("authority", "call_local", "reliable")
func replicate_match_state(state: Dictionary) -> void:
	player_teams = state.get("teams", {}).duplicate()
	player_kills = state.get("kills", {}).duplicate()
	player_deaths = state.get("deaths", {}).duplicate()
	team_scores = state.get("scores", [0, 0]).duplicate()
	match_finished = bool(state.get("finished", false))
	get_tree().call_group("game_root", "refresh_team_counts")
	get_tree().call_group("hud", "refresh_tdm_state")
	if match_finished:
		get_tree().call_group("hud", "show_match_result", int(team_scores[0]), int(team_scores[1]))

@rpc("any_peer", "call_remote", "reliable")
func request_rematch() -> void:
	if not multiplayer.is_server() or not match_finished:
		return
	var requester := multiplayer.get_remote_sender_id()
	if not player_ids.has(requester):
		return
	_apply_rematch()
	replicate_rematch.rpc()

func request_rematch_local() -> void:
	if not match_finished:
		return
	if multiplayer.is_server():
		_apply_rematch()
		replicate_rematch.rpc()
	else:
		request_rematch.rpc_id(1)

func _apply_rematch() -> void:
	team_scores = [0, 0]
	match_finished = false
	player_kills.clear()
	player_deaths.clear()
	_death_awarded.clear()
	for drop_id in dropped_weapons.keys():
		replicate_weapon_pickup_removed.rpc(int(drop_id))
	dropped_weapons.clear()
	for peer_id in player_ids:
		player_kills[peer_id] = 0
		player_deaths[peer_id] = 0
		server_health[peer_id] = MAX_HEALTH
		server_ammo[peer_id] = {"mag": MAGAZINE_CAPACITY, "reserve": STARTING_RESERVE}
		spawn_slots.erase(peer_id)
		var position := get_spawn_position(peer_id)
		spawn_protection_until[peer_id] = Time.get_ticks_msec() / 1000.0 + spawn_protection_seconds
		replicate_player_respawn.rpc(peer_id, position, MAGAZINE_CAPACITY, STARTING_RESERVE)
	replicate_match_state.rpc(_make_match_state())
	get_tree().call_group("hud", "clear_death_notice")

@rpc("authority", "call_local", "reliable")
func replicate_rematch() -> void:
	if multiplayer.is_server():
		return
	team_scores = [0, 0]
	match_finished = false
	player_kills.clear()
	player_deaths.clear()
	for peer_id in player_ids:
		player_kills[peer_id] = 0
		player_deaths[peer_id] = 0
	get_tree().call_group("hud", "clear_death_notice")
	get_tree().call_group("hud", "refresh_tdm_state")

@rpc("authority", "call_remote", "unreliable")
func shot_confirmed(target_id: int, hit_zone: String) -> void:
	get_tree().call_group("hud", "show_server_confirmed_hit", target_id, hit_zone)

@rpc("authority", "call_remote", "unreliable")
func replicate_player_state(peer_id: int, position: Vector3, velocity: Vector3, yaw: float, pitch: float, input_ack: int, state_sequence: int, stance: int, slide_remaining: float, slide_direction: Vector3, slide_latched: bool) -> void:
	_snapshot_received_count += 1
	get_tree().call_group("game_root", "set_peer_state", peer_id, position, velocity, yaw, pitch, input_ack, state_sequence, stance, slide_remaining, slide_direction, slide_latched)

@rpc("any_peer", "call_remote", "reliable")
func ping_request(nonce: int) -> void:
	if multiplayer.is_server():
		ping_response.rpc_id(multiplayer.get_remote_sender_id(), nonce)

@rpc("authority", "call_remote", "reliable")
func ping_response(nonce: int) -> void:
	if _pending_pings.has(nonce):
		rtt_msec = float(Time.get_ticks_usec() - int(_pending_pings[nonce])) / 1000.0
		_pending_pings.erase(nonce)

@rpc("any_peer", "call_remote", "reliable")
func request_reload() -> void:
	if multiplayer.is_server():
		_server_reload(multiplayer.get_remote_sender_id())

func _set_status(message: String) -> void:
	status = message
	print("[Network] ", message)
	status_changed.emit(message)

func set_team_preference(team: int) -> void:
	team_preference = clampi(team, -1, 1)

func _choose_team(preferred: int = -1) -> int:
	if selected_map == COOP:
		return 0
	var counts := [0, 0]
	for team_value in player_teams.values():
		if int(team_value) in [0, 1]:
			counts[int(team_value)] += 1
	return choose_balanced_team(preferred, counts[0], counts[1], player_ids.size())

static func choose_balanced_team(preferred: int, blue_count: int, red_count: int, tie_breaker: int = 0) -> int:
	if preferred in [0, 1] and (preferred == 0 and blue_count <= red_count or preferred == 1 and red_count <= blue_count):
		return preferred
	if blue_count < red_count:
		return 0
	if red_count < blue_count:
		return 1
	return posmod(tie_breaker, 2)

static func teams_can_damage(attacker_team: int, victim_team: int, victim_is_protected: bool, victim_is_dead: bool) -> bool:
	return not victim_is_protected and not victim_is_dead and (FRIENDLY_FIRE_ENABLED or attacker_team != victim_team)

static func has_team_won(score: int, target_score: int = 5) -> bool:
	return score >= target_score

func _reset_match_state() -> void:
	player_kills.clear()
	player_deaths.clear()
	dropped_weapons.clear()
	spawn_protection_until.clear()
	_death_awarded.clear()
	team_scores = [0, 0]
	match_finished = false
	_next_drop_id = 1
	replicate_match_state.rpc(_make_match_state())

func _make_match_state() -> Dictionary:
	return {"teams": player_teams.duplicate(), "kills": player_kills.duplicate(), "deaths": player_deaths.duplicate(), "scores": team_scores.duplicate(), "finished": match_finished}

func zombie_strike(victim:CharacterBody3D, amount:int) -> void:
	if not multiplayer.is_server() or selected_map!=COOP:
		return
	var id:int = victim.peer_identifier
	if not player_ids.has(id) or victim.is_dead or Time.get_ticks_msec()/1000.0 < spawn_protection_until.get(id,0.0):
		return
	var hp:int = victim.apply_damage(amount)
	server_health[id] = hp
	replicate_player_health.rpc(id,hp,-1)
	if hp==0:
		_handle_player_elimination(-1,id,"body")

# The rack is available once per survivor. Only the server exchanges magazines.
@rpc("any_peer","call_remote","reliable")
func select_weapon(next:int) -> void:
	if not multiplayer.is_server() or selected_map!=COOP: return
	var id := multiplayer.get_remote_sender_id()
	if not player_ids.has(id): return
	var pawn = get_tree().get_first_node_in_group("player_%d"%id)
	if not pawn or pawn.is_dead or reload_tokens.has(id) or next not in [0,1]:
		slot_result.rpc_id(id,-1,Vector2i.ZERO)
		return
	if not loadouts.has(id):
		var rack := preload("res://scripts/environment/offline_slots.gd").RACK
		var ray := PhysicsRayQueryParameters3D.create(pawn.global_position+Vector3.UP,rack,1)
		if next!=1 or pawn.global_position.distance_to(rack)>2.6 or not pawn.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			slot_result.rpc_id(id,-1,Vector2i.ZERO)
			return
		loadouts[id] = {"slot":0,"stored":{"mag":30,"reserve":90}}
	var state:Dictionary = loadouts[id]
	if state.slot!=next:
		var old:Dictionary = server_ammo[id]
		server_ammo[id] = state.stored
		state.stored = old
		state.slot = next
	var active:Dictionary = server_ammo[id]
	slot_result.rpc_id(id,next,Vector2i(active.mag,active.reserve))

@rpc("authority","call_remote","reliable")
func slot_result(next:int, ammo:Vector2i) -> void:
	var pawn = get_tree().get_first_node_in_group("player")
	if pawn and pawn.has_node("Loadout"):
		pawn.get_node("Loadout").accept_slot(next,ammo)

extends Node3D
const Survival = preload("res://scripts/ui/survival_style.gd")

const ArenaScenePath := "res://scenes/arena/arena.tscn"
const PlayerScene = preload("res://scenes/player/player.tscn")
const TargetScene = preload("res://scenes/targets/target_dummy.tscn")
const WeaponPickupScene = preload("res://scenes/weapons/weapon_pickup.tscn")

var players: Dictionary = {}
var menu_layer: CanvasLayer
var status_label: Label
var menu_panel: PanelContainer
var detected_server_address := ""
var is_web_export := false
var diagnostics_label: Label
var _diagnostics_clock := 0.0
var map_container: Node3D
var active_map: Node3D
var offline_map := OptionButton.new()
var active_map_id := ""
var weapon_pickups: Dictionary = {}

func _ready() -> void:
    add_to_group("game_root")
    map_container = Node3D.new()
    map_container.name = "MapContainer"
    add_child(map_container)
    set_active_map(NetworkManager.selected_map if NetworkManager.dedicated else "warehouse")
    NetworkManager.status_changed.connect(_on_network_status)
    for peer_id in NetworkManager.player_ids:
        spawn_network_player(peer_id, NetworkManager.get_spawn_position(peer_id), true, int(NetworkManager.player_teams.get(peer_id, 0)))
    if NetworkManager.dedicated:
        offline_map.free()
        return
    if OS.is_debug_build():
        _build_diagnostics()
    is_web_export = OS.has_feature("web")
    _build_menu()
    if is_web_export and ClassDB.class_exists("JavaScriptBridge"):
        var invite = JavaScriptBridge.eval("new URLSearchParams(location.search).get('room') || new URLSearchParams(location.search).get('mode')")
        if invite in ["wifi","internet","coop"]:
            # WebGL startup can stall the browser before the socket is polled.
            status_label.text = "Preparing Halo Arena..."
            for frame in 4:
                await get_tree().process_frame
            if not NetworkManager.networked:
                retry_invite = true
                _join_room("internet" if invite=="internet" else "wifi")
    if NetworkManager.networked and not NetworkManager.hosting:
        _on_network_status(NetworkManager.status)

func _build_diagnostics() -> void:
    var layer := CanvasLayer.new()
    layer.layer = 30
    add_child(layer)
    diagnostics_label = Label.new()
    diagnostics_label.position = Vector2(12, 12)
    diagnostics_label.add_theme_color_override("font_color", Color(0.8, 1.0, 0.82))
    diagnostics_label.add_theme_color_override("font_shadow_color", Color.BLACK)
    diagnostics_label.add_theme_constant_override("shadow_offset_x", 1)
    diagnostics_label.add_theme_constant_override("shadow_offset_y", 1)
    diagnostics_label.visible = false
    layer.add_child(diagnostics_label)

func _input(event: InputEvent) -> void:
    if diagnostics_label and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
        diagnostics_label.visible = not diagnostics_label.visible
        get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
    if not is_instance_valid(diagnostics_label) or not diagnostics_label.visible:
        return
    _diagnostics_clock += delta
    if _diagnostics_clock < 0.25:
        return
    _diagnostics_clock = 0.0
    var depth := 0
    var underruns := 0
    var remote_count := 0
    for player in players.values():
        if is_instance_valid(player) and not player.local_control:
            remote_count += 1
            depth = maxi(depth, player._remote_snapshots.size())
            underruns += player._snapshot_underruns
    var fps := float(Engine.get_frames_per_second())
    var frame_ms := 1000.0 / maxf(1.0, fps)
    var physics_ms := float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
    diagnostics_label.text = "FPS %d  Frame %.1f ms  Physics %.2f ms\nRTT %.1f ms  Players %d  Remotes %d\nIntent tx %.1f/s  Snapshot rx %.1f/s\nInterp depth %d  Underruns %d" % [int(fps), frame_ms, physics_ms, NetworkManager.rtt_msec, NetworkManager.player_ids.size(), remote_count, NetworkManager.movement_send_rate, NetworkManager.snapshot_receive_rate, depth, underruns]

func _add_targets() -> void:
    var positions := [Vector3(-18,0,-18),Vector3(0,0,-22),Vector3(18,0,-18),Vector3(-20,0,2),Vector3(20,0,2),Vector3(-8,0,-8),Vector3(8,0,-8)]
    for index in positions.size():
        var target = TargetScene.instantiate()
        target.name = "Target_%02d" % index
        target.position = positions[index]
        target.network_target_index = index
        add_child(target)

var retry_invite := false
var lobby_camera:Camera3D
var rooms:Array[Button] = []
const PUBLIC_HOST := "warehouse-production-e071aa8d.up.railway.app"
const WIFI_HOST := "192.168.1.4"

func _lobby_view() -> void:
    lobby_camera = Camera3D.new()
    active_map.add_child(lobby_camera)
    lobby_camera.position = Vector3(-28,2.0,6.0)
    lobby_camera.look_at(Vector3(-10,1.7,0))
    lobby_camera.current = true

func _build_menu() -> void:
    _lobby_view()
    offline_map.add_item("Village")
    offline_map.add_item("Halo Arena")
    offline_map.hide()
    menu_layer = CanvasLayer.new()
    menu_layer.layer = 20
    add_child(menu_layer)
    menu_layer.add_child(offline_map)
    var shade := ColorRect.new()
    shade.color = Color("#08111ab5")
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    menu_layer.add_child(shade)
    var center := CenterContainer.new()
    center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    menu_layer.add_child(center)
    menu_panel = PanelContainer.new()
    var box := Survival.panel(Survival.GOLD,Color("#101a22f5"))
    box.set_content_margin_all(24)
    menu_panel.add_theme_stylebox_override("panel",box)
    center.add_child(menu_panel)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation",12)
    menu_panel.add_child(column)
    _caption(column,"ZOMBIE SURVIVAL     /     CO-OP",14,Survival.GOLD)
    _caption(column,"HALO ARENA",40,Color.WHITE)
    var solo := Button.new()
    solo.text = "Local Offline Play"
    solo.custom_minimum_size = Vector2(310,54)
    solo.add_theme_font_size_override("font_size",19)
    Survival.button(solo)
    solo.pressed.connect(_play_solo)
    column.add_child(solo)
    rooms.append(solo)
    for key in ["wifi","internet"]:
        var button := Button.new()
        button.text = "Local Wi-Fi" if key=="wifi" else "Internet"
        button.custom_minimum_size = Vector2(310,54)
        button.add_theme_font_size_override("font_size",19)
        Survival.button(button)
        button.pressed.connect(_join_room.bind(key))
        column.add_child(button)
        rooms.append(button)
    status_label = _caption(column,"Solo or co-op   /   Up to 8 online",14,Color("#bed1cf"))
    status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    rooms[0].grab_focus()

func _caption(column:Control, title:String, size:int, color:Color) -> Label:
    var label := Label.new()
    label.text = title
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.add_theme_font_size_override("font_size",size)
    label.add_theme_color_override("font_color",color)
    column.add_child(label)
    return label

func _join_room(key:String) -> void:
    if NetworkManager.networked or not players.is_empty(): return
    var browser := is_web_export and ClassDB.class_exists("JavaScriptBridge")
    var secure := browser and bool(JavaScriptBridge.eval("location.protocol === 'https:'"))
    var host := WIFI_HOST
    var port := NetworkManager.LAN_PORT
    if key=="internet":
        host = PUBLIC_HOST
        if host.is_empty():
            status_label.text = "Internet room is awaiting deployment."
            return
        host = "wss://"+host+"/coop"
        port = NetworkManager.INTERNET_PORT
    elif secure:
        # HTTPS cannot connect to a plaintext LAN WebSocket.
        JavaScriptBridge.eval("location.href="+JSON.stringify("http://"+WIFI_HOST+":8081/?room=wifi"))
        return
    elif browser:
        host = str(JavaScriptBridge.eval("location.hostname"))
    NetworkManager.room = key
    NetworkManager.join_game(host,port,true)

func _play_solo() -> void:
    if NetworkManager.networked or not players.is_empty():
        return
    offline_map.select(1)
    _play_offline()

func _play_offline() -> void:
    NetworkManager.disconnect_from_game()
    _clear_game_huds()
    var village := offline_map.selected == 0
    if not set_active_map("forgotten" if village else "warehouse"):
        return
    spawn_network_player(1, Vector3(0,0.1,28) if village else Vector3(-23, 0.19, 0), false, 0)
    var slots = preload("res://scripts/environment/offline_slots.gd").new()
    slots.name = "Loadout"
    players[1].add_child(slots)
    players[1].add_child(preload("res://scripts/environment/offline_swarm.gd").new())
    _hide_menu()

func _disconnect_game() -> void:
    return_to_main_menu()

func return_to_main_menu() -> void:
    NetworkManager.disconnect_from_game()
    clear_network_players()
    if active_map_id == "coop": set_active_map("warehouse")
    _clear_game_huds()
    _show_menu()

func _clear_game_huds() -> void:
    for existing_hud in get_tree().get_nodes_in_group("hud"):
        if is_instance_valid(existing_hud):
            var parent := existing_hud.get_parent()
            if parent:
                parent.remove_child(existing_hud)
            existing_hud.queue_free()

func toggle_fullscreen() -> void:
    var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
    DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN)

func _on_network_status(message: String) -> void:
    if not is_instance_valid(status_label):
        return
    status_label.text = message
    if message.begins_with("Spawned as peer"):
        retry_invite = false
        _hide_menu()
    elif message=="Connection failed" and retry_invite:
        retry_invite = false
        status_label.text = "Retrying connection..."
        await get_tree().create_timer(1.0).timeout
        if not NetworkManager.networked and menu_layer.visible:
            _join_room(NetworkManager.room)
    elif message == "Connection failed" or message == "Server disconnected" or message.begins_with("Incompatible") or message.begins_with("Server is full") or message.begins_with("Server compatibility check timed out"):
        _clear_game_huds()
        if active_map_id == "coop": set_active_map("warehouse")
        _show_menu()

func get_active_map() -> Node3D:
    return active_map

func set_active_map(_map_id: String) -> bool:
    if active_map_id == _map_id and is_instance_valid(active_map) and _map_id=="training_ground":
        return true
    if not players.is_empty():
        return false
    for target in get_tree().get_nodes_in_group("targets"):
        target.queue_free()
    for child in map_container.get_children():
        map_container.remove_child(child)
        child.queue_free()
    if not NetworkManager.dedicated:
        get_viewport().mesh_lod_threshold = 3.0 if _map_id!="training_ground" else 1.0
    if _map_id == "forgotten":
        active_map = preload("res://scripts/environment/forgotten.gd").new()
        map_container.add_child(active_map)
        for light in active_map.find_children("*","DirectionalLight3D",true,false):
            light.shadow_enabled = false
        active_map_id = _map_id
        return true
    if _map_id in ["warehouse","coop"]:
        active_map = preload("res://scripts/environment/halo_arena.gd").new()
        active_map.name = "HaloArena"
        map_container.add_child(active_map)
        for light in active_map.find_children("*","DirectionalLight3D",true,false):
            light.shadow_enabled = false
        active_map_id = _map_id
        if _map_id == "coop":
            var director = preload("res://scripts/environment/coop_swarm.gd").new()
            director.name = "Survival"
            active_map.add_child(director)
        return true
    var scene: PackedScene = load(ArenaScenePath)
    active_map = scene.instantiate()
    active_map.name = "TrainingGround"
    map_container.add_child(active_map)
    active_map_id = "training_ground"
    NetworkManager.selected_map = "training_ground"
    _add_targets()
    return true

func refresh_team_counts() -> void:
    pass

func _hide_menu() -> void:
    if is_instance_valid(menu_layer):
        menu_layer.visible = false
    for existing_hud in get_tree().get_nodes_in_group("hud"):
        existing_hud.visible = true
    var touch_device := DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.get_name() in ["Android", "iOS"]
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if touch_device else Input.MOUSE_MODE_CAPTURED

func _show_menu() -> void:
    if not is_instance_valid(lobby_camera): _lobby_view()
    if not rooms.is_empty(): rooms[0].grab_focus()
    if is_instance_valid(menu_layer):
        menu_layer.visible = true
    for existing_hud in get_tree().get_nodes_in_group("hud"):
        existing_hud.visible = false
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func show_network_menu() -> void:
    if NetworkManager.networked:
        _show_menu()

func is_multiplayer_menu_open() -> bool:
    return is_instance_valid(menu_layer) and menu_layer.visible

func spawn_network_player(peer_id: int, spawn_position: Vector3, use_network: bool = true, team: int = 0) -> void:
    if players.has(peer_id) and is_instance_valid(players[peer_id]):
        return
    var player = PlayerScene.instantiate()
    player.name = "Player_%d" % peer_id
    player.configure_network(peer_id, use_network, team)
    player.position = spawn_position
    player.target_position = spawn_position
    var toward_arena_center := Vector3(-spawn_position.x, 0.0, -spawn_position.z)
    if toward_arena_center.length_squared() > 0.001:
        player.rotation.y = atan2(-toward_arena_center.x, -toward_arena_center.z)
        player.network_yaw = player.rotation.y
        player.target_yaw = player.rotation.y
    players[peer_id] = player
    add_child(player)
    if use_network and player.local_control and active_map_id=="coop":
        var slots = preload("res://scripts/environment/offline_slots.gd").new()
        slots.name = "Loadout"
        player.add_child(slots)
    if not player.local_control:
        _install_remote_character_visual(player, team)

func _install_remote_character_visual(player: CharacterBody3D, team: int) -> void:
    # Replace the legacy mannequin only on remote pawns. Local camera and weapon
    # presentation remain entirely under the player controller.
    var legacy_parts := ["Torso", "Armor", "Head", "Helmet", "Arm", "Leg", "RemoteRifle"]
    for child in player.get_children():
        if child is MeshInstance3D and child.name in legacy_parts:
            child.queue_free()
    var visual := Node3D.new()
    visual.name = "RemoteSoldierVisual"
    visual.set_script(preload("res://scripts/player/remote_soldier_visual.gd"))
    visual.configure(team)
    player.add_child(visual)

func spawn_weapon_pickup(drop_id: int, owner_id: int, drop_position: Vector3, magazine: int, reserve: int) -> void:
    if weapon_pickups.has(drop_id) and is_instance_valid(weapon_pickups[drop_id]):
        return
    var pickup := WeaponPickupScene.instantiate() as WeaponPickup
    pickup.name = "WeaponPickup_%d" % drop_id
    pickup.drop_id = drop_id
    pickup.owner_peer_id = owner_id
    pickup.magazine = magazine
    pickup.reserve_ammo = reserve
    pickup.position = drop_position + Vector3.UP * 0.18
    add_child(pickup)
    weapon_pickups[drop_id] = pickup

func remove_weapon_pickup(drop_id: int) -> void:
    if not weapon_pickups.has(drop_id):
        return
    var pickup: Node = weapon_pickups[drop_id]
    weapon_pickups.erase(drop_id)
    if is_instance_valid(pickup):
        pickup.queue_free()

func clear_weapon_pickups() -> void:
    for drop_id in weapon_pickups.keys():
        remove_weapon_pickup(int(drop_id))

func remove_network_player(peer_id: int) -> void:
    if not players.has(peer_id):
        return
    var player = players[peer_id]
    players.erase(peer_id)
    if is_instance_valid(player):
        player.queue_free()

func clear_network_players() -> void:
    for peer_id in players.keys():
        remove_network_player(peer_id)

func set_peer_input(peer_id: int, movement: Vector2, yaw: float, pitch: float, jumping: bool, sprinting: bool, input_sequence: int, stance_request: int) -> void:
    if players.has(peer_id) and is_instance_valid(players[peer_id]):
        players[peer_id].set_server_input(movement, yaw, pitch, jumping, sprinting, input_sequence, stance_request)

func set_peer_state(peer_id: int, position: Vector3, velocity: Vector3, yaw: float, pitch: float, input_ack: int, state_sequence: int, stance: int, slide_remaining: float, slide_direction: Vector3, slide_latched: bool) -> void:
    if players.has(peer_id) and is_instance_valid(players[peer_id]):
        players[peer_id].receive_authoritative_state(position, velocity, yaw, pitch, input_ack, state_sequence, stance, slide_remaining, slide_direction, slide_latched)


extends Node3D

const ArenaScenePath := "res://scenes/arena/arena.tscn"
const PlayerScene = preload("res://scenes/player/player.tscn")
const TargetScene = preload("res://scenes/targets/target_dummy.tscn")
const WeaponPickupScene = preload("res://scenes/weapons/weapon_pickup.tscn")

var players: Dictionary = {}
var menu_layer: CanvasLayer
var status_label: Label
var count_label: Label
var ip_field: LineEdit
var port_field: LineEdit
var menu_panel: PanelContainer
var detected_server_label: Label
var detected_server_address := ""
var is_web_export := false
var is_mobile_web := false
var diagnostics_label: Label
var _diagnostics_clock := 0.0
var map_container: Node3D
var active_map: Node3D
var active_map_id := ""
var weapon_pickups: Dictionary = {}
var team_choice_label: Label
var team_choice_buttons: Array[Button] = []

func _ready() -> void:
    add_to_group("game_root")
    map_container = Node3D.new()
    map_container.name = "MapContainer"
    add_child(map_container)
    set_active_map(NetworkManager.selected_map)
    NetworkManager.status_changed.connect(_on_network_status)
    NetworkManager.player_count_changed.connect(_on_player_count)
    for peer_id in NetworkManager.player_ids:
        spawn_network_player(peer_id, NetworkManager.get_spawn_position(peer_id), true, int(NetworkManager.player_teams.get(peer_id, 0)))
    if NetworkManager.dedicated:
        return
    if OS.is_debug_build():
        _build_diagnostics()
    is_web_export = OS.has_feature("web")
    is_mobile_web = OS.has_feature("web_android") or OS.has_feature("web_ios")
    if is_web_export:
        detected_server_address = _detect_browser_server_address()
    _build_menu()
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

func _build_menu() -> void:
    menu_layer = CanvasLayer.new()
    menu_layer.layer = 20
    add_child(menu_layer)
    var backdrop := ColorRect.new()
    backdrop.color = Color(0.035,0.055,0.065,0.94)
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
    menu_layer.add_child(backdrop)
    menu_panel = PanelContainer.new()
    menu_panel.custom_minimum_size = Vector2(500,620)
    menu_panel.set_anchors_preset(Control.PRESET_CENTER)
    menu_panel.position = Vector2(-250,-310)
    menu_layer.add_child(menu_panel)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation",12)
    menu_panel.add_child(column)
    var title := Label.new()
    title.text = "FPS ARENA  /  LAN MATCH"
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size",26)
    column.add_child(title)
    status_label = Label.new()
    status_label.text = NetworkManager.status
    status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    column.add_child(status_label)
    count_label = Label.new()
    count_label.text = "Players: 0 / %d" % NetworkManager.max_players
    count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    column.add_child(count_label)
    team_choice_label = Label.new()
    team_choice_label.text = "CHOOSE TEAM  •  BLUE 0 / RED 0"
    team_choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    column.add_child(team_choice_label)
    var team_choices := HBoxContainer.new()
    team_choices.add_theme_constant_override("separation", 8)
    column.add_child(team_choices)
    for choice in [["Auto Balance", -1], ["Blue Team", 0], ["Red Team", 1]]:
        var team_button := Button.new()
        team_button.text = choice[0]
        team_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        team_button.pressed.connect(_select_team.bind(int(choice[1])))
        team_choices.add_child(team_button)
        team_choice_buttons.append(team_button)
    var map_label := Label.new()
    map_label.text = "Training Ground"
    map_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    column.add_child(map_label)
    port_field = LineEdit.new()
    port_field.text = str(NetworkManager.DEFAULT_PORT)
    port_field.placeholder_text = "Port"
    port_field.max_length = 5
    column.add_child(port_field)
    port_field.visible = not is_mobile_web
    var host_button := Button.new()
    host_button.text = "Host Game"
    host_button.pressed.connect(_host_game)
    column.add_child(host_button)
    host_button.visible = not is_web_export
    ip_field = LineEdit.new()
    ip_field.text = detected_server_address if is_web_export else "127.0.0.1"
    ip_field.placeholder_text = "Detected server address" if is_mobile_web else "Server IP address"
    ip_field.editable = not is_mobile_web
    if is_mobile_web:
        ip_field.focus_mode = Control.FOCUS_NONE
    column.add_child(ip_field)
    detected_server_label = Label.new()
    detected_server_label.text = "Detected server: %s:%d" % [detected_server_address, NetworkManager.DEFAULT_PORT] if not detected_server_address.is_empty() else "Server address could not be detected."
    detected_server_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    detected_server_label.visible = is_web_export
    column.add_child(detected_server_label)
    var join_lan_button := Button.new()
    join_lan_button.text = "Join LAN Server  (%s:%d)" % [detected_server_address, NetworkManager.DEFAULT_PORT] if not detected_server_address.is_empty() else "Join LAN Server"
    join_lan_button.disabled = detected_server_address.is_empty()
    join_lan_button.pressed.connect(_join_detected_lan_server)
    join_lan_button.visible = is_web_export
    column.add_child(join_lan_button)
    var join_button := Button.new()
    join_button.text = "Join Game"
    join_button.pressed.connect(_join_game)
    column.add_child(join_button)
    join_button.visible = not is_mobile_web
    var disconnect_button := Button.new()
    disconnect_button.text = "Disconnect"
    disconnect_button.pressed.connect(_disconnect_game)
    column.add_child(disconnect_button)
    var offline_button := Button.new()
    offline_button.text = "Play Offline Test"
    offline_button.pressed.connect(_play_offline)
    column.add_child(offline_button)
    var help := Label.new()
    help.text = "WASD move  •  Mouse look  •  Space jump  •  Shift sprint"
    help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    column.add_child(help)

func _port() -> int:
    var value := port_field.text.to_int()
    return clampi(value if value > 0 else NetworkManager.DEFAULT_PORT, 1, 65535)

func _host_game() -> void:
    _clear_game_huds()
    if not set_active_map("training_ground"):
        return
    var result: Error = NetworkManager.host_game(_port(), "training_ground")
    if result == OK:
        _hide_menu()

func _join_game() -> void:
    NetworkManager.join_game(ip_field.text, _port())

func _join_detected_lan_server() -> void:
    if detected_server_address.is_empty():
        return
    NetworkManager.join_game(detected_server_address, NetworkManager.DEFAULT_PORT)

func _detect_browser_server_address() -> String:
    if not OS.has_feature("web"):
        return ""
    if not Engine.has_singleton("JavaScriptBridge"):
        return ""
    var js_result: Variant = JavaScriptBridge.eval("JSON.stringify({hostname: window.location.hostname, server: new URLSearchParams(window.location.search).get('server') || ''})")
    if typeof(js_result) != TYPE_STRING or String(js_result).is_empty():
        return ""
    var location_data: Variant = JSON.parse_string(String(js_result))
    if typeof(location_data) != TYPE_DICTIONARY:
        return ""
    var hostname := String(location_data.get("hostname", "")).strip_edges()
    var override := String(location_data.get("server", "")).strip_edges()
    if not override.is_empty():
        hostname = override
    hostname = hostname.trim_prefix("http://").trim_prefix("https://").trim_prefix("ws://").trim_prefix("wss://")
    if hostname.contains("/"):
        hostname = hostname.get_slice("/", 0)
    return hostname

func _play_offline() -> void:
    NetworkManager.disconnect_from_game()
    _clear_game_huds()
    if not set_active_map("training_ground"):
        return
    spawn_network_player(1, NetworkManager.get_spawn_position(1), false, 0)
    players[1].add_child(preload("res://scripts/environment/offline_slots.gd").new())
    _hide_menu()

func _disconnect_game() -> void:
    return_to_main_menu()

func return_to_main_menu() -> void:
    NetworkManager.disconnect_from_game()
    clear_network_players()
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
        _hide_menu()
    elif message == "Connection failed" or message == "Server disconnected" or message.begins_with("Incompatible") or message.begins_with("Server is full") or message.begins_with("Server compatibility check timed out"):
        _clear_game_huds()
        _show_menu()

func get_active_map() -> Node3D:
    return active_map

func set_active_map(_map_id: String) -> bool:
    if active_map_id == "training_ground" and is_instance_valid(active_map):
        return true
    if not players.is_empty():
        return false
    for target in get_tree().get_nodes_in_group("targets"):
        target.queue_free()
    for child in map_container.get_children():
        map_container.remove_child(child)
        child.queue_free()
    var scene: PackedScene = load(ArenaScenePath)
    active_map = scene.instantiate()
    active_map.name = "TrainingGround"
    map_container.add_child(active_map)
    active_map_id = "training_ground"
    NetworkManager.selected_map = "training_ground"
    _add_targets()
    return true

func _on_player_count(count: int) -> void:
    if is_instance_valid(count_label):
        count_label.text = "Players: %d / %d" % [count, NetworkManager.max_players]
    _refresh_team_choice_label()

func _select_team(team: int) -> void:
    NetworkManager.set_team_preference(team)
    _refresh_team_choice_label()

func _refresh_team_choice_label() -> void:
    if not is_instance_valid(team_choice_label):
        return
    var blue := 0
    var red := 0
    for team in NetworkManager.player_teams.values():
        if int(team) == 0:
            blue += 1
        elif int(team) == 1:
            red += 1
    var selected := "AUTO BALANCE" if NetworkManager.team_preference < 0 else "BLUE TEAM" if NetworkManager.team_preference == 0 else "RED TEAM"
    team_choice_label.text = "%s  •  BLUE %d / RED %d" % [selected, blue, red]

func refresh_team_counts() -> void:
    _refresh_team_choice_label()

func _hide_menu() -> void:
    if is_instance_valid(menu_layer):
        menu_layer.visible = false
    for existing_hud in get_tree().get_nodes_in_group("hud"):
        existing_hud.visible = true
    var touch_device := DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.get_name() in ["Android", "iOS"]
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if touch_device else Input.MOUSE_MODE_CAPTURED

func _show_menu() -> void:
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

func set_peer_input(peer_id: int, movement: Vector2, yaw: float, pitch: float, jumping: bool, sprinting: bool, input_sequence: int) -> void:
    if players.has(peer_id) and is_instance_valid(players[peer_id]):
        players[peer_id].set_server_input(movement, yaw, pitch, jumping, sprinting, input_sequence)

func set_peer_state(peer_id: int, position: Vector3, velocity: Vector3, yaw: float, pitch: float, input_ack: int, state_sequence: int) -> void:
    if players.has(peer_id) and is_instance_valid(players[peer_id]):
        players[peer_id].receive_authoritative_state(position, velocity, yaw, pitch, input_ack, state_sequence)


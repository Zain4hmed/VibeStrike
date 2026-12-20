extends CanvasLayer
const Survival = preload("res://scripts/ui/survival_style.gd")
var ammo:Label
var hp:Label
var fps:Label
var count:Label
var msg:Label
var eliminations=0
var timer=0.0
var current_magazine := 30
var current_reserve := 120
var is_reloading := false
var hit_marker: Label
var headshot_marker: Label
var damage_edges: Array[ColorRect] = []
var damage_edge_strengths: Array[float] = []
var damage_numbers: Array[Dictionary] = []
var damage_number_layer: Control
var pause_overlay: Control
var pause_root: VBoxContainer
var settings_root: VBoxContainer
var settings_message: Label
var controller_notice: Label
var _settings_config := ConfigFile.new()
var hit_marker_timer := 0.0
var damage_feedback_timer := 0.0
var tdm_score_label: RichTextLabel
var tdm_status_label: Label
var scoreboard_panel: PanelContainer
var scoreboard_label: RichTextLabel
var pickup_button: Button
var rematch_button: Button
var kill_feed_box: VBoxContainer
var _kill_feed_items: Array[Dictionary] = []
var _nearest_pickup_id := -1
func _ready():
    add_to_group("hud");var root=Control.new();root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);root.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(root)
    var ammo_backing := ColorRect.new();ammo_backing.name="AmmoReadabilityBacking";ammo_backing.color=Color(0.025,0.035,0.032,0.76);ammo_backing.mouse_filter=Control.MOUSE_FILTER_IGNORE;ammo_backing.anchor_left=1.0;ammo_backing.anchor_right=1.0;ammo_backing.anchor_top=1.0;ammo_backing.anchor_bottom=1.0;ammo_backing.offset_left=-222;ammo_backing.offset_right=-10;ammo_backing.offset_top=-80;ammo_backing.offset_bottom=-17;root.add_child(ammo_backing)
    ammo=_label(root,"30 / 120",Vector2(-110,-72),Vector2(220,48),Vector2(1,1),28,Color("#f0eee5"));ammo.z_index=2;hp=_label(root,"HEALTH 100",Vector2(24,-72),Vector2(220,40),Vector2(0,1),22,Color("#80d4b3"));fps=_label(root,"FPS 0",Vector2(-110,22),Vector2(100,28),Vector2(1,0),15,Color("#b8c4c2"));count=_label(root,"TARGETS 0",Vector2(24,22),Vector2(180,30),Vector2(0,0),18,Color("#e8c27a"))
    if NetworkManager.networked and NetworkManager.selected_map!="coop":
        _build_tdm_hud(root)
    var touch_device := DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios") or (OS.has_feature("web_macos") and DisplayServer.is_touchscreen_available())
    var instructions := "TOUCH STICK MOVE  •  DRAG TO AIM  •  FIRE / JUMP / RELOAD" if touch_device else "WASD MOVE  •  SHIFT SPRINT  •  SPACE JUMP  •  R RELOAD  •  ESC CURSOR"
    var hints = _label(root,instructions,Vector2(0,-32),Vector2(640,24),Vector2(.5,1),13,Color("#c0c7c2"))
    for a in [[Vector2(-1,-12),Vector2(2,7)],[Vector2(-1,5),Vector2(2,7)],[Vector2(-12,-1),Vector2(7,2)],[Vector2(5,-1),Vector2(7,2)]]:
        var r=ColorRect.new();r.position=a[0];r.size=a[1];r.color=Color("#eeeade");r.set_anchors_preset(Control.PRESET_CENTER);root.add_child(r)
    hit_marker=_label(root,"×",Vector2(-18,-22),Vector2(36,36),Vector2(.5,.5),30,Color("#fff8e7"));hit_marker.visible=false
    headshot_marker=_label(root,"HEADSHOT",Vector2(-64,24),Vector2(128,22),Vector2(.5,.5),13,Color("#ffd36a"));headshot_marker.visible=false
    _build_damage_edges(root)
    msg=_label(root,"",Vector2(0,65),Vector2(300,32),Vector2(.5,.5),20,Color("#91f4d1"))
    _build_pause_menu(root)
    _load_settings()
    await get_tree().process_frame
    var p=get_tree().get_first_node_in_group("player")
    if p:
        if not p.networked or NetworkManager.selected_map=="coop":
            hints.hide()
            count.hide()
            ammo_backing.hide()
            _style_survival(root,p)
        p.health_changed.connect(_on_hp)
        var weapon=p.get_node("Head/Camera3D/Rifle")
        weapon.ammo_changed.connect(_on_ammo)
        weapon.reloading_changed.connect(_on_reload_state)
        weapon.hit_confirmed.connect(_on_hit)
        weapon.empty_triggered.connect(_on_empty)
        _apply_settings_to_player(p)
func _label(parent,t,pos,sz,anchor,fs,col):
    var l=Label.new();l.text=t;l.position=pos;l.size=sz;l.set_anchors_preset(Control.PRESET_CENTER);l.anchor_left=anchor.x;l.anchor_right=anchor.x;l.anchor_top=anchor.y;l.anchor_bottom=anchor.y;l.add_theme_font_size_override("font_size",fs);l.add_theme_color_override("font_color",col);l.add_theme_color_override("font_shadow_color",Color(0,0,0,.85));l.add_theme_constant_override("shadow_offset_x",2);l.add_theme_constant_override("shadow_offset_y",2);parent.add_child(l);return l
func _process(d):
    fps.text="FPS %d"%Engine.get_frames_per_second();timer=maxf(0,timer-d);if timer==0:msg.text=""
    _update_damage_numbers(d)
    if is_instance_valid(tdm_score_label): _update_tdm_hud(d)
    if pause_overlay != null and pause_overlay.visible:
        _handle_controller_menu_input()
    hit_marker_timer=maxf(0.0,hit_marker_timer-d)
    if is_instance_valid(hit_marker):hit_marker.visible=hit_marker_timer>0.0
    if is_instance_valid(headshot_marker):headshot_marker.visible=hit_marker_timer>0.0 and headshot_marker.text=="HEADSHOT"
    damage_feedback_timer=maxf(0.0,damage_feedback_timer-d)
    var fade:=damage_feedback_timer/0.32
    for i in damage_edges.size():
        var tint:=damage_edges[i].color
        tint.a=0.30*fade*damage_edge_strengths[i]
        damage_edges[i].color=tint

func _build_tdm_hud(root: Control) -> void:
    tdm_score_label = RichTextLabel.new()
    tdm_score_label.bbcode_enabled = true
    tdm_score_label.scroll_active = false
    tdm_score_label.fit_content = false
    tdm_score_label.anchor_left = 0.5
    tdm_score_label.anchor_right = 0.5
    tdm_score_label.offset_left = -210.0
    tdm_score_label.offset_right = 210.0
    tdm_score_label.offset_top = 12.0
    tdm_score_label.offset_bottom = 52.0
    tdm_score_label.add_theme_font_size_override("normal_font_size", 20)
    tdm_score_label.add_theme_color_override("default_color", Color.WHITE)
    tdm_score_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    root.add_child(tdm_score_label)
    tdm_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    tdm_status_label = _label(root, "TEAM DEATHMATCH  •  FIRST TO 5", Vector2(-180, 47), Vector2(360, 24), Vector2(0.5, 0.0), 13, Color("#d1d8d2"))
    tdm_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    kill_feed_box = VBoxContainer.new()
    kill_feed_box.anchor_left = 1.0
    kill_feed_box.anchor_right = 1.0
    kill_feed_box.offset_left = -310.0
    kill_feed_box.offset_right = -12.0
    kill_feed_box.offset_top = 68.0
    kill_feed_box.offset_bottom = 210.0
    kill_feed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
    kill_feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
    kill_feed_box.z_index = 4
    root.add_child(kill_feed_box)
    var scoreboard_button := Button.new()
    scoreboard_button.text = "SCORE"
    scoreboard_button.position = Vector2(12, 58)
    scoreboard_button.custom_minimum_size = Vector2(72, 34)
    scoreboard_button.pressed.connect(_toggle_scoreboard)
    root.add_child(scoreboard_button)
    pickup_button = Button.new()
    pickup_button.text = "PICK UP RIFLE"
    pickup_button.anchor_left = 1.0
    pickup_button.anchor_right = 1.0
    pickup_button.anchor_top = 1.0
    pickup_button.anchor_bottom = 1.0
    pickup_button.offset_left = -280.0
    pickup_button.offset_right = -20.0
    pickup_button.offset_top = -178.0
    pickup_button.offset_bottom = -126.0
    pickup_button.visible = false
    pickup_button.pressed.connect(_pickup_nearest)
    root.add_child(pickup_button)
    scoreboard_panel = PanelContainer.new()
    scoreboard_panel.set_anchors_preset(Control.PRESET_CENTER)
    scoreboard_panel.position = Vector2(-260.0, -210.0)
    scoreboard_panel.custom_minimum_size = Vector2(520.0, 420.0)
    scoreboard_panel.visible = false
    scoreboard_panel.z_index = 18
    root.add_child(scoreboard_panel)
    scoreboard_label = RichTextLabel.new()
    scoreboard_label.bbcode_enabled = true
    scoreboard_label.scroll_active = false
    scoreboard_label.fit_content = false
    scoreboard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    scoreboard_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    scoreboard_label.add_theme_font_size_override("normal_font_size", 18)
    scoreboard_label.add_theme_color_override("default_color", Color("#edf1eb"))
    scoreboard_panel.add_child(scoreboard_label)
    rematch_button = Button.new()
    rematch_button.text = "REMATCH"
    rematch_button.set_anchors_preset(Control.PRESET_CENTER)
    rematch_button.position = Vector2(-90.0, 80.0)
    rematch_button.custom_minimum_size = Vector2(180.0, 46.0)
    rematch_button.visible = false
    rematch_button.z_index = 19
    rematch_button.pressed.connect(NetworkManager.request_rematch_local)
    root.add_child(rematch_button)
    refresh_tdm_state()

func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
        _toggle_scoreboard()
        get_viewport().set_input_as_handled()

func _toggle_scoreboard() -> void:
    if is_instance_valid(scoreboard_panel):
        scoreboard_panel.visible = not scoreboard_panel.visible
        refresh_tdm_state()

func _update_tdm_hud(delta: float) -> void:
    for index in range(_kill_feed_items.size() - 1, -1, -1):
        var entry: Dictionary = _kill_feed_items[index]
        entry.time = float(entry.time) + delta
        if float(entry.time) >= 6.0 or not is_instance_valid(entry.label):
            if is_instance_valid(entry.label):
                entry.label.queue_free()
            _kill_feed_items.remove_at(index)
        else:
            entry.label.modulate.a = 1.0 if float(entry.time) < 5.0 else (6.0 - float(entry.time))
            _kill_feed_items[index] = entry
    var local_player := get_tree().get_first_node_in_group("player")
    _nearest_pickup_id = -1
    var nearest_distance := 3.0
    if local_player and not local_player.is_dead:
        for drop_key in NetworkManager.dropped_weapons:
            var drop: Dictionary = NetworkManager.dropped_weapons[drop_key]
            if int(drop.get("owner", -1)) == local_player.peer_identifier:
                continue
            var drop_position: Vector3 = drop.get("position", Vector3.ZERO)
            var distance: float = local_player.global_position.distance_to(drop_position)
            if distance < nearest_distance:
                nearest_distance = distance
                _nearest_pickup_id = int(drop_key)
    pickup_button.visible = (_nearest_pickup_id >= 0 and local_player != null
        and not local_player.gameplay_suspended and not NetworkManager.match_finished)
    if pickup_button.visible:
        var drop_data: Dictionary = NetworkManager.dropped_weapons[_nearest_pickup_id]
        pickup_button.text = "PICK UP RIFLE  %02d / %03d" % [int(drop_data.mag), int(drop_data.reserve)]

func _pickup_nearest() -> void:
    if _nearest_pickup_id >= 0:
        NetworkManager.request_pickup_for_local(_nearest_pickup_id)

func add_kill_feed_entry(killer: String, victim: String, weapon: String, headshot: bool) -> void:
    var row := PanelContainer.new()
    row.mouse_filter = Control.MOUSE_FILTER_IGNORE
    row.size_flags_horizontal = Control.SIZE_SHRINK_END
    row.add_theme_stylebox_override("panel", _hud_panel_style(Color(0.025,0.04,0.045,0.72), 6))
    var label := Label.new()
    label.text = "%s   ›   %s   %s%s" % [killer, victim, weapon, "   HEADSHOT" if headshot else ""]
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    label.add_theme_font_size_override("font_size", 14)
    label.add_theme_color_override("font_color", Color("#ffd36a") if headshot else Color("#f0f0e9"))
    label.add_theme_color_override("font_shadow_color", Color.BLACK)
    row.add_child(label)
    kill_feed_box.add_child(row)
    _kill_feed_items.append({"label": row, "time": 0.0})
    while _kill_feed_items.size() > 5:
        var oldest: Dictionary = _kill_feed_items.pop_front()
        if is_instance_valid(oldest.label):
            oldest.label.queue_free()

func refresh_tdm_state() -> void:
    if not is_instance_valid(tdm_score_label):
        return
    var scores: Array = NetworkManager.team_scores
    tdm_score_label.text = "[center][color=#8bcaff]BLUE TEAM[/color]   %d   —   %d   [color=#ff9286]RED TEAM[/color][/center]" % [int(scores[0]), int(scores[1])]
    var rows := ["[color=#d4dbd5]TEAM DEATHMATCH  •  FIRST TO %d[/color]" % NetworkManager.kills_to_win, "", "PLAYER                         TEAM     K     D"]
    var ids: Array = NetworkManager.player_ids.duplicate()
    ids.sort()
    for peer_id in ids:
        var team := int(NetworkManager.player_teams.get(peer_id, 0))
        var team_color := "#8bcaff" if team == 0 else "#ff9286"
        rows.append("[color=%s]P%-3d                        %-5s    %-3d   %-3d[/color]" % [team_color, int(peer_id), "BLUE" if team == 0 else "RED", int(NetworkManager.player_kills.get(peer_id, 0)), int(NetworkManager.player_deaths.get(peer_id, 0))])
    rows.append("")
    rows.append("TEAM TOTALS       [color=#8bcaff]BLUE %d[/color]   /   [color=#ff9286]RED %d[/color]" % [int(scores[0]), int(scores[1])])
    rows.append("\nTAB / SCORE to close")
    scoreboard_label.text = "\n".join(rows)
    if NetworkManager.match_finished:
        tdm_status_label.text = "MATCH COMPLETE"
        rematch_button.visible = true
    else:
        var local_player := get_tree().get_first_node_in_group("player")
        var local_team := int(NetworkManager.player_teams.get(local_player.peer_identifier, local_player.team_id if local_player else 0)) if local_player else 0
        tdm_status_label.text = "%s TEAM  •  FIRST TO %d" % ["BLUE" if local_team == 0 else "RED", NetworkManager.kills_to_win]
        tdm_status_label.add_theme_color_override("font_color", Color("#8bcaff") if local_team == 0 else Color("#ff9286"))
        rematch_button.visible = false

func show_respawn_countdown(victim_id: int, _killer_id: int, countdown: float) -> void:
    var local_player := get_tree().get_first_node_in_group("player")
    if local_player and local_player.peer_identifier == victim_id:
        msg.text = "ELIMINATED  •  RESPAWNING IN %d" % ceili(countdown)
        timer = countdown + 0.4

func clear_death_notice() -> void:
    if is_instance_valid(msg):
        msg.text = ""
        timer = 0.0
    if is_instance_valid(rematch_button):
        rematch_button.visible = false

func show_match_result(blue_score: int, red_score: int) -> void:
    var local_player := get_tree().get_first_node_in_group("player")
    var team := int(NetworkManager.player_teams.get(local_player.peer_identifier, 0)) if local_player else 0
    var won := (team == 0 and blue_score > red_score) or (team == 1 and red_score > blue_score)
    msg.text = "%s  •  FINAL %d - %d" % ["VICTORY" if won else "DEFEAT", blue_score, red_score]
    timer = 99999.0
    refresh_tdm_state()
func _on_hp(v): hp.text="HEALTH %03d"%v
func _on_ammo(a,r): current_magazine=a;current_reserve=r;ammo.text="%02d / %03d%s"%[a,r,"\nRELOADING" if is_reloading else ""]
func _on_reload_state(active): is_reloading=active;_on_ammo(current_magazine,current_reserve)
func _on_empty(): msg.text="MAGAZINE EMPTY";timer=.8
func _on_hit(k): msg.text="TARGET ELIMINATED" if k else "HIT CONFIRMED";timer=.7;_show_hit_marker(false)
func target_eliminated(): eliminations+=1;count.text="TARGETS %d"%eliminations

func _build_damage_edges(root: Control) -> void:
    for side in 4:
        var edge := ColorRect.new()
        edge.name = "DamageEdge_%d" % side
        edge.color = Color(0.95, 0.1, 0.08, 0.0)
        edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
        if side == 0:
            edge.anchor_right = 1.0
            edge.offset_bottom = 26.0
        elif side == 1:
            edge.anchor_top = 1.0
            edge.anchor_bottom = 1.0
            edge.offset_top = -26.0
        elif side == 2:
            edge.anchor_bottom = 1.0
            edge.offset_right = 26.0
        else:
            edge.anchor_left = 1.0
            edge.anchor_right = 1.0
            edge.anchor_bottom = 1.0
            edge.offset_left = -26.0
        root.add_child(edge)
        damage_edge_strengths.append(0.3)
        damage_edges.append(edge)

func _hud_panel_style(color: Color, radius: int) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = color
    style.corner_radius_top_left = radius
    style.corner_radius_top_right = radius
    style.corner_radius_bottom_left = radius
    style.corner_radius_bottom_right = radius
    style.content_margin_left = 9.0
    style.content_margin_right = 9.0
    style.content_margin_top = 5.0
    style.content_margin_bottom = 5.0
    return style
func show_server_confirmed_hit(_target_id: int, hit_zone: String) -> void:
    var headshot := hit_zone == "head"
    _show_hit_marker(headshot)
    msg.text = "HEADSHOT" if headshot else "PLAYER HIT" if hit_zone == "body" else "HIT CONFIRMED"
    if NetworkManager.selected_map=="coop":
        msg.text = "ZOMBIE DOWN" if _target_id==-2 else ("HEADSHOT" if headshot else "HIT CONFIRMED")
    timer = 0.45

func _show_hit_marker(headshot: bool) -> void:
    if not is_instance_valid(hit_marker) or not is_instance_valid(headshot_marker):
        return
    hit_marker.add_theme_color_override("font_color", Color("#ffd36a") if headshot else Color("#fff8e7"))
    headshot_marker.text = "HEADSHOT" if headshot else ""
    hit_marker_timer = 0.32

func damage_received(attacker_peer_id: int) -> void:
    damage_feedback_timer = 0.32
    for i in damage_edge_strengths.size():
        damage_edge_strengths[i] = 0.25
    var attacker := get_tree().get_first_node_in_group("player_%d" % attacker_peer_id)
    var local_player := get_tree().get_first_node_in_group("player")
    if attacker == null or local_player == null:
        damage_edge_strengths[0] = 1.0
        return
    var to_attacker: Vector3 = attacker.global_position - local_player.global_position
    var local_direction: Vector3 = local_player.camera.global_basis.inverse() * to_attacker.normalized()
    var edge_index := 0
    if absf(local_direction.x) > absf(local_direction.z):
        edge_index = 3 if local_direction.x > 0.0 else 2
    else:
        edge_index = 1 if local_direction.z > 0.0 else 0
    damage_edge_strengths[edge_index] = 1.0



func show_damage_number(world_position: Vector3, amount: int, headshot: bool) -> void:
    if not is_instance_valid(damage_number_layer):
        return
    while damage_numbers.size() >= 6:
        var oldest: Dictionary = damage_numbers.pop_front()
        if is_instance_valid(oldest.label):
            oldest.label.queue_free()
    var label := Label.new()
    label.text = "-%d" % amount + ("
HEADSHOT" if headshot else "")
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.size = Vector2(132, 56 if headshot else 36)
    label.add_theme_font_size_override("font_size", 29 if headshot else 23)
    label.add_theme_color_override("font_color", Color("#ff554d") if not headshot else Color("#ffcf55"))
    label.add_theme_color_override("font_outline_color", Color("#260b08", 0.95))
    label.add_theme_constant_override("outline_size", 4)
    label.z_index = 15
    damage_number_layer.add_child(label)
    var lane := damage_numbers.size()
    damage_numbers.append({"label": label, "world": world_position, "time": 0.0, "life": 1.0, "lane": lane, "head": headshot})

func _update_damage_numbers(delta: float) -> void:
    var camera := get_viewport().get_camera_3d()
    for i in range(damage_numbers.size() - 1, -1, -1):
        var entry: Dictionary = damage_numbers[i]
        entry.time = float(entry.time) + delta
        var label: Label = entry.label
        if not is_instance_valid(label) or float(entry.time) >= float(entry.life) or camera == null:
            if is_instance_valid(label):
                label.queue_free()
            damage_numbers.remove_at(i)
            continue
        var progress: float = float(entry.time) / float(entry.life)
        var world_position: Vector3 = entry.world + Vector3.UP * (float(entry.time) * 0.72)
        var screen := camera.unproject_position(world_position)
        var lane := int(entry.lane)
        label.position = screen + Vector2((lane % 3 - 1) * 20.0, -progress * 32.0 - 14.0)
        label.modulate.a = 1.0 - progress
        label.visible = not camera.is_position_behind(world_position)
        if entry.head:
            label.add_theme_font_size_override("font_size", roundi(29.0 - progress * 4.0))
        damage_numbers[i] = entry

func _build_pause_menu(root: Control) -> void:
    damage_number_layer = Control.new()
    damage_number_layer.name = "DamageNumberLayer"
    damage_number_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    damage_number_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
    damage_number_layer.z_index = 5
    root.add_child(damage_number_layer)
    pause_overlay = Control.new()
    pause_overlay.name = "PauseOverlay"
    pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    pause_overlay.visible = false
    pause_overlay.z_index = 20
    root.add_child(pause_overlay)
    var shade := ColorRect.new()
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.color = Color(0.015, 0.022, 0.028, 0.86)
    shade.mouse_filter = Control.MOUSE_FILTER_STOP
    pause_overlay.add_child(shade)
    var panel := PanelContainer.new()
    panel.custom_minimum_size = Vector2(390, 460)
    panel.set_anchors_preset(Control.PRESET_CENTER)
    panel.position = Vector2(-195, -230)
    pause_overlay.add_child(panel)
    var pages := VBoxContainer.new()
    pages.add_theme_constant_override("separation", 10)
    panel.add_child(pages)
    var title := Label.new()
    title.text = "PAUSED"
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size", 28)
    pages.add_child(title)
    pause_root = pages
    _pause_button(pages, "Resume Game", _resume_game)
    _pause_button(pages, "Settings", _show_settings)
    _pause_button(pages, "Return to Main Menu", _return_to_main_menu)
    var disconnect_button := _pause_button(pages, "Disconnect", _return_to_main_menu)
    disconnect_button.name = "DisconnectButton"
    disconnect_button.visible = NetworkManager.networked
    _pause_button(pages, "Exit Game", _exit_game)
    controller_notice = _label(root, "", Vector2(0, 54), Vector2(420, 32), Vector2(0.5, 0.0), 18, Color("#b9d8cb"))
    controller_notice.visible = false
    settings_root = VBoxContainer.new()
    settings_root.visible = false
    settings_root.add_theme_constant_override("separation", 8)
    panel.add_child(settings_root)
    var settings_title := Label.new()
    settings_title.text = "SETTINGS"
    settings_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    settings_title.add_theme_font_size_override("font_size", 24)
    settings_root.add_child(settings_title)
    _add_setting_slider(settings_root, "Mouse sensitivity", "mouse_sensitivity", 0.0005, 0.01, 0.0001, 0.0022)
    _add_setting_slider(settings_root, "Controller look sensitivity", "controller_sensitivity", 0.5, 5.0, 0.1, 2.4)
    _add_setting_slider(settings_root, "Controller horizontal", "controller_horizontal", 0.5, 1.5, 0.05, 1.0)
    _add_setting_slider(settings_root, "Controller vertical", "controller_vertical", 0.5, 1.5, 0.05, 1.0)
    _add_setting_slider(settings_root, "Controller stick dead zone", "controller_deadzone", 0.05, 0.4, 0.01, 0.18)
    _add_setting_slider(settings_root, "Master volume", "master_volume", 0.0, 1.0, 0.01, 1.0)
    var invert := CheckButton.new()
    invert.text = "Invert controller Y"
    invert.name = "InvertControllerY"
    invert.toggled.connect(func(value: bool): _save_setting("invert_controller_y", value))
    settings_root.add_child(invert)
    var fullscreen := Button.new()
    fullscreen.text = "Toggle Fullscreen"
    fullscreen.pressed.connect(func(): get_tree().call_group("game_root", "toggle_fullscreen"))
    settings_root.add_child(fullscreen)
    settings_message = Label.new()
    settings_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    settings_root.add_child(settings_message)
    _pause_button(settings_root, "Back", _hide_settings)

func _pause_button(parent: Control, caption: String, callback: Callable) -> Button:
    var button := Button.new()
    button.text = caption
    button.custom_minimum_size.y = 42
    button.focus_mode = Control.FOCUS_ALL
    button.pressed.connect(callback)
    parent.add_child(button)
    if parent == pause_root and caption == "Resume Game":
        button.grab_focus.call_deferred()
    return button

func _add_setting_slider(parent: Control, caption: String, key: String, low: float, high: float, step: float, default_value: float) -> void:
    var row := VBoxContainer.new()
    parent.add_child(row)
    var label := Label.new()
    label.text = caption
    row.add_child(label)
    var slider := HSlider.new()
    slider.min_value = low
    slider.max_value = high
    slider.step = step
    slider.value = float(_settings_config.get_value("settings", key, default_value))
    slider.custom_minimum_size.x = 300
    slider.value_changed.connect(func(value: float): _save_setting(key, value))
    row.add_child(slider)

func _load_settings() -> void:
    _settings_config.load("user://settings.cfg")
    for child in settings_root.get_children():
        if child is CheckButton:
            child.button_pressed = bool(_settings_config.get_value("settings", "invert_controller_y", false))
    var volume := float(_settings_config.get_value("settings", "master_volume", 1.0))
    AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Master"), clampf(volume, 0.0, 1.0))

func _save_setting(key: String, value: Variant) -> void:
    _settings_config.set_value("settings", key, value)
    _settings_config.save("user://settings.cfg")
    if key == "master_volume":
        AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Master"), clampf(float(value), 0.0, 1.0))
    var player := get_tree().get_first_node_in_group("player")
    if player:
        _apply_settings_to_player(player)

func _apply_settings_to_player(player: Node) -> void:
    player.mouse_sensitivity = float(_settings_config.get_value("settings", "mouse_sensitivity", player.mouse_sensitivity))
    player.controller_look_sensitivity = float(_settings_config.get_value("settings", "controller_sensitivity", player.controller_look_sensitivity))
    player.controller_horizontal_sensitivity = float(_settings_config.get_value("settings", "controller_horizontal", player.controller_horizontal_sensitivity))
    player.controller_vertical_sensitivity = float(_settings_config.get_value("settings", "controller_vertical", player.controller_vertical_sensitivity))
    player.controller_stick_deadzone = float(_settings_config.get_value("settings", "controller_deadzone", player.controller_stick_deadzone))
    for action_name in ["move_left", "move_right", "move_forward", "move_backward", "look_left", "look_right", "look_up", "look_down"]:
        if InputMap.has_action(action_name):
            InputMap.action_set_deadzone(action_name, player.controller_stick_deadzone)
    player.controller_invert_y = bool(_settings_config.get_value("settings", "invert_controller_y", false))

func set_pause_visible(visible: bool) -> void:
    if not is_instance_valid(pause_overlay):
        return
    pause_overlay.visible = visible
    pause_root.visible = true
    settings_root.visible = false
    var button := pause_root.get_node_or_null("DisconnectButton") as Button
    if button:
        button.visible = NetworkManager.networked
    if visible:
        var resume := pause_root.get_child(1) as Button
        resume.grab_focus()

func toggle_pause_menu() -> void:
    set_pause_visible(not pause_overlay.visible)

func _resume_game() -> void:
    set_pause_visible(false)
    var player := get_tree().get_first_node_in_group("player")
    if player:
        player.set_gameplay_suspended(false)

func _show_settings() -> void:
    pause_root.visible = false
    settings_root.visible = true
    settings_message.text = "Fullscreen must be started by a user action in the browser."

func _hide_settings() -> void:
    settings_root.visible = false
    pause_root.visible = true

func _return_to_main_menu() -> void:
    get_tree().call_group("game_root", "return_to_main_menu")

func _exit_game() -> void:
    if OS.has_feature("web"):
        settings_message.text = "Close this browser tab to exit the game."
        pause_root.visible = false
        settings_root.visible = true
        return
    get_tree().quit()

func controller_notification(message: String) -> void:
    if not is_instance_valid(controller_notice):
        return
    controller_notice.text = message
    controller_notice.visible = true
    var current := message
    get_tree().create_timer(2.5).timeout.connect(func():
        if is_instance_valid(controller_notice) and controller_notice.text == current:
            controller_notice.visible = false
    )

func _handle_controller_menu_input() -> void:
    if Input.is_action_just_pressed("menu_back"):
        if settings_root.visible:
            _hide_settings()
        else:
            _resume_game()
        return
    var direction := 0
    if Input.is_action_just_pressed("menu_down") or Input.is_action_just_pressed("menu_right"):
        direction = 1
    elif Input.is_action_just_pressed("menu_up") or Input.is_action_just_pressed("menu_left"):
        direction = -1
    if direction != 0:
        _move_menu_focus(direction)
    if Input.is_action_just_pressed("menu_accept"):
        var focused := get_viewport().gui_get_focus_owner()
        if focused is Button:
            focused.pressed.emit()
        elif focused is CheckButton:
            focused.button_pressed = not focused.button_pressed
            focused.toggled.emit(focused.button_pressed)

func _move_menu_focus(direction: int) -> void:
    var active_root: Node = settings_root if settings_root.visible else pause_root
    var controls: Array[Control] = []
    _collect_focusable(active_root, controls)
    if controls.is_empty():
        return
    var current := get_viewport().gui_get_focus_owner()
    var index := controls.find(current)
    index = posmod(index + direction if index >= 0 else 0, controls.size())
    controls[index].grab_focus()

func _collect_focusable(node: Node, output: Array[Control]) -> void:
    for child in node.get_children():
        if child is Control and child.visible and child.focus_mode != Control.FOCUS_NONE and (child is Button or child is Range):
            output.append(child)
        _collect_focusable(child, output)


func show_death_notice() -> void:
    if is_instance_valid(msg):
        msg.text = "YOU ARE DOWN"
        timer = 9999.0

func _survival_card(accent: Color) -> StyleBoxFlat:
    var box := StyleBoxFlat.new()
    box.bg_color = Color("#101b25e8")
    box.border_color = accent
    box.border_width_left = 3
    box.border_width_bottom = 1
    box.set_corner_radius_all(8)
    box.content_margin_left = 14
    box.content_margin_right = 14
    box.content_margin_top = 4
    box.content_margin_bottom = 4
    return box

func _style_survival(root:Control, player:Node) -> void:
    var touch := DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.get_name() in ["Android","iOS"]
    hp.set_anchors_preset(Control.PRESET_TOP_LEFT)
    hp.offset_left = 16
    hp.offset_right = 204
    hp.offset_top = 16
    hp.offset_bottom = 54
    hp.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    hp.add_theme_font_size_override("font_size", 20)
    hp.add_theme_stylebox_override("normal", _survival_card(Survival.MINT))
    var life := ProgressBar.new()
    root.add_child(life)
    life.mouse_filter = Control.MOUSE_FILTER_IGNORE
    life.set_anchors_preset(Control.PRESET_TOP_LEFT)
    life.offset_left = 20
    life.offset_right = 200
    life.offset_top = 57
    life.offset_bottom = 63
    life.show_percentage = false
    var track := StyleBoxFlat.new()
    track.bg_color = Color("#172632")
    track.set_corner_radius_all(3)
    life.add_theme_stylebox_override("background", track)
    var fill := StyleBoxFlat.new()
    fill.set_corner_radius_all(3)
    life.add_theme_stylebox_override("fill", fill)
    var refresh := func(value:int):
        life.value = value
        fill.bg_color = Color("#ff6860") if value <= 30 else Survival.MINT
        hp.add_theme_color_override("font_color",fill.bg_color)
    player.health_changed.connect(refresh)
    refresh.call(player.health)
    ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    ammo.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    ammo.add_theme_font_size_override("font_size", 22)
    ammo.add_theme_color_override("font_color", Survival.GOLD)
    ammo.add_theme_stylebox_override("normal", _survival_card(Survival.GOLD))
    if touch:
        ammo.set_anchors_preset(Control.PRESET_TOP_RIGHT)
        ammo.offset_left = -174
        ammo.offset_right = -16
        ammo.offset_top = 84
        ammo.offset_bottom = 126
    else:
        ammo.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
        ammo.offset_left = -198
        ammo.offset_right = -16
        ammo.offset_top = -64
        ammo.offset_bottom = -16
    var posture: Label = _label(root,"STANDING",Vector2(-68, 58) if touch else Vector2(-68,-42),Vector2(136,26),Vector2(0.5,0.0) if touch else Vector2(0.5,1.0),13,Survival.MINT)
    posture.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    posture.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    posture.add_theme_stylebox_override("normal",_survival_card(Survival.MINT))
    var set_posture := func(value:int):
        posture.text = ["STANDING","CROUCHED","PRONE","SLIDING"][clampi(value,0,3)]
    player.stance_changed.connect(set_posture)
    set_posture.call(player.stance)
    var panel := pause_root.get_parent() as PanelContainer
    panel.add_theme_stylebox_override("panel",Survival.panel(Survival.GOLD))
    pause_root.get_child(0).text = "SURVIVAL   /   PAUSED"
    for button in panel.find_children("*","Button",true,false):
        Survival.button(button)

extends Control

signal movement_changed(value: Vector2)
signal sprint_changed(pressed: bool)
signal fire_changed(pressed: bool)
signal crouch_requested
signal prone_requested
signal jump_requested
signal reload_requested
signal look_dragged(relative: Vector2)
signal fullscreen_requested
signal pause_requested

@export_range(0.001, 0.02, 0.0005) var look_sensitivity: float = 0.0045
@export_range(0.05, 0.3, 0.01) var joystick_deadzone: float = 0.12
@export var diagnostics_enabled := false

var movement := Vector2.ZERO
var sprint_held := false
var sprint_active: bool:

    get:
        return sprint_held and movement.length_squared() > 0.01

var fire_held := false
var controls_active := true
var reload_feedback := false
var _touch_roles: Dictionary = {}
var _touch_positions: Dictionary = {}
var _move_touch := -1
var _look_touch := -1
var _joystick_vector := Vector2.ZERO
var _joystick_center := Vector2.ZERO
var _joystick_knob := Vector2.ZERO
var _joystick_radius := 84.0
var _fire_center := Vector2.ZERO
var _fullscreen_center := Vector2.ZERO
var _pause_center := Vector2.ZERO
var _top_button_radius := 27.0
var _fire_radius := 58.0
var _jump_center := Vector2.ZERO
var _jump_radius := 40.0
var _reload_center := Vector2.ZERO
var _reload_radius := 36.0
var _crouch_center := Vector2.ZERO
var _prone_center := Vector2.ZERO
var _stance_radius := 34.0
var _sprint_center := Vector2.ZERO
var _sprint_radius := 38.0
var _safe_left := 18.0
var _safe_right := 18.0
var _safe_top := 18.0
var _safe_bottom := 18.0
var _ui_scale := 1.0
var _last_size := Vector2.ZERO
var _reload_feedback_time := 0.0
var _jump_feedback_time := 0.0
var _last_look_delta := Vector2.ZERO
var _debug_movement := Vector2.ZERO
var _diagnostic_label: Label
var _diagnostic_button: Button
var _diagnostic_clock := 0.0

func _ready() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    focus_mode = Control.FOCUS_NONE
    _update_layout()
    _diagnostic_button = Button.new()
    _diagnostic_button.text = "NAV DEBUG"
    _diagnostic_button.position = Vector2(12, 12)
    _diagnostic_button.custom_minimum_size = Vector2(112, 34)
    _diagnostic_button.visible = OS.is_debug_build() or OS.has_feature("web")
    _diagnostic_button.pressed.connect(_toggle_diagnostics)
    add_child(_diagnostic_button)
    _diagnostic_label = Label.new()
    _diagnostic_label.position = Vector2(12, 52)
    _diagnostic_label.size = Vector2(470, 220)
    _diagnostic_label.add_theme_color_override("font_color", Color(0.8, 1.0, 0.8))
    _diagnostic_label.add_theme_color_override("font_shadow_color", Color.BLACK)
    _diagnostic_label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.03, 0.95))
    _diagnostic_label.add_theme_constant_override("outline_size", 3)
    _diagnostic_label.add_theme_constant_override("shadow_offset_x", 2)
    _diagnostic_label.add_theme_constant_override("shadow_offset_y", 2)
    _diagnostic_label.visible = diagnostics_enabled
    add_child(_diagnostic_label)
    queue_redraw()

func _process(delta: float) -> void:
    if size != _last_size:
        var had_active_touches := not _touch_roles.is_empty()
        _update_layout()
        if had_active_touches:
            _clear_all_touches()
    if _diagnostic_label.visible:
        _diagnostic_clock += delta
        if _diagnostic_clock >= 0.2:
            _diagnostic_clock = 0.0
            _update_diagnostics()
    if _reload_feedback_time > 0.0:
        _reload_feedback_time = maxf(0.0, _reload_feedback_time - delta)
        if _reload_feedback_time == 0.0:
            reload_feedback = false
        queue_redraw()
    if _jump_feedback_time > 0.0:
        _jump_feedback_time = maxf(0.0, _jump_feedback_time - delta)
        queue_redraw()

func _notification(what: int) -> void:
    if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
        _clear_all_touches()

func _update_layout() -> void:
    _last_size = size
    var reference := minf(size.x, size.y)
    _ui_scale = clampf(reference / 720.0, 0.72, 1.3)
    var margin := 22.0 * _ui_scale
    _safe_left = margin
    _safe_right = margin
    _safe_top = margin
    _safe_bottom = margin
    var safe_area := DisplayServer.get_display_safe_area()
    var window_size := DisplayServer.window_get_size()
    if safe_area.size.x > 0 and safe_area.size.y > 0 and window_size.x > 0 and window_size.y > 0:
        var scale_x := size.x / float(window_size.x)
        var scale_y := size.y / float(window_size.y)
        _safe_left += maxf(0.0, safe_area.position.x * scale_x)
        _safe_top += maxf(0.0, safe_area.position.y * scale_y)
        _safe_right += maxf(0.0, (window_size.x - safe_area.position.x - safe_area.size.x) * scale_x)
        _safe_bottom += maxf(0.0, (window_size.y - safe_area.position.y - safe_area.size.y) * scale_y)

    _joystick_radius = maxf(62.0, 92.0 * _ui_scale)
    _fire_radius = maxf(52.0, 62.0 * _ui_scale)
    _jump_radius = maxf(39.0, 43.0 * _ui_scale)
    _reload_radius = maxf(34.0, 37.0 * _ui_scale)
    _sprint_radius = maxf(34.0, 38.0 * _ui_scale)
    _joystick_center = Vector2(_safe_left + _joystick_radius + margin, size.y - _safe_bottom - _joystick_radius - margin)
    _joystick_knob = _joystick_center + _joystick_vector * _joystick_radius * 0.62
    _stance_radius = maxf(30.0, 34.0 * _ui_scale)
    _crouch_center = Vector2(_joystick_center.x, _joystick_center.y - _joystick_radius - _stance_radius - margin)
    _prone_center = _crouch_center + Vector2(_stance_radius * 2.35, 0)
    _sprint_center = Vector2(_joystick_center.x + _joystick_radius + _sprint_radius + margin * 0.55, _joystick_center.y - _sprint_radius * 1.45)
    _fire_center = Vector2(size.x - _safe_right - _fire_radius - margin, size.y - _safe_bottom - _fire_radius - margin)
    _top_button_radius = maxf(24.0, 28.0 * _ui_scale)
    _fullscreen_center = Vector2(size.x - _safe_right - _top_button_radius - margin, _safe_top + _top_button_radius + margin)
    _pause_center = _fullscreen_center - Vector2(_top_button_radius * 2.5, 0.0)
    _jump_center = Vector2(_fire_center.x - _fire_radius * 1.82, _fire_center.y - _fire_radius * 0.72)
    _reload_center = Vector2(_fire_center.x - _fire_radius * 0.82, _fire_center.y - _fire_radius * 2.0)
    if _move_touch >= 0:
        _joystick_knob = _joystick_center + _joystick_vector * _joystick_radius * 0.62
    queue_redraw()

func _input(event: InputEvent) -> void:
    if not controls_active:
        return
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F4:
        _toggle_diagnostics()
        get_viewport().set_input_as_handled()
        return
    if size.x < size.y:
        return
    var local_event := make_input_local(event)
    if local_event is InputEventScreenTouch:
        if local_event.canceled or not local_event.pressed:
            _release_touch(local_event.index)
        else:
            _begin_touch(local_event.index, local_event.position)
    elif local_event is InputEventScreenDrag:
        _move_touch_event(local_event.index, local_event.position)

func _begin_touch(index: int, point: Vector2) -> void:
    if _touch_roles.has(index):
        return
    var role := _button_role_at(point)
    if role == "":
        if _move_touch < 0 and point.distance_to(_joystick_center) <= _joystick_radius * 1.45:
            role = "move"
        elif _look_touch < 0 and point.x >= size.x * 0.45:
            role = "look"
    if role == "":
        return
    _touch_roles[index] = role
    # Keep a baseline per finger. Never use another finger's previous position
    # or a platform-provided relative delta that may span touch creation.
    _touch_positions[index] = point
    match role:
        "move":
            _move_touch = index
            _set_joystick_from_point(point)
        "look":
            _look_touch = index
        "sprint":
            sprint_held = true
            sprint_changed.emit(true)
        "fire":
            fire_held = true
            fire_changed.emit(true)
        "crouch":
            crouch_requested.emit()
        "prone":
            prone_requested.emit()
        "jump":
            _jump_feedback_time = 0.16
            jump_requested.emit()
        "reload":
            if not reload_feedback:
                reload_requested.emit()
        "fullscreen":
            fullscreen_requested.emit()
        "pause":
            pause_requested.emit()
    queue_redraw()

func _move_touch_event(index: int, point: Vector2) -> void:
    if not _touch_roles.has(index):
        return
    var previous: Vector2 = _touch_positions.get(index, point)
    var relative := point - previous
    _touch_positions[index] = point
    if index == _move_touch and _touch_roles[index] == "move":
        _set_joystick_from_point(point)
    elif index == _look_touch and _touch_roles[index] == "look":
        # Reject a discontinuous browser/device coordinate jump while retaining
        # normal fast swipes. A new finger always starts with a zero delta.
        relative = relative.limit_length(96.0)
        _last_look_delta = relative * look_sensitivity
        look_dragged.emit(_last_look_delta)
    else:
        return
    queue_redraw()

func _release_touch(index: int) -> void:
    if not _touch_roles.has(index):
        return
    var role: String = _touch_roles[index]
    _touch_roles.erase(index)
    _touch_positions.erase(index)
    if role == "move" and _move_touch == index:
        _move_touch = -1
        _joystick_vector = Vector2.ZERO
        movement = Vector2.ZERO
        _joystick_knob = _joystick_center
        movement_changed.emit(movement)
    elif role == "look" and _look_touch == index:
        _look_touch = -1
        _last_look_delta = Vector2.ZERO
    elif role == "sprint":
        sprint_held = _has_role("sprint")
        sprint_changed.emit(sprint_held)
    elif role == "fire":
        fire_held = _has_role("fire")
        fire_changed.emit(fire_held)
    queue_redraw()

func _set_joystick_from_point(point: Vector2) -> void:
    var raw := (point - _joystick_center) / _joystick_radius
    var magnitude := minf(raw.length(), 1.0)
    if magnitude <= joystick_deadzone:
        _joystick_vector = Vector2.ZERO
    else:
        var scaled := (magnitude - joystick_deadzone) / (1.0 - joystick_deadzone)
        _joystick_vector = raw.normalized() * scaled
    # Screen and movement vectors both use negative Y for forward.
    movement = _joystick_vector
    _debug_movement = movement
    _joystick_knob = _joystick_center + _joystick_vector * _joystick_radius * 0.62
    movement_changed.emit(movement)

func _button_role_at(point: Vector2) -> String:
    if point.distance_to(_fullscreen_center) <= _top_button_radius:
        return "fullscreen"
    if point.distance_to(_pause_center) <= _top_button_radius:
        return "pause"
    if point.distance_to(_fire_center) <= _fire_radius:
        return "fire"
    if point.distance_to(_jump_center) <= _jump_radius:
        return "jump"
    if point.distance_to(_reload_center) <= _reload_radius:
        return "reload"
    if point.distance_to(_crouch_center) <= _stance_radius:
        return "crouch"
    if point.distance_to(_prone_center) <= _stance_radius:
        return "prone"
    if point.distance_to(_sprint_center) <= _sprint_radius:
        return "sprint"
    return ""

func _has_role(role: String) -> bool:
    for active_role in _touch_roles.values():
        if active_role == role:
            return true
    return false

func begin_reload_feedback(duration: float = 1.2) -> void:
    reload_feedback = true
    _reload_feedback_time = duration
    queue_redraw()

func _clear_all_touches() -> void:
    _touch_roles.clear()
    _touch_positions.clear()
    _move_touch = -1
    _look_touch = -1
    _last_look_delta = Vector2.ZERO
    movement = Vector2.ZERO
    _debug_movement = Vector2.ZERO
    _joystick_vector = Vector2.ZERO
    _joystick_knob = _joystick_center
    if sprint_held:
        sprint_held = false
        sprint_changed.emit(false)
    if fire_held:
        fire_held = false
        fire_changed.emit(false)
    movement_changed.emit(Vector2.ZERO)
    queue_redraw()

func set_debug_movement(value: Vector2) -> void:
    _debug_movement = value

func set_gameplay_enabled(enabled: bool) -> void:
    controls_active = enabled
    if not enabled:
        _clear_all_touches()

func _toggle_diagnostics() -> void:
    diagnostics_enabled = not diagnostics_enabled
    _diagnostic_label.visible = diagnostics_enabled
    if diagnostics_enabled:
        _update_diagnostics()

func _update_diagnostics() -> void:
    var player: Node = get_parent()
    while player != null and not player.has_method("_movement_to_world"):
        player = player.get_parent()
    var magazine := -1
    var reserve_ammo := -1
    var camera_yaw := 0.0
    var body_yaw := 0.0
    var camera_pitch := 0.0
    var world_movement := Vector3.ZERO
    var predicted_position := Vector3.ZERO
    var authoritative_position := Vector3.ZERO
    var correction_magnitude := 0.0
    var acknowledged_input := 0
    var pending_input_count := 0
    var reconciliation_events := 0
    var predicted_ticks := 0
    var rtt := -1.0
    if player is Node3D:
        var body_forward: Vector3 = -player.global_basis.z
        body_yaw = atan2(-body_forward.x, -body_forward.z)
        world_movement = player.call("_movement_to_world", _debug_movement)
        predicted_position = player.global_position
        authoritative_position = player._latest_authoritative_position
        correction_magnitude = player._latest_position_correction
        acknowledged_input = player._last_acknowledged_input_sequence
        pending_input_count = player._pending_inputs.size()
        reconciliation_events = player._reconciliation_count
        predicted_ticks = player._predicted_physics_ticks
        var camera_node := player.get_node_or_null("Head/Camera3D") as Camera3D
        if camera_node:
            var camera_forward: Vector3 = -camera_node.global_basis.z
            camera_yaw = atan2(-camera_forward.x, -camera_forward.z)
            camera_pitch = asin(clampf(camera_forward.y, -1.0, 1.0))
        if player.has_node("Head/Camera3D/Rifle"):
            var weapon: Node = player.get_node("Head/Camera3D/Rifle")
            magazine = weapon.ammo
            reserve_ammo = weapon.reserve
    var network_manager := get_node_or_null("/root/NetworkManager")
    if network_manager:
        rtt = network_manager.rtt_msec
    var velocity_correction: float = player._latest_velocity_correction if player != null else 0.0
    _diagnostic_label.text = "TOUCHES %d  MOVE ID %d  LOOK ID %d\nStick %.2f, %.2f  Move %.2f, %.2f\nCamera yaw %.1f°  Body yaw %.1f°  Pitch %.1f°\nWorld move X %.2f  Z %.2f  Look %.4f, %.4f\nPredicted %.2f, %.2f, %.2f\nAuthority %.2f, %.2f, %.2f  Δpos %.3f m  Δvel %.3f\nACK %d  Pending %d  RTT %.1f ms  Pred ticks %d  Reconciles %d\nRUN %s  FIRE %s  AMMO %d / %d" % [_touch_roles.size(), _move_touch, _look_touch, movement.x, movement.y, _debug_movement.x, _debug_movement.y, rad_to_deg(camera_yaw), rad_to_deg(body_yaw), rad_to_deg(camera_pitch), world_movement.x, world_movement.z, _last_look_delta.x, _last_look_delta.y, predicted_position.x, predicted_position.y, predicted_position.z, authoritative_position.x, authoritative_position.y, authoritative_position.z, correction_magnitude, velocity_correction, acknowledged_input, pending_input_count, rtt, predicted_ticks, reconciliation_events, str(sprint_active), str(fire_held), magazine, reserve_ammo]

func _draw() -> void:
    if size.x < size.y:
        draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.025, 0.035, 0.82), true)
        _draw_centered_text("ROTATE DEVICE", size * 0.5 + Vector2(0, -10), 28.0 * _ui_scale, Color(0.96, 0.97, 0.94, 0.96))
        _draw_centered_text("Landscape gives you room to move and aim", size * 0.5 + Vector2(0, 30), 15.0 * _ui_scale, Color(0.78, 0.84, 0.84, 0.9))
        return

    draw_circle(_joystick_center, _joystick_radius, Color(0.06, 0.09, 0.105, 0.34))
    draw_arc(_joystick_center, _joystick_radius, 0.0, TAU, 64, Color(0.82, 0.9, 0.89, 0.52), 2.0 * _ui_scale, true)
    draw_arc(_joystick_center, _joystick_radius * 0.63, 0.0, TAU, 64, Color(0.78, 0.86, 0.84, 0.22), 1.0 * _ui_scale, true)
    draw_circle(_joystick_knob, _joystick_radius * 0.34, Color(0.72, 0.81, 0.79, 0.46))
    draw_arc(_joystick_knob, _joystick_radius * 0.34, 0.0, TAU, 48, Color(0.94, 0.97, 0.92, 0.68), 2.0 * _ui_scale, true)
    _draw_button(_pause_center, _top_button_radius, "II", Color(0.34, 0.43, 0.48, 0.54), false)
    _draw_button(_fullscreen_center, _top_button_radius, "FS", Color(0.34, 0.43, 0.48, 0.54), false)
    _draw_button(_crouch_center, _stance_radius, "CROUCH", Color(0.28, 0.49, 0.55, 0.56), false)
    _draw_button(_prone_center, _stance_radius, "PRONE", Color(0.28, 0.49, 0.55, 0.56), false)
    _draw_button(_sprint_center, _sprint_radius, "RUN", Color(0.5, 0.62, 0.4, 0.45), sprint_active)
    _draw_button(_fire_center, _fire_radius, "FIRE", Color(0.91, 0.3, 0.19, 0.64), fire_held)
    _draw_button(_jump_center, _jump_radius, "JUMP", Color(0.34, 0.61, 0.68, 0.5), _jump_feedback_time > 0.0)
    _draw_button(_reload_center, _reload_radius, "..." if reload_feedback else "RLD", Color(0.48, 0.55, 0.57, 0.52), reload_feedback)

func _draw_button(center: Vector2, radius: float, label: String, color: Color, pressed: bool) -> void:
    var fill := color
    if pressed:
        fill = Color(minf(color.r + 0.18, 1.0), minf(color.g + 0.18, 1.0), minf(color.b + 0.18, 1.0), minf(color.a + 0.16, 0.9))
    draw_circle(center + Vector2(0, 3.0 * _ui_scale), radius, Color(0.0, 0.0, 0.0, 0.2))
    draw_circle(center, radius, fill)
    draw_arc(center, radius, 0.0, TAU, 48, Color(0.91, 0.96, 0.94, 0.72), 2.0 * _ui_scale, true)
    _draw_centered_text(label, center, maxf(13.0, 16.0 * _ui_scale), Color(0.98, 0.98, 0.94, 0.96))

func _draw_centered_text(text: String, center: Vector2, font_size: float, color: Color) -> void:
    var font := ThemeDB.fallback_font
    if font == null:
        return
    var pixel_size := roundi(font_size)
    var measured := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size)
    draw_string(font, center + Vector2(-measured.x * 0.5, font_size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size, color)


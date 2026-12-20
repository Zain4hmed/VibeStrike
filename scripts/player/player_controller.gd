extends CharacterBody3D

signal health_changed(value: int)
signal died
signal stance_changed(stance: int)

enum Stance { STAND, CROUCH, PRONE, SLIDE }
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.15
const PRONE_HEIGHT := 0.8
const STEP_HEIGHT := 0.55
const SLIDE_DURATION := 0.85
var stance := Stance.STAND
var network_stance := Stance.STAND
var _requested_stance := Stance.STAND
var _slide_request_left := 0.0
var _slide_remaining := 0.0
var _slide_direction := Vector3.ZERO
var _slide_latched := false
var _crouch_pressed := false
var _prone_pressed := false
var _view_height := 1.55
var _last_sent_stance := -1
var _body_capsule: CapsuleShape3D
var _body_hit_capsule: CapsuleShape3D
@export_range(0.0005, 0.01, 0.0001) var mouse_sensitivity: float = 0.0022
@export_range(60.0, 89.0, 1.0) var max_look_angle_degrees: float = 85.0
@export_range(0.5, 5.0, 0.1) var controller_look_sensitivity := 2.4
@export_range(0.05, 0.4, 0.01) var controller_stick_deadzone := 0.18
@export_range(0.5, 1.5, 0.05) var controller_horizontal_sensitivity := 1.0
@export_range(0.5, 1.5, 0.05) var controller_vertical_sensitivity := 1.0
var controller_invert_y := false
const GRAVITY := 22.0
const WALK_SPEED := 7.0
const SPRINT_SPEED := 10.5
@export_range(4.0, 28.0, 0.5) var movement_acceleration := 14.0
@export_range(6.0, 36.0, 0.5) var movement_deceleration := 22.0
const SNAPSHOT_INTERVAL := 1.0 / 30.0
const INTERPOLATION_DELAY := 0.1
const MAX_PENDING_INPUTS := 512
const MAX_VISUAL_CORRECTION := 0.75
const MobileControlsScene = preload("res://scenes/ui/mobile_controls.tscn")

var health := 100
var is_dead := false
var team_id := 0
var gameplay_suspended := false
var pitch := 0.0
var networked := false
var peer_identifier := 1
var local_control := true
var network_movement := Vector2.ZERO
var network_yaw := 0.0
var network_pitch := 0.0
var network_jump := false
var network_sprint := false
var network_input_sequence := 0
var snapshot_clock := 0.0
var fire_clock := 0.0
var target_position := Vector3.ZERO
var target_yaw := 0.0
var target_pitch := 0.0
var mobile_controls
var _mobile_jump_requested := false
var _next_input_sequence := 1
var _last_acknowledged_input_sequence := 0
var _pending_inputs: Array[Dictionary] = []
var _pending_authoritative_state: Dictionary = {}
var _latest_authoritative_position := Vector3.ZERO
var _latest_authoritative_velocity := Vector3.ZERO
var _latest_position_correction := 0.0
var _latest_velocity_correction := 0.0
var _reconciliation_count := 0
var _prediction_overflow_count := 0
var _predicted_physics_ticks := 0
var _visual_reconciliation_offset := Vector3.ZERO
var _camera_pivot_base_position := Vector3.ZERO
var _snapshot_sequence := 0
var _last_received_sequence := -1
var _remote_snapshots: Array[Dictionary] = []
var _snapshot_underruns := 0
var _underrun_counted := false
var _last_snapshot_position := Vector3.ZERO
var _last_snapshot_velocity := Vector3.ZERO
var _last_snapshot_yaw := 0.0
var _last_snapshot_pitch := 0.0
var _last_snapshot_time := 0.0
var _last_snapshot_input_ack := 0
var _remote_muzzle_flash: MeshInstance3D
var _remote_fire_audio: AudioStreamPlayer3D
var _remote_flash_left := 0.0
var remote_fire_events := 0
@onready var camera_pivot: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var rifle: Node = $Head/Camera3D/Rifle

func configure_network(peer_id: int, use_network: bool, team: int = 0) -> void:
	peer_identifier = peer_id
	networked = use_network
	team_id = clampi(team, 0, 1)

func _ready() -> void:
	_body_capsule = $CollisionShape3D.shape.duplicate() as CapsuleShape3D
	$CollisionShape3D.shape = _body_capsule
	_body_hit_capsule = $BodyHitbox/CollisionShape3D.shape.duplicate() as CapsuleShape3D
	$BodyHitbox/CollisionShape3D.shape = _body_hit_capsule
	floor_snap_length = 0.55
	floor_max_angle = deg_to_rad(48.0)
	_camera_pivot_base_position = camera_pivot.position
	local_control = not networked or peer_identifier == multiplayer.get_unique_id()
	if local_control:
		_configure_controller_input_map()
	add_to_group("player_%d" % peer_identifier)
	if local_control:
		add_to_group("player")
		camera.current = true
		if _should_show_mobile_controls():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			var mobile_layer := MobileControlsScene.instantiate()
			add_child(mobile_layer)
			mobile_controls = mobile_layer.get_node("Controls")
			mobile_controls.look_dragged.connect(_on_mobile_look)
			mobile_controls.jump_requested.connect(_on_mobile_jump)
			mobile_controls.crouch_requested.connect(func(): _crouch_pressed = true)
			mobile_controls.prone_requested.connect(func(): _prone_pressed = true)
			mobile_controls.reload_requested.connect(_on_mobile_reload)
			mobile_controls.fullscreen_requested.connect(func(): get_tree().call_group("game_root", "toggle_fullscreen"))
			mobile_controls.pause_requested.connect(toggle_pause)
		elif not NetworkManager.dedicated:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if get_tree().get_first_node_in_group("hud") == null:
			var hud := CanvasLayer.new()
			hud.set_script(preload("res://scripts/ui/hud.gd"))
			get_tree().current_scene.add_child(hud)
		if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
			Input.joy_connection_changed.connect(_on_joy_connection_changed)
		for device_id in Input.get_connected_joypads():
			_notify_controller("Controller connected: %s" % Input.get_joy_name(device_id))
	else:
		camera.current = false
		camera_pivot.visible = false
		_build_remote_visual()

func _build_remote_visual() -> void:
	var uniform := _material(Color("#6a776c"))
	var armor := _material(Color("#348ed1") if team_id == 0 else Color("#cc4d46"))
	var helmet := _material(Color("#48524c"))
	_visual_box("Torso", Vector3(0,1.05,0), Vector3(0.68,0.85,0.38), uniform)
	_visual_box("Armor", Vector3(0,1.12,-0.205), Vector3(0.42,0.48,0.045), armor)
	_visual_box("Head", Vector3(0,1.75,0), Vector3(0.42,0.42,0.4), armor)
	_visual_box("Helmet", Vector3(0,1.96,0), Vector3(0.48,0.18,0.46), helmet)
	for side in [-1.0, 1.0]:
		_visual_box("Arm", Vector3(side*0.48,1.08,0), Vector3(0.22,0.78,0.25), uniform)
		_visual_box("Leg", Vector3(side*0.19,0.42,0), Vector3(0.25,0.78,0.3), helmet)
	_visual_box("RemoteRifle", Vector3(0.28,1.12,-0.42), Vector3(0.16,0.17,0.7), _material(Color("#303536")))
	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.022
	flash_mesh.height = 0.05
	_remote_muzzle_flash = MeshInstance3D.new()
	_remote_muzzle_flash.name = "RemoteMuzzleFlash"
	_remote_muzzle_flash.mesh = flash_mesh
	_remote_muzzle_flash.position = Vector3(0.28,1.12,-0.81)
	var flash_material := StandardMaterial3D.new()
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.albedo_color = Color(1.0,0.78,0.42)
	flash_material.emission_enabled = true
	flash_material.emission = Color(1.0,0.52,0.18)
	flash_material.emission_energy_multiplier = 1.8
	_remote_muzzle_flash.material_override = flash_material
	_remote_muzzle_flash.visible = false
	add_child(_remote_muzzle_flash)
	_remote_fire_audio = AudioStreamPlayer3D.new()
	_remote_fire_audio.name = "RemoteFireAudio"
	_remote_fire_audio.stream = preload("res://assets/weapons/audio/fire/ak47_close.ogg")
	_remote_fire_audio.volume_db = -5.0
	_remote_fire_audio.max_distance = 55.0
	_remote_fire_audio.unit_size = 8.0
	_remote_fire_audio.position = Vector3(0.0,1.4,0.0)
	add_child(_remote_fire_audio)

func show_remote_weapon_fire() -> void:
	if local_control or _remote_muzzle_flash == null:
		return
	remote_fire_events += 1
	_remote_flash_left = 0.07
	_remote_muzzle_flash.visible = true
	_remote_fire_audio.play()

func _visual_box(label: String, local_pos: Vector3, size: Vector3, material: Material) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = local_pos
	mesh.material_override = material
	mesh.name = label
	add_child(mesh)

func _material(color: Color) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.roughness = 0.82
	return result

func _input(event: InputEvent) -> void:
	if not local_control:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if not gameplay_suspended and not is_dead:
			if event.keycode in [KEY_C, KEY_CTRL]:
				_crouch_pressed = true
			elif event.keycode == KEY_Z:
				_prone_pressed = true
		if event.keycode == KEY_E and not gameplay_suspended and not is_dead:
			NetworkManager.request_nearest_pickup_for_local()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_P:
			toggle_pause()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F11:
			get_tree().call_group("game_root", "toggle_fullscreen")
			get_viewport().set_input_as_handled()
			return
	if event is InputEventJoypadButton and event.pressed and not gameplay_suspended and not is_dead:
		if event.button_index == JOY_BUTTON_RIGHT_STICK:
			_crouch_pressed = true
		elif event.button_index == JOY_BUTTON_DPAD_DOWN:
			_prone_pressed = true
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X and not gameplay_suspended and not is_dead:
		NetworkManager.request_nearest_pickup_for_local()
		get_viewport().set_input_as_handled()
		return
	# Touch browsers synthesize mouse motion for each finger; touch owns mobile look.
	if mobile_controls != null and (event is InputEventMouseMotion or event is InputEventMouseButton):
		return
	if gameplay_suspended or is_dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		var max_pitch := deg_to_rad(max_look_angle_degrees)
		pitch = clampf(pitch - event.relative.y * mouse_sensitivity, -max_pitch, max_pitch)
		camera_pivot.rotation.x = pitch
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var game_root := get_tree().get_first_node_in_group("game_root")
		if game_root and game_root.is_multiplayer_menu_open():
			return
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	fire_clock = maxf(0.0, fire_clock - delta)
	if local_control and Input.is_action_just_pressed("pause"):
		toggle_pause()
	if not local_control and not multiplayer.is_server():
		return
	if networked and local_control and not multiplayer.is_server():
		_reconcile_pending_authoritative_state()
	var movement := Vector2.ZERO
	var jumping := false
	var sprinting := false
	var yaw := rotation.y
	var wanted_pitch := pitch
	var stance_request: int = network_stance
	if local_control:
		movement = Input.get_vector("move_left", "move_right", "move_forward", "move_backward", controller_stick_deadzone)
		if mobile_controls != null:
			movement = (movement + mobile_controls.movement).limit_length(1.0)
			mobile_controls.set_debug_movement(movement)
		if gameplay_suspended or is_dead:
			movement = Vector2.ZERO
		jumping = (Input.is_action_just_pressed("jump") or _mobile_jump_requested) and not gameplay_suspended and not is_dead
		_mobile_jump_requested = false
		sprinting = not gameplay_suspended and not is_dead and (Input.is_action_pressed("sprint") or (mobile_controls != null and mobile_controls.sprint_held and movement.length_squared() > 0.01))
		yaw = rotation.y
		wanted_pitch = pitch
		_update_stance_request(delta, sprinting, jumping)
		stance_request = _requested_stance
		if networked and not multiplayer.is_server():
			_send_movement_command(movement, yaw, wanted_pitch, jumping, sprinting, delta, stance_request)
		if not gameplay_suspended and not is_dead and Input.is_action_just_pressed("reload"):
			_request_reload()
		var mouse_fire := mobile_controls == null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		var touch_fire: bool = false
		if mobile_controls != null:
			touch_fire = mobile_controls.fire_held
		var controller_fire := Input.is_action_pressed("fire")
		if fire_clock <= 0.0 and not gameplay_suspended and not is_dead and not rifle.busy and (mouse_fire or touch_fire or controller_fire):
			fire_clock = rifle.fire_interval
			if rifle.ammo <= 0:
				rifle.play_empty_feedback()
			elif networked:
				if multiplayer.is_server():
					NetworkManager.process_authoritative_fire(peer_identifier)
				elif rifle.predict_network_shot():
					var shot_direction := -camera.global_transform.basis.z.normalized()
					NetworkManager.request_fire.rpc_id(1, shot_direction)
			else:
				rifle.shoot()

	else:
		movement = network_movement
		jumping = network_jump
		sprinting = network_sprint
		yaw = network_yaw
		wanted_pitch = network_pitch
		# A jump edge must survive if several RPCs arrive before one physics tick.
		network_jump = false
	if networked and local_control and not multiplayer.is_server():
		_predicted_physics_ticks += 1
	if is_dead:
		velocity = Vector3.ZERO
		return
	_simulate_movement(movement, yaw, wanted_pitch, jumping, sprinting, delta, stance_request)

	if networked and multiplayer.is_server():
		snapshot_clock += delta
		if snapshot_clock >= SNAPSHOT_INTERVAL:
			snapshot_clock = 0.0
			var now := Time.get_ticks_msec() / 1000.0
			var changed := global_position.distance_squared_to(_last_snapshot_position) > 0.0004 or velocity.distance_squared_to(_last_snapshot_velocity) > 0.01 or absf(wrapf(rotation.y - _last_snapshot_yaw, -PI, PI)) > 0.002 or absf(pitch - _last_snapshot_pitch) > 0.002 or network_input_sequence != _last_snapshot_input_ack or stance != _last_sent_stance
			if changed or now - _last_snapshot_time >= 0.5:
				_snapshot_sequence += 1
				var transport := multiplayer.multiplayer_peer as WebSocketMultiplayerPeer
				if transport:
					for recipient in multiplayer.get_peers():
						var socket := transport.get_peer(recipient)
						if socket and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
							NetworkManager.replicate_player_state.rpc_id(recipient, peer_identifier, global_position, velocity, rotation.y, pitch, network_input_sequence, _snapshot_sequence, stance, _slide_remaining, _slide_direction, _slide_latched)
				NetworkManager.note_snapshot_sent()
				_last_snapshot_position = global_position
				_last_snapshot_velocity = velocity
				_last_snapshot_yaw = rotation.y
				_last_snapshot_pitch = pitch
				_last_snapshot_input_ack = network_input_sequence
				_last_sent_stance = stance
				_last_snapshot_time = now

func _update_stance_request(delta: float, sprinting: bool, jumping: bool) -> void:
	if gameplay_suspended or is_dead:
		_crouch_pressed = false
		_prone_pressed = false
		return
	_slide_request_left = maxf(0.0, _slide_request_left - delta)
	if _requested_stance == Stance.SLIDE and _slide_request_left <= 0.0:
		_requested_stance = Stance.STAND
	if _prone_pressed:
		_requested_stance = Stance.STAND if _requested_stance == Stance.PRONE else Stance.PRONE
	elif _crouch_pressed:
		var horizontal_speed := Vector2(velocity.x, velocity.z).length()
		if sprinting and stance == Stance.STAND and is_on_floor() and horizontal_speed >= WALK_SPEED:
			_requested_stance = Stance.SLIDE
			_slide_request_left = SLIDE_DURATION
		else:
			_requested_stance = Stance.STAND if _requested_stance == Stance.CROUCH else Stance.CROUCH
	if jumping and _requested_stance != Stance.STAND:
		_requested_stance = Stance.STAND
	_crouch_pressed = false
	_prone_pressed = false

func _stance_height(value: int) -> float:
	if value == Stance.PRONE:
		return PRONE_HEIGHT
	if value in [Stance.CROUCH, Stance.SLIDE]:
		return CROUCH_HEIGHT
	return STAND_HEIGHT

func _can_fit_height(height: float) -> bool:
	if not is_inside_tree():
		return false
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.375
	capsule.height = height - 0.025
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = Transform3D(global_basis.orthonormalized(), global_position + Vector3.UP * (height * 0.5 + 0.01))
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func _apply_stance(value: int, force := false) -> void:
	if value == stance:
		return
	var height := _stance_height(value)
	if not force and height > _stance_height(stance) and not _can_fit_height(height):
		return
	stance = value
	_body_capsule.height = height
	$CollisionShape3D.position.y = height * 0.5
	var ratio := height / STAND_HEIGHT
	_body_hit_capsule.height = maxf(0.64, 1.25 * ratio)
	$BodyHitbox/CollisionShape3D.position.y = ratio
	$HeadHitbox/CollisionShape3D.position.y = 1.75 * ratio
	stance_changed.emit(stance)

func _update_simulated_stance(request: int, delta: float) -> void:
	if request != Stance.SLIDE:
		_slide_latched = false
	if request == Stance.SLIDE and not _slide_latched:
		_slide_latched = true
		var horizontal := Vector3(velocity.x, 0.0, velocity.z)
		if stance == Stance.STAND and is_on_floor() and horizontal.length() >= WALK_SPEED:
			_slide_remaining = SLIDE_DURATION
			_slide_direction = horizontal.normalized()
			_apply_stance(Stance.SLIDE)
	if stance == Stance.SLIDE:
		_slide_remaining = maxf(0.0, _slide_remaining - delta)
		if _slide_remaining > 0.0 and request == Stance.SLIDE and is_on_floor():
			return
		_apply_stance(Stance.CROUCH)
		_slide_remaining = 0.0
	var target := Stance.CROUCH if request == Stance.SLIDE else request
	_apply_stance(target)

func _move_with_steps(delta: float) -> void:
	# Step only from the ground, with room above and a walkable landing.
	var motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	var wall := KinematicCollision3D.new()
	if is_on_floor() and velocity.y <= 0.0 and motion.length_squared() > 0.000001 and test_move(global_transform, motion, wall):
		if wall.get_normal().dot(Vector3.UP) < cos(floor_max_angle):
			var up := Vector3.UP * STEP_HEIGHT
			var raised := global_transform.translated(up)
			if not test_move(global_transform, up) and not test_move(raised, motion):
				# Probe beyond the capsule's rounded edge to find the tread.
				# Commit only the requested horizontal movement.
				var probe := motion.normalized() * maxf(motion.length(), _body_capsule.radius * 1.15)
				var landing := KinematicCollision3D.new()
				if not test_move(raised, probe) and test_move(raised.translated(probe), Vector3.DOWN * (STEP_HEIGHT + 0.08), landing):
					var rise := STEP_HEIGHT + landing.get_travel().y
					if rise > 0.03 and landing.get_normal().dot(Vector3.UP) >= cos(floor_max_angle):
						global_position = raised.origin + motion + Vector3.UP * landing.get_travel().y
						velocity.y = 0.0
						return
	move_and_slide()

func _simulate_movement(movement: Vector2, yaw: float, wanted_pitch: float, jumping: bool, sprinting: bool, delta: float, stance_request: int) -> void:
	_update_simulated_stance(stance_request, delta)
	rotation.y = yaw
	pitch = wanted_pitch
	camera_pivot.rotation.x = pitch
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif jumping and stance == Stance.STAND:
		velocity.y = 8.0
	var direction := _movement_to_world(movement)
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	if stance == Stance.CROUCH:
		speed = WALK_SPEED * 0.48
	elif stance == Stance.PRONE:
		speed = WALK_SPEED * 0.23
	var horizontal_velocity := Vector2(velocity.x, velocity.z)
	var target_horizontal_velocity := Vector2(direction.x, direction.z) * speed
	var smoothing_rate := movement_deceleration if direction.length_squared() < 0.0001 else movement_acceleration
	horizontal_velocity = horizontal_velocity.move_toward(target_horizontal_velocity, smoothing_rate * delta)
	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.y
	if stance == Stance.SLIDE:
		var slide_speed := lerpf(4.0, 12.0, clampf(_slide_remaining / SLIDE_DURATION, 0.0, 1.0))
		velocity.x = _slide_direction.x * slide_speed
		velocity.z = _slide_direction.z * slide_speed
	_move_with_steps(delta)

func _configure_controller_input_map() -> void:
	var action_names := ["move_left", "move_right", "move_forward", "move_backward", "look_left", "look_right", "look_up", "look_down", "fire", "aim_down_sights", "jump", "reload", "sprint", "pause", "menu_up", "menu_down", "menu_left", "menu_right", "menu_accept", "menu_back"]
	for action_name in action_names:
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name, 0.18)
	_bind_controller_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_controller_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_controller_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_bind_controller_axis("move_backward", JOY_AXIS_LEFT_Y, 1.0)
	_bind_controller_axis("look_left", JOY_AXIS_RIGHT_X, -1.0)
	_bind_controller_axis("look_right", JOY_AXIS_RIGHT_X, 1.0)
	_bind_controller_axis("look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_bind_controller_axis("look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_bind_controller_axis("fire", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_bind_controller_axis("aim_down_sights", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_bind_controller_button("jump", JOY_BUTTON_A)
	_bind_controller_button("reload", JOY_BUTTON_B)
	_bind_controller_button("sprint", JOY_BUTTON_LEFT_STICK)
	_bind_controller_button("pause", JOY_BUTTON_START)
	_bind_controller_button("menu_accept", JOY_BUTTON_A)
	_bind_controller_button("menu_back", JOY_BUTTON_B)
	_bind_controller_button("menu_back", JOY_BUTTON_BACK)
	_bind_controller_button("menu_up", JOY_BUTTON_DPAD_UP)
	_bind_controller_button("menu_down", JOY_BUTTON_DPAD_DOWN)
	_bind_controller_button("menu_left", JOY_BUTTON_DPAD_LEFT)
	_bind_controller_button("menu_right", JOY_BUTTON_DPAD_RIGHT)

func _bind_controller_axis(action_name: String, axis: JoyAxis, direction: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = -1
	event.axis = axis
	event.axis_value = direction
	if not InputMap.action_has_event(action_name, event):
		InputMap.action_add_event(action_name, event)

func _bind_controller_button(action_name: String, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	if not InputMap.action_has_event(action_name, event):
		InputMap.action_add_event(action_name, event)

func _update_controller_look(delta: float) -> void:
	if not InputMap.has_action("look_left"):
		return
	var look := Input.get_vector("look_left", "look_right", "look_up", "look_down", controller_stick_deadzone)
	if look.length_squared() <= 0.0:
		return
	rotate_y(-look.x * controller_look_sensitivity * controller_horizontal_sensitivity * delta)
	var y_sign := -1.0 if controller_invert_y else 1.0
	pitch = clampf(pitch - look.y * y_sign * controller_look_sensitivity * controller_vertical_sensitivity * delta, -deg_to_rad(max_look_angle_degrees), deg_to_rad(max_look_angle_degrees))
	camera_pivot.rotation.x = pitch

func _on_joy_connection_changed(device_id: int, connected: bool) -> void:
	var device_name := Input.get_joy_name(device_id)
	_notify_controller("Controller connected: %s" % device_name if connected else "Controller disconnected")

func _notify_controller(message: String) -> void:
	get_tree().call_group("hud", "controller_notification", message)

func toggle_pause() -> void:
	if not local_control:
		return
	set_gameplay_suspended(not gameplay_suspended)

func set_gameplay_suspended(suspended: bool) -> void:
	if gameplay_suspended == suspended:
		return
	gameplay_suspended = suspended
	if mobile_controls != null:
		mobile_controls.set_gameplay_enabled(not suspended)
		mobile_controls.visible = not suspended
	get_tree().call_group("hud", "set_pause_visible", suspended)
	var touch_device := DisplayServer.is_touchscreen_available() or OS.get_name() in ["Android", "iOS"] or OS.has_feature("web_android") or OS.has_feature("web_ios")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if suspended or touch_device else Input.MOUSE_MODE_CAPTURED

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if local_control and not gameplay_suspended:
			set_gameplay_suspended(true)

func _movement_to_world(local_movement: Vector2) -> Vector3:
	# Player yaw is the camera's horizontal facing. Ignore Head pitch so looking
	# up or down never adds vertical movement. Transform the local input once.
	var horizontal_camera_basis := Basis(Vector3.UP, rotation.y)
	return horizontal_camera_basis * Vector3(local_movement.x, 0.0, local_movement.y)

func _should_show_mobile_controls() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.get_name() in ["Android", "iOS"]

func _on_mobile_look(rotation_delta: Vector2) -> void:
	rotate_y(-rotation_delta.x)
	var max_pitch := deg_to_rad(max_look_angle_degrees)
	pitch = clampf(pitch - rotation_delta.y, -max_pitch, max_pitch)
	camera_pivot.rotation.x = pitch

func _on_mobile_jump() -> void:
	_mobile_jump_requested = true

func _on_mobile_reload() -> void:
	if mobile_controls == null or mobile_controls.reload_feedback or rifle.busy:
		return
	if rifle.ammo >= rifle.MAGAZINE_CAPACITY or rifle.reserve <= 0:
		return
	if networked:
		if multiplayer.is_server():
			if NetworkManager.reload_tokens.has(peer_identifier):
				return
			rifle.begin_network_reload()
			NetworkManager._server_reload(peer_identifier)
		else:
			rifle.begin_network_reload()
			NetworkManager.request_reload.rpc_id(1)
	else:
		if rifle.busy:
			return
		rifle.reload()
	mobile_controls.begin_reload_feedback(2.0)

func _request_reload() -> void:
	if rifle.busy or rifle.ammo >= rifle.MAGAZINE_CAPACITY or rifle.reserve <= 0:
		return
	if networked:
		rifle.begin_network_reload()
		if multiplayer.is_server():
			NetworkManager._server_reload(peer_identifier)
		else:
			NetworkManager.request_reload.rpc_id(1)
	else:
		rifle.reload()

func set_server_input(movement: Vector2, yaw: float, wanted_pitch: float, jumping: bool, sprinting: bool, input_sequence: int, stance_request: int) -> void:
	network_stance = clampi(stance_request, Stance.STAND, Stance.SLIDE)
	network_movement = movement.limit_length(1.0)
	network_yaw = yaw
	network_pitch = wanted_pitch
	# Preserve a one-tick jump edge until the next authoritative physics step.
	network_jump = network_jump or jumping
	network_sprint = sprinting
	network_input_sequence = input_sequence

func _send_movement_command(movement: Vector2, yaw: float, wanted_pitch: float, jumping: bool, sprinting: bool, delta: float, stance_request: int) -> void:
	var sequence := _next_input_sequence
	_next_input_sequence += 1
	_pending_inputs.append({"sequence": sequence, "movement": movement, "yaw": yaw, "pitch": wanted_pitch, "jumping": jumping, "sprinting": sprinting, "stance": stance_request, "delta": delta})
	if _pending_inputs.size() > MAX_PENDING_INPUTS:
		_pending_inputs.pop_front()
		_prediction_overflow_count += 1
	NetworkManager.submit_movement.rpc_id(1, sequence, movement, yaw, wanted_pitch, jumping, sprinting, stance_request)
	NetworkManager.note_movement_sent()

func receive_authoritative_state(position: Vector3, authoritative_velocity: Vector3, yaw: float, wanted_pitch: float, input_ack: int, state_sequence: int, authoritative_stance: int, slide_remaining: float, slide_direction: Vector3, slide_latched: bool) -> void:
	if state_sequence <= _last_received_sequence:
		return
	_last_received_sequence = state_sequence
	target_position = position
	target_yaw = yaw
	target_pitch = wanted_pitch
	_latest_authoritative_position = position
	_latest_authoritative_velocity = authoritative_velocity
	if local_control:
		_pending_authoritative_state = {"position": position, "velocity": authoritative_velocity, "yaw": yaw, "pitch": wanted_pitch, "ack": input_ack, "stance": authoritative_stance, "slide_remaining": slide_remaining, "slide_direction": slide_direction, "slide_latched": slide_latched}
		return
	_apply_stance(authoritative_stance, true)
	var now := Time.get_ticks_usec() / 1000000.0
	if not _remote_snapshots.is_empty() and position.distance_to(_remote_snapshots.back().position) > 8.0:
		_remote_snapshots.clear()
		global_position = position
		rotation.y = yaw
	_remote_snapshots.append({"time": now, "position": position, "velocity": authoritative_velocity, "yaw": yaw, "pitch": wanted_pitch})
	while _remote_snapshots.size() > 12:
		_remote_snapshots.pop_front()

func _process(delta: float) -> void:
	if local_control:
		var desired_height := 1.55 * _stance_height(stance) / STAND_HEIGHT
		_view_height = move_toward(_view_height, desired_height, delta * 5.0)
		camera_pivot.position = _camera_pivot_base_position + Vector3.UP * (_view_height - 1.55)
	if local_control and not gameplay_suspended and not is_dead:
		_update_controller_look(delta)
		rifle.set_aiming(Input.is_action_pressed("aim_down_sights"))
	elif local_control:
		rifle.set_aiming(false)
	if _remote_flash_left > 0.0:
		_remote_flash_left = maxf(0.0, _remote_flash_left - delta)
		if is_instance_valid(_remote_muzzle_flash):
			_remote_muzzle_flash.visible = _remote_flash_left > 0.0
	if networked and not multiplayer.is_server():
		if local_control:
			_visual_reconciliation_offset *= exp(-delta * 14.0)
			camera_pivot.position = _camera_pivot_base_position + Vector3.UP * (_view_height - 1.55) + global_basis.inverse() * _visual_reconciliation_offset
			return
		if _remote_snapshots.size() < 2:
			return
		var render_time := Time.get_ticks_usec() / 1000000.0 - INTERPOLATION_DELAY
		while _remote_snapshots.size() > 2 and _remote_snapshots[1].time <= render_time:
			_remote_snapshots.pop_front()
		var first: Dictionary = _remote_snapshots[0]
		var second: Dictionary = _remote_snapshots[1]
		var span: float = maxf(0.0001, second.time - first.time)
		var blend := clampf((render_time - first.time) / span, 0.0, 1.0)
		global_position = first.position.lerp(second.position, blend)
		rotation.y = lerp_angle(first.yaw, second.yaw, blend)
		if render_time > second.time and not _underrun_counted:
			_snapshot_underruns += 1
			_underrun_counted = true
		elif render_time <= second.time:
			_underrun_counted = false

func _reconcile_pending_authoritative_state() -> void:
	if _pending_authoritative_state.is_empty():
		return
	var state := _pending_authoritative_state
	_pending_authoritative_state = {}
	var predicted_position := global_position
	var predicted_velocity := velocity
	var local_yaw := rotation.y
	var local_pitch := pitch
	var authoritative_position: Vector3 = state.position
	var authoritative_velocity: Vector3 = state.velocity
	var acknowledged := clampi(int(state.ack), _last_acknowledged_input_sequence, _next_input_sequence - 1)
	_last_acknowledged_input_sequence = acknowledged
	_latest_velocity_correction = predicted_velocity.distance_to(authoritative_velocity)
	var teleport := authoritative_position.distance_to(global_position) > 8.0
	global_position = authoritative_position
	velocity = authoritative_velocity
	_apply_stance(int(state.stance), true)
	_slide_remaining = float(state.slide_remaining)
	_slide_direction = state.slide_direction
	_slide_latched = bool(state.slide_latched)
	if teleport:
		_pending_inputs.clear()
		_visual_reconciliation_offset = Vector3.ZERO
		_latest_position_correction = predicted_position.distance_to(authoritative_position)
		_reconciliation_count += 1
		rotation.y = local_yaw
		pitch = local_pitch
		camera_pivot.rotation.x = pitch
		return

	rotation.y = state.yaw
	pitch = state.pitch
	var first_unacknowledged := 0
	while first_unacknowledged < _pending_inputs.size() and int(_pending_inputs[first_unacknowledged].sequence) <= acknowledged:
		first_unacknowledged += 1
	for i in first_unacknowledged:
		_pending_inputs.pop_front()
	for input_frame in _pending_inputs:
		_simulate_movement(input_frame.movement, input_frame.yaw, input_frame.pitch, input_frame.jumping, input_frame.sprinting, input_frame.delta, input_frame.stance)
	rotation.y = local_yaw
	pitch = local_pitch
	camera_pivot.rotation.x = pitch
	var correction := predicted_position - global_position
	_latest_position_correction = correction.length()
	if correction.length() <= 2.0:
		_visual_reconciliation_offset = (_visual_reconciliation_offset + correction).limit_length(MAX_VISUAL_CORRECTION)
	else:
		_visual_reconciliation_offset = Vector3.ZERO
	_reconciliation_count += 1

func apply_damage(amount: int, _hit_zone: String = "body") -> int:
	if networked and not multiplayer.is_server():
		return health
	if amount <= 0 or is_dead or health <= 0:
		return health
	health = maxi(0, health - amount)
	health_changed.emit(health)
	if health == 0:
		_enter_dead_state()
	return health

func set_authoritative_health(value: int) -> void:
	var new_health := clampi(value, 0, 100)
	if new_health == health:
		return
	health = new_health
	health_changed.emit(health)
	if health == 0:
		_enter_dead_state()
	elif is_dead:
		is_dead = false
		$BodyHitbox.collision_layer = 2
		$HeadHitbox.collision_layer = 2

func _enter_dead_state() -> void:
	if is_dead:
		return
	is_dead = true
	velocity = Vector3.ZERO
	$BodyHitbox.collision_layer = 0
	$HeadHitbox.collision_layer = 0
	died.emit()
	if local_control:
		get_tree().call_group("hud", "show_death_notice")

func set_dead_state() -> void:
	if is_dead:
		return
	_enter_dead_state()

func respawn_at(spawn_position: Vector3, magazine: int, reserve: int) -> void:
	global_position = spawn_position
	target_position = spawn_position
	velocity = Vector3.ZERO
	health = 100
	is_dead = false
	gameplay_suspended = false
	_requested_stance = Stance.STAND
	network_stance = Stance.STAND
	_slide_remaining = 0.0
	_slide_latched = false
	_apply_stance(Stance.STAND, true)
	_body_hitbox_enabled(true)
	rotation.y = atan2(-spawn_position.x, -spawn_position.z)
	pitch = 0.0
	camera_pivot.rotation.x = 0.0
	target_yaw = rotation.y
	network_yaw = rotation.y
	network_pitch = 0.0
	_pending_inputs.clear()
	_visual_reconciliation_offset = Vector3.ZERO
	rifle.reset_for_respawn(magazine, reserve)
	health_changed.emit(health)
	if local_control:
		get_tree().call_group("hud", "clear_death_notice")

func _body_hitbox_enabled(enabled: bool) -> void:
	$BodyHitbox.collision_layer = 2 if enabled else 0
	$HeadHitbox.collision_layer = 2 if enabled else 0

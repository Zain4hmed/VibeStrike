extends CanvasLayer

const MODEL = preload("res://assets/victory/victory.glb")
@onready var player: CharacterBody3D = get_parent()
@onready var gun = player.get_node("Head/Camera3D/Rifle")
const RACK := Vector3(-23,0.83,8)
var switch_button := Button.new()
var waiting := false
var pickup: Node3D
var smg: Node3D
var prompt := Label.new()
var rounds := [Vector2i.ZERO, Vector2i(30, 90)]
var slot := 0
var original_rate: float
var pad := -1
var hit_sound := AudioStreamPlayer.new()

func _ready() -> void:
	original_rate = gun.fire_rate_rpm
	hit_sound.stream = preload("res://assets/audio/undead/snap.ogg")
	hit_sound.max_polyphony = 4
	add_child(hit_sound)
	gun.hit_confirmed.connect(_confirm_hit)
	pickup = MODEL.instantiate()
	player.add_child(pickup)
	pickup.top_level = true
	pickup.global_position = Vector3(0,0.74,24) if player.get_parent().active_map_id == "forgotten" else RACK
	pickup.rotation.y = player.rotation.y + PI / 2
	pickup.scale = Vector3.ONE * 0.55
	var tag := Label3D.new()
	tag.text = "VICTORY SMG"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 0.85
	tag.font_size = 64
	tag.visibility_range_end = 18
	tag.modulate = Color("#ffd576")
	pickup.add_child(tag)
	add_child(switch_button)
	switch_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	switch_button.offset_left = -100
	switch_button.offset_right = 100
	switch_button.offset_top = -145
	switch_button.offset_bottom = -96
	switch_button.focus_mode = Control.FOCUS_NONE
	switch_button.pressed.connect(_touch_slot)
	switch_button.hide()
	add_child(prompt)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.offset_top = 65
	prompt.add_theme_constant_override("outline_size", 6)
	prompt.add_theme_color_override("font_outline_color", Color.BLACK)

func _confirm_hit(killed: bool) -> void:
	hit_sound.pitch_scale = 0.72 if killed else randf_range(1.15, 1.35)
	hit_sound.volume_db = -5 if killed else -10
	hit_sound.play()
	if pad >= 0 and Input.get_connected_joypads().has(pad):
		Input.start_joy_vibration(pad, 0.28, 0.55 if killed else 0.18, 0.09 if killed else 0.045)

func _physics_process(_delta: float) -> void:
	if player.is_dead or player.gameplay_suspended or gun.busy:
		return
	if not waiting and gun.ammo == 0 and gun.reserve > 0:
		player._request_reload()

func _near() -> bool:
	return is_instance_valid(pickup) and player.global_position.distance_to(pickup.global_position) < 2.4

func _process(delta: float) -> void:
	switch_button.visible = player.local_control and (DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios")) and not player.is_dead and not player.gameplay_suspended and (smg!=null or _near())
	switch_button.text = ("Swap to SMG" if slot==0 else "Swap to pistol") if smg else "Pick up SMG"
	if not smg:
		prompt.text = "[E / X]  Pick up Victory SMG" if _near() else ""
		return
	if slot == 1:
		_follow_hands(delta)

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > 0.45:
		pad = event.device
	elif event is InputEventKey or event is InputEventMouseButton:
		pad = -1
	var use_key:bool = event is InputEventKey and event.keycode == KEY_E and not event.echo
	var use_pad:bool = event is InputEventJoypadButton and event.button_index == JOY_BUTTON_X
	if use_key or use_pad:
		var village := get_tree().get_first_node_in_group("village_actions")
		if village and village.interact(event.pressed):
			get_viewport().set_input_as_handled()
			return
	if gun.busy or player.gameplay_suspended or player.is_dead:
		return
	var collect := false
	var next := -1
	if event is InputEventKey and event.pressed and not event.echo:
		collect = event.keycode == KEY_E
		if event.keycode in [KEY_1, KEY_2]:
			next = 0 if event.keycode == KEY_1 else 1
	elif event is InputEventJoypadButton and event.pressed:
		collect = event.button_index == JOY_BUTTON_X
		if event.button_index == JOY_BUTTON_Y:
			next = 1 - slot
	if collect and _near():
		get_viewport().set_input_as_handled()
		_select(1)
	elif smg and next >= 0:
		get_viewport().set_input_as_handled()
		_select(next)

func _touch_slot() -> void:
	if not gun.busy and not player.gameplay_suspended and not player.is_dead:
		_select(1-slot)

func _select(next:int) -> void:
	if waiting or next==slot: return
	if player.networked:
		waiting = true
		NetworkManager.select_weapon.rpc_id(1,next)
	else:
		accept_slot(next,rounds[next])

func accept_slot(next:int, ammo:Vector2i) -> void:
	waiting = false
	if next<0: return
	if next==1 and not smg:
		smg = pickup
		pickup = null
		smg.get_child(-1).queue_free()
		smg.reparent(gun.weapon_pivot, false)
		smg.top_level = false
		_prepare_smg()
		prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		prompt.offset_top = -100
	rounds[next] = ammo
	_equip(next)

func _equip(next: int) -> void:
	rounds[slot] = Vector2i(gun.ammo, gun.reserve)
	if next == slot:
		return
	slot = next
	previous_ammo = rounds[slot].x
	hands.visible = slot == 1
	for i in channels.size():
		channels[i].stream = sounds[i] if slot == 1 else pistol_audio[i]
	if slot == 1:
		_follow_hands(0.0)
	gun.model_root.visible = slot == 0
	smg.visible = slot == 1
	gun.fire_rate_rpm = original_rate if slot == 0 else 850.0
	gun.set_network_ammo(rounds[slot].x, rounds[slot].y)
	prompt.text = ("[1 PISTOL]     2 SMG" if slot == 0 else "1 PISTOL     [2 SMG]") + "     Y  Switch"

# Read the original animation, but pose only the SMG skeleton.
var arm_rig := Skeleton3D.new()
var wrist: int
var elbow: int
var support_weight := 1.0
var hands := Node3D.new()
var rig: Skeleton3D
var grip: int
var magazine: int
var magazine_parts: Array[Node3D] = []
var bolts: Array[Node3D] = []
var pistol_audio: Array[AudioStream] = []
var sounds: Array[AudioStream] = []
var channels: Array[AudioStreamPlayer3D] = []
var casing := AudioStreamPlayer.new()
var previous_ammo := 0
var kick := 0.0

func _prepare_smg() -> void:
	gun.weapon_pivot.add_child(hands)
	rig = gun.model_root.find_child("Skeleton3D", true, false)
	hands.add_child(arm_rig)
	for i in rig.get_bone_count():
		arm_rig.add_bone(rig.get_bone_name(i))
		arm_rig.set_bone_parent(i, rig.get_bone_parent(i))
		arm_rig.set_bone_rest(i, rig.get_bone_rest(i))
	wrist = rig.find_bone("j_wrist_le_035")
	elbow = rig.find_bone("j_elbow_le_032")
	grip = rig.find_bone("tag_pistol_offset_03")
	magazine = rig.find_bone("j_mag1_015")
	for part in ["Object_21", "Object_22", "Object_24"]:
		var source := gun.model_root.find_child(part, true, false) as MeshInstance3D
		var mesh := MeshInstance3D.new()
		hands.add_child(mesh)
		mesh.mesh = source.mesh
		mesh.skin = source.skin
		mesh.skeleton = mesh.get_path_to(arm_rig)
		mesh.global_transform = source.global_transform
		mesh.custom_aabb = AABB(Vector3(-5,-5,-5), Vector3(10,10,10))
	for part in smg.find_children("*", "MeshInstance3D", true, false):
		if part.name.begins_with("Victory_Magazine_") or part.name.begins_with("Victory_MagFull_"):
			magazine_parts.append(part)
		elif part.name in ["Victory_Bolt_Block", "Victory_Upper_BoltCarrier"]:
			bolts.append(part)
	channels = [gun.fire_audio, gun.reload_audio, gun.insert_audio, gun.bolt_audio, gun.empty_audio]
	for channel in channels:
		pistol_audio.append(channel.stream)
	sounds = [_variants("fire"), _sound("reload_mag_out"), _sound("reload_mag_in"), _sound("bolt_rack"), _sound("dry_fire")]
	casing.stream = _variants("casing_drop")
	casing.volume_db = -15
	casing.max_polyphony = 5
	add_child(casing)
	gun.ammo_changed.connect(_ammo_changed)
	process_priority = 10

func _sound(key: String) -> AudioStream:
	return load("res://assets/victory/audio/" + key + ".wav")

func _variants(key: String) -> AudioStreamRandomizer:
	var pool := AudioStreamRandomizer.new()
	for i in range(1, 4 if key == "fire" else 3):
		pool.add_stream(-1, _sound(key + "_0" + str(i)))
	return pool

func _ammo_changed(count: int, _reserve: int) -> void:
	if slot == 1 and count < previous_ammo:
		kick = 0.08
		get_tree().create_timer(0.32).timeout.connect(_drop_casing)
	previous_ammo = count

func _drop_casing() -> void:
	if slot == 1:
		casing.play()

func _follow_hands(delta: float) -> void:
	var frame := rig.global_transform * rig.get_bone_global_pose(grip)
	# The attachment's X axis points down the barrel and Z points up.
	var axes := Basis(-frame.basis.y, frame.basis.z, -frame.basis.x).orthonormalized()
	var size := 0.92
	var mount := Transform3D(axes.scaled(Vector3.ONE * size), frame.origin)
	smg.global_transform = mount.translated_local(Vector3(0, -0.35, -0.15))
	_pose_arms(delta)
	var mag := rig.global_transform * rig.get_bone_global_pose(magazine)
	var travel := mount.affine_inverse() * mag.origin - Vector3(0, -0.0885, 0.0313)
	for part in magazine_parts:
		part.position = travel if gun.busy else Vector3.ZERO
	kick = move_toward(kick, 0.0, delta)
	for bolt in bolts:
		bolt.position.z = kick


func _pose_arms(delta: float) -> void:
	arm_rig.global_transform = rig.global_transform
	for i in rig.get_bone_count():
		arm_rig.set_bone_pose(i, rig.get_bone_pose(i))

	# Release the rail for the magazine swap, then settle back before idle.
	var reach := 1.0
	if gun.busy:
		var progress: float = 1.0 - gun._reload_visual_left / gun._reload_visual_duration
		reach = 1.0 - smoothstep(0.0, 0.12, progress) + smoothstep(0.82, 1.0, progress)
	support_weight = move_toward(support_weight, reach, delta * 9.0)
	var local := rig.global_transform.affine_inverse() * smg.global_transform
	var wrist_pose := rig.get_bone_global_pose(wrist)
	var elbow_pose := rig.get_bone_global_pose(elbow)
	var rail_rotation := Basis(Vector3.BACK, 0.62) * Basis(Vector3.RIGHT, 0.32)
	var turn := local.basis * rail_rotation * local.basis.inverse()
	var target := local * Vector3(-0.105, -0.117, -0.28)
	var offset := (target - wrist_pose.origin) * support_weight
	# Carry the elbow forward so the forearm retains its animated length.
	elbow_pose.origin += offset
	arm_rig.set_bone_global_pose(elbow, elbow_pose)
	wrist_pose.origin += offset
	wrist_pose.basis = Basis.IDENTITY.slerp(turn.orthonormalized(), support_weight) * wrist_pose.basis
	arm_rig.set_bone_global_pose(wrist, wrist_pose)

func _exit_tree() -> void:
	# Without a pickup these helpers never entered the scene tree.
	for helper in [arm_rig, hands, casing]:
		if is_instance_valid(helper) and helper.get_parent() == null:
			helper.free()

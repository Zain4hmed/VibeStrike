extends Node3D

signal ammo_changed(current: int, reserve: int)
signal reloading_changed(active: bool)
signal hit_confirmed(killed: bool)
signal empty_triggered
signal aim_changed(active: bool)

const MAGAZINE_CAPACITY := 30
const STARTING_RESERVE := 120
const RELOAD_DURATION := 2.0
const MAX_CASINGS := 6
const OPENFPS_ANIMATION_PREFIX := "attachment_vm_pi_papa320_mag_skeleton|"
const OPENFPS_IDLE := OPENFPS_ANIMATION_PREFIX + "idle"
const OPENFPS_DRAW := OPENFPS_ANIMATION_PREFIX + "draw_first"
const OPENFPS_FIRE_LAST := OPENFPS_ANIMATION_PREFIX + "fire_last"
const OPENFPS_RELOAD := OPENFPS_ANIMATION_PREFIX + "reload_empty"

@export_range(300.0, 900.0, 30.0) var fire_rate_rpm := 600.0
@export_range(0.0, 0.15, 0.005) var weapon_recoil_distance := 0.045
@export_range(0.0, 8.0, 0.25) var weapon_recoil_degrees := 2.5
@export_range(0.0, 2.0, 0.05) var camera_recoil_degrees := 0.42
@export_range(0.0, 0.5, 0.01) var camera_recoil_side_degrees := 0.08
@export_range(2.0, 20.0, 0.5) var recoil_recovery_speed := 9.0
@export_range(0.0, 0.1, 0.005) var muzzle_flash_duration := 0.055

var ammo: int = MAGAZINE_CAPACITY
var reserve: int = STARTING_RESERVE
var busy := false
var aiming := false
var fire_interval: float:
	get:
		return 60.0 / maxf(1.0, fire_rate_rpm)

@onready var weapon_pivot: Node3D = $WeaponPivot
@onready var model_root: Node3D = $WeaponPivot/PistolViewmodel
@onready var muzzle_marker: Marker3D = $WeaponPivot/Muzzle
@onready var ejection_marker: Marker3D = $WeaponPivot/EjectionPort
@onready var fire_audio: AudioStreamPlayer3D = $FireAudio
@onready var reload_audio: AudioStreamPlayer3D = $ReloadAudio
@onready var bolt_audio: AudioStreamPlayer3D = $BoltAudio
@onready var insert_audio: AudioStreamPlayer3D = $InsertAudio
@onready var empty_audio: AudioStreamPlayer3D = $EmptyAudio

var _muzzle_mesh: MeshInstance3D
var _muzzle_light: OmniLight3D
var _muzzle_particles: CPUParticles3D
var _animation_player: AnimationPlayer
var _camera: Camera3D
var _camera_base_rotation := Vector3.ZERO
var _pivot_base_position := Vector3.ZERO
var _pivot_base_rotation := Vector3.ZERO
var _muzzle_flash_left := 0.0
var _dry_fire_cooldown := 0.0
var _shot_cooldown := 0.0
var _weapon_kick := 0.0
var _weapon_kick_pitch := 0.0
var _camera_recoil_pitch := 0.0
var _camera_recoil_yaw := 0.0
var _reload_visual_left := 0.0
var _reload_visual_duration := RELOAD_DURATION
var _casings: Array[RigidBody3D] = []
var _sway_clock := 0.0
var _sway_weight := 0.0
var _player_body: CharacterBody3D
var _alternate_fire_clip := false
var _has_openfps_animation_rig := false
var _pistol_base_position := Vector3.ZERO

func _ready() -> void:
	_pivot_base_position = weapon_pivot.position
	_pivot_base_rotation = weapon_pivot.rotation
	_pistol_base_position = model_root.position
	_camera = get_parent() as Camera3D
	if _camera:
		_camera_base_rotation = _camera.rotation
		_player_body = _camera.get_parent().get_parent() as CharacterBody3D
	_animation_player = model_root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _animation_player:
		_has_openfps_animation_rig = _animation_player.has_animation(OPENFPS_IDLE) and _animation_player.has_animation(OPENFPS_RELOAD)
		if _animation_player.has_animation(OPENFPS_IDLE):
			var idle_animation: Animation = _animation_player.get_animation(OPENFPS_IDLE)
			idle_animation.loop_mode = Animation.LOOP_LINEAR
			_play_openfps_animation("draw_first")
	_build_muzzle_effects()
	get_viewport().size_changed.connect(_fit_viewmodel_to_viewport)
	_fit_viewmodel_to_viewport()
	ammo_changed.emit(ammo, reserve)

func _build_muzzle_effects() -> void:
	var flash_mesh := QuadMesh.new()
	flash_mesh.size = Vector2(0.085, 0.045)
	_muzzle_mesh = MeshInstance3D.new()
	_muzzle_mesh.name = "MuzzleFlashMesh"
	_muzzle_mesh.mesh = flash_mesh
	_muzzle_mesh.position.z = 0.008
	var flash_material := StandardMaterial3D.new()
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_material.albedo_texture = _make_muzzle_flash_texture()
	flash_material.albedo_color = Color(1.0, 0.86, 0.55, 0.95)
	flash_material.emission_enabled = true
	flash_material.emission = Color(1.0, 0.73, 0.31)
	flash_material.emission_energy_multiplier = 2.0
	_muzzle_mesh.material_override = flash_material
	_muzzle_mesh.visible = false
	muzzle_marker.add_child(_muzzle_mesh)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleFlashLight"
	_muzzle_light.light_color = Color(1.0, 0.72, 0.4)
	_muzzle_light.light_energy = 1.2
	_muzzle_light.omni_range = 1.15
	_muzzle_light.shadow_enabled = false
	_muzzle_light.visible = false
	muzzle_marker.add_child(_muzzle_light)

	_muzzle_particles = CPUParticles3D.new()
	_muzzle_particles.name = "MuzzleSparks"
	_muzzle_particles.amount = 3
	_muzzle_particles.lifetime = 0.085
	_muzzle_particles.one_shot = true
	_muzzle_particles.explosiveness = 1.0
	_muzzle_particles.direction = Vector3(0.0, 0.0, -1.0)
	_muzzle_particles.spread = 24.0
	_muzzle_particles.initial_velocity_min = 0.5
	_muzzle_particles.initial_velocity_max = 1.35
	_muzzle_particles.gravity = Vector3(0.0, -0.5, 0.0)
	_muzzle_particles.scale_amount_min = 0.008
	_muzzle_particles.scale_amount_max = 0.016
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.5
	spark_mesh.height = 1.0
	_muzzle_particles.mesh = spark_mesh
	_muzzle_particles.emitting = false
	muzzle_marker.add_child(_muzzle_particles)

func _make_muzzle_flash_texture() -> Texture2D:
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(32):
			var uv := Vector2((float(x) - 15.5) / 15.5, (float(y) - 15.5) / 15.5)
			var radius := sqrt(uv.x * uv.x + uv.y * uv.y)
			var alpha := clampf((1.0 - radius) * 3.8, 0.0, 1.0)
			var core := 1.0 - smoothstep(0.0, 0.72, radius)
			image.set_pixel(x, y, Color(1.0, 0.77 + core * 0.21, 0.34 + core * 0.58, alpha))
	return ImageTexture.create_from_image(image)

func _fit_viewmodel_to_viewport() -> void:
	if _camera == null or not is_instance_valid(_camera):
		return
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var aspect := viewport_size.x / viewport_size.y
	var depth := maxf(0.1, absf(position.z))
	var half_height := depth * tan(deg_to_rad(_camera.fov) * 0.5)
	var half_width := half_height * aspect
	position.x = clampf(half_width * 0.57, 0.12, 0.62)
	position.y = -half_height * 0.53

func _process(delta: float) -> void:
	_sway_clock += delta
	var movement_speed := _player_body.velocity.length() if is_instance_valid(_player_body) else 0.0
	_sway_weight = move_toward(_sway_weight, clampf(movement_speed / 5.5, 0.0, 1.0), delta * 2.5)
	_dry_fire_cooldown = maxf(0.0, _dry_fire_cooldown - delta)
	_shot_cooldown = maxf(0.0, _shot_cooldown - delta)
	_muzzle_flash_left = maxf(0.0, _muzzle_flash_left - delta)
	_muzzle_mesh.visible = _muzzle_flash_left > 0.0
	_muzzle_light.visible = _muzzle_flash_left > 0.0
	_weapon_kick = move_toward(_weapon_kick, 0.0, delta * 0.38)
	_weapon_kick_pitch = move_toward(_weapon_kick_pitch, 0.0, delta * 2.7)
	var sway := Vector3(sin(_sway_clock * 2.1) * 0.008, sin(_sway_clock * 4.2) * 0.006, 0.0) * _sway_weight
	var reload_progress := 0.0
	if _reload_visual_left > 0.0:
		_reload_visual_left = maxf(0.0, _reload_visual_left - delta)
		reload_progress = clampf(1.0 - _reload_visual_left / _reload_visual_duration, 0.0, 1.0)
	var reload_weight := 0.0 if _has_openfps_animation_rig else _reload_pose_weight(reload_progress)
	# Lower and cant the complete rifle/arms assembly during the magazine swap,
	# then return it smoothly to the ready pose. The model's own mag/bolt clips
	# continue to run on the weapon mesh at the reload beats below.
	var reload_settle := sin(reload_progress * TAU) * reload_weight
	var reload_offset := Vector3(0.025, -0.105, 0.018) * reload_weight
	reload_offset.x += reload_settle * 0.008
	reload_offset.y += absf(reload_settle) * 0.006
	var reload_rotation := Vector3(-0.11, 0.015, -0.17) * reload_weight
	weapon_pivot.position = _pivot_base_position + sway + Vector3(0.0, 0.0, _weapon_kick) + reload_offset
	weapon_pivot.rotation = _pivot_base_rotation + Vector3(_weapon_kick_pitch + sway.y * 0.35, 0.0, -sway.x * 0.5) + reload_rotation
	var recovery := exp(-recoil_recovery_speed * delta)
	_camera_recoil_pitch *= recovery
	_camera_recoil_yaw *= recovery
	if _camera:
		_camera.rotation = _camera_base_rotation + Vector3(_camera_recoil_pitch, _camera_recoil_yaw, 0.0)
		_camera.fov = move_toward(_camera.fov, 62.0 if aiming else 82.0, delta * 110.0)
		_fit_viewmodel_to_viewport()
	if aiming:
		model_root.position = _pistol_base_position + Vector3(-0.025, -0.005, 0.02)
	else:
		model_root.position = _pistol_base_position
	if _has_openfps_animation_rig and not busy and not _animation_player.is_playing():
		_play_openfps_animation("idle")
	for index in range(_casings.size() - 1, -1, -1):
		if not is_instance_valid(_casings[index]):
			_casings.remove_at(index)

func shoot() -> bool:
	if busy or _shot_cooldown > 0.0:
		return false
	if ammo <= 0:
		play_empty_feedback()
		return false
	play_fire_feedback()
	_shot_cooldown = fire_interval
	ammo -= 1
	ammo_changed.emit(ammo, reserve)
	_fire_hitscan()
	return true

func predict_network_shot() -> bool:
	if busy or ammo <= 0 or _shot_cooldown > 0.0:
		return false
	ammo -= 1
	_shot_cooldown = fire_interval
	ammo_changed.emit(ammo, reserve)
	play_fire_feedback()
	return true

func play_fire_feedback() -> void:
	if _has_openfps_animation_rig:
		var fire_clip := "fire1"
		if ammo <= 1:
			fire_clip = "fire_last"
		else:
			fire_clip = "fire2" if _alternate_fire_clip else "fire1"
			_alternate_fire_clip = not _alternate_fire_clip
		_play_openfps_animation(fire_clip, 2.5)
	fire_audio.play()
	_muzzle_flash_left = muzzle_flash_duration
	_muzzle_mesh.visible = true
	_muzzle_light.visible = true
	_muzzle_particles.restart()
	_muzzle_particles.emitting = true
	_weapon_kick = minf(weapon_recoil_distance, _weapon_kick + weapon_recoil_distance)
	_weapon_kick_pitch = minf(deg_to_rad(weapon_recoil_degrees), _weapon_kick_pitch + deg_to_rad(weapon_recoil_degrees))
	_camera_recoil_pitch = minf(deg_to_rad(4.5), _camera_recoil_pitch + deg_to_rad(camera_recoil_degrees))
	var side := -1.0 if randf() < 0.5 else 1.0
	_camera_recoil_yaw = clampf(_camera_recoil_yaw + deg_to_rad(camera_recoil_side_degrees) * side, deg_to_rad(-1.2), deg_to_rad(1.2))
	_eject_casing()

func play_empty_feedback() -> void:
	if _dry_fire_cooldown > 0.0 or busy:
		return
	_dry_fire_cooldown = 0.32
	empty_audio.play()
	empty_triggered.emit()

func _fire_hitscan() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var player := get_parent().get_parent().get_parent() as CollisionObject3D
	var query := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 110.0)
	query.collision_mask = 1 | 2
	query.collide_with_areas = true
	var excluded: Array[RID] = []
	if player:
		excluded.append(player.get_rid())
		for hitbox_name in ["BodyHitbox", "HeadHitbox"]:
			var hitbox := player.get_node_or_null(hitbox_name) as CollisionObject3D
			if hitbox:
				excluded.append(hitbox.get_rid())
	for dummy in get_tree().get_nodes_in_group("targets"):
		if dummy is CollisionObject3D:
			excluded.append(dummy.get_rid())
	query.exclude = excluded
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return
	var collider: Object = result.collider
	var hitbox := collider as Area3D
	var target: Object = hitbox.get_parent() if hitbox else collider
	if target != null and target.has_method("apply_damage"):
		var zone := "head" if hitbox and hitbox.name == "HeadHitbox" else "body"
		var damage := 50 if zone == "head" else 25
		var damaged := false
		if target.is_in_group("targets"):
			damaged = bool(target.active)
			target.apply_damage(damage, zone)
		else:
			var previous_health := int(target.health)
			var remaining_health: int = target.apply_damage(damage, zone)
			damaged = previous_health > remaining_health
		if damaged:
			hit_confirmed.emit(int(target.health) <= 0)
			ImpactEffects.spawn_player_hit(result.position, zone == "head")
			get_tree().call_group("hud", "show_damage_number", result.position, damage, zone == "head")
		return
	if hitbox != null or not collider is CollisionObject3D:
		return
	ImpactEffects.spawn_environment_hit(result.position, result.normal, ImpactEffects.classify_surface(collider))

func _eject_casing() -> void:
	while _casings.size() >= MAX_CASINGS:
		var oldest: RigidBody3D = _casings.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	var casing := RigidBody3D.new()
	casing.name = "EjectedCasing"
	casing.mass = 0.008
	casing.gravity_scale = 1.0
	casing.collision_layer = 0
	casing.collision_mask = 0
	casing.linear_damp = 0.25
	casing.angular_damp = 1.0
	var casing_mesh := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.012
	cylinder.bottom_radius = 0.012
	cylinder.height = 0.05
	casing_mesh.mesh = cylinder
	casing_mesh.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color("#bd873c")
	brass.metallic = 0.78
	brass.roughness = 0.28
	casing_mesh.material_override = brass
	casing.add_child(casing_mesh)
	get_tree().current_scene.add_child(casing)
	casing.global_transform = ejection_marker.global_transform
	casing.linear_velocity = ejection_marker.global_basis * Vector3(1.7, 1.0, 0.15)
	casing.angular_velocity = Vector3(randf_range(-14.0, 14.0), randf_range(-14.0, 14.0), randf_range(-14.0, 14.0))
	_casings.append(casing)
	get_tree().create_timer(2.2).timeout.connect(casing.queue_free)

func reload() -> void:
	_run_reload(RELOAD_DURATION, true)

func begin_network_reload(duration: float = RELOAD_DURATION) -> void:
	_run_reload(duration, false)

func _run_reload(duration: float, transfer_ammunition: bool) -> void:
	if busy or ammo >= MAGAZINE_CAPACITY or reserve <= 0:
		return
	var reload_duration := maxf(0.05, duration)
	busy = true
	reloading_changed.emit(true)
	_reload_visual_duration = reload_duration
	_reload_visual_left = reload_duration
	reload_audio.play()
	var has_pistol_reload := false
	if _has_openfps_animation_rig:
		var pistol_reload: Animation = _animation_player.get_animation(OPENFPS_RELOAD)
		has_pistol_reload = _play_openfps_animation("reload_empty", pistol_reload.length / reload_duration)
	if not has_pistol_reload:
		_play_mag_animation("open")
	await get_tree().create_timer(reload_duration * 0.45).timeout
	if not is_inside_tree():
		return
	if has_pistol_reload:
		insert_audio.play()
	else:
		_play_mag_animation("close")
	await get_tree().create_timer(reload_duration * 0.25).timeout
	if not is_inside_tree():
		return
	if not has_pistol_reload:
		_play_mag_animation("charge-open")
	bolt_audio.play()
	await get_tree().create_timer(reload_duration * 0.15).timeout
	if not is_inside_tree():
		return
	if not has_pistol_reload:
		_play_mag_animation("charge-close")
	await get_tree().create_timer(reload_duration * 0.15).timeout
	if not is_inside_tree():
		return
	if transfer_ammunition:
		var transferred := mini(MAGAZINE_CAPACITY - ammo, reserve)
		ammo += transferred
		reserve -= transferred
		ammo_changed.emit(ammo, reserve)
	busy = false
	reloading_changed.emit(false)
	if has_pistol_reload:
		_play_openfps_animation("idle")

func _play_openfps_animation(clip_name: String, custom_speed: float = 1.0) -> bool:
	if _animation_player == null:
		return false
	var animation_name := OPENFPS_ANIMATION_PREFIX + clip_name
	if not _animation_player.has_animation(animation_name):
		return false
	_animation_player.stop()
	_animation_player.play(animation_name, 0.04, maxf(custom_speed, 0.01))
	return true

func _reload_pose_weight(progress: float) -> float:
	var lower_weapon := smoothstep(0.0, 0.18, progress)
	var raise_weapon := 1.0 - smoothstep(0.78, 1.0, progress)
	return clampf(lower_weapon * raise_weapon, 0.0, 1.0)

func _play_mag_animation(animation_name: String) -> void:
	if _animation_player == null:
		return
	var requested := "magazine-" + animation_name
	if _animation_player.has_animation(requested):
		_animation_player.play(requested)
	elif _animation_player.has_animation(animation_name):
		_animation_player.play(animation_name)
	elif animation_name == "open" and _animation_player.has_animation("charge-open"):
		_animation_player.play("charge-open")
	elif animation_name == "close" and _animation_player.has_animation("charge-close"):
		_animation_player.play("charge-close")

func set_aiming(active: bool) -> void:
	if aiming == active:
		return
	aiming = active
	aim_changed.emit(active)

func finish_network_reload() -> void:
	if busy:
		busy = false
		_reload_visual_left = 0.0
		reloading_changed.emit(false)
		if _has_openfps_animation_rig:
			_play_openfps_animation("idle")

func set_network_ammo(magazine: int, reserve_count: int) -> void:
	ammo = clampi(magazine, 0, MAGAZINE_CAPACITY)
	reserve = maxi(0, reserve_count)
	ammo_changed.emit(ammo, reserve)

func reset_for_respawn(magazine: int = MAGAZINE_CAPACITY, reserve_count: int = STARTING_RESERVE) -> void:
	busy = false
	aiming = false
	_reload_visual_left = 0.0
	_shot_cooldown = 0.0
	_weapon_kick = 0.0
	_weapon_kick_pitch = 0.0
	weapon_pivot.position = _pivot_base_position
	weapon_pivot.rotation = _pivot_base_rotation
	model_root.position = _pistol_base_position
	if _has_openfps_animation_rig:
		_play_openfps_animation("idle")
	set_network_ammo(magazine, reserve_count)
	reloading_changed.emit(false)

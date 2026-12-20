extends CharacterBody3D

const MODEL = preload("res://assets/characters/skeleton_zombie/skeleton-zombie-mobile.glb")
const VARIANTS := {
	"zombie": preload("res://assets/characters/variants/zombie.glb"),
	"manthing": preload("res://assets/characters/variants/manthing.glb"),
	"monster__pickaxe_gilla": preload("res://assets/characters/variants/monster__pickaxe_gilla.glb"),
}
var kind := ""
var variant: Node3D
var gesture: Tween
var health := 75
var running := randf() < 0.72
var gait_time := randf_range(0.8, 2.5)
var pace := randf_range(1.15, 1.65)
var flash := 0.0
var recoil := Vector3.ZERO
var animation: AnimationPlayer
var surfaces: Array[MeshInstance3D] = []
var tint := StandardMaterial3D.new()
var hurt := 0.0
var swing := "ZombieSwipe"
var attack := 0.0
var contact := 0.0
var biting := false
var close_in := randf() < 0.45
var repath := 0.0
var path := PackedVector3Array()
var stride := "ZombieRun"
var landing := 0.0
var vaulting := false
var push_boards := randf() < 0.5
var player
var entry
var smash := 0.0
var swarm
var sounds := preload("res://scripts/environment/infected_audio.gd").new()

func _ready() -> void:
	add_child(sounds)
	add_to_group("infected")
	swarm = get_parent()
	player = swarm.player
	swarm.enemies.append(self)
	tree_exiting.connect(func(): swarm.enemies.erase(self), CONNECT_ONE_SHOT)
	collision_layer = 8
	collision_mask = 1 | 4 | 8
	floor_snap_length = 0.4
	floor_constant_speed = true
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.345
	capsule.height = 1.8
	_shape(self, capsule, 0.9)
	var body := CylinderShape3D.new()
	body.height = 1.53
	body.radius = 0.34
	_hitbox("BodyHitbox", body, 0.765)
	var head := SphereShape3D.new()
	head.radius = 0.22
	_hitbox("HeadHitbox", head, 1.71)
	var model:Node3D
	if kind.is_empty():
		model = MODEL.instantiate()
	else:
		variant = Node3D.new()
		add_child(variant)
		model = VARIANTS[kind].instantiate()
		var size:float = {"zombie":0.48,"manthing":0.89,"monster__pickaxe_gilla":0.79}[kind]
		model.scale = Vector3.ONE*size
	(variant if variant else self).add_child(model)
	model.rotation.y = PI
	for obj in model.find_children("*", "CollisionObject3D", true, false):
		obj.collision_layer = 0
		obj.collision_mask = 0
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.no_depth_test = false
	tint.albedo_color = Color.TRANSPARENT
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		surfaces.append(mesh)
	animation = model.find_child("AnimationPlayer", true, false)
	if NetworkManager.dedicated:
		animation.active = false
	if variant:
		for name in animation.get_animation_list():
			if name != "Kill":
				animation.get_animation(name).loop_mode = Animation.LOOP_LINEAR
		_choose_gait()
		_move_clip()
		return
	animation.add_animation_library("UAL", preload("res://assets/characters/skeleton_zombie/undead_moves.res"))
	_choose_gait()
	for clip in ["ZombieWalk", "ZombieRun"]:
		animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	# Extract root motion so stumbling cannot move the mesh outside the hitboxes.
	for track in animation.get_animation("ZombieStumble").get_track_count():
		var channel := animation.get_animation("ZombieStumble").track_get_path(track)
		if String(channel).ends_with(":Root"):
			animation.root_motion_track = channel
			break
	_move_clip()

func _shape(parent: Node, shape: Shape3D, height: float) -> void:
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = height
	parent.add_child(col)

func _hitbox(label: String, shape: Shape3D, height: float) -> void:
	var area := Area3D.new()
	area.name = label
	area.collision_layer = 2
	area.collision_mask = 0
	add_child(area)
	_shape(area, shape, height)

func _move_clip() -> void:
	if not variant:
		_play(stride, pace)
		return
	var clip := "Run" if running and animation.has_animation("Run") else "Walk"
	if not animation.has_animation(clip):
		clip = animation.get_animation_list()[0]
	_play(clip)
	animation.speed_scale = 1.0 if clip=="Run" else (1.65 if running else 0.9)

func _gesture(angle:float, duration:float, fall:=false) -> void:
	if gesture:
		gesture.kill()
	gesture = create_tween()
	gesture.tween_property(variant,"rotation:x",angle,duration if fall else duration*0.4).set_trans(Tween.TRANS_QUAD)
	if not fall:
		gesture.tween_property(variant,"rotation:x",0.0,duration*0.6)

func _lunge() -> void:
	if animation.has_animation("Kill"):
		animation.speed_scale = 1.0
		animation.play("Kill",0.08,1.8)
		animation.seek(0.0)
	else:
		animation.speed_scale = 0.45
		_gesture(-0.32,0.82)

func _choose_gait() -> void:
	if running:
		stride = ["ZombieRun","ZombieRun","UAL/Jog_Fwd","UAL/Sprint"].pick_random()
		pace = randf_range(1.15,1.65) if stride == "ZombieRun" else randf_range(0.9,1.16)
	else:
		stride = "UAL/Crouch_Fwd" if randf()<0.25 else "ZombieWalk"
		pace = randf_range(1.15,1.65)

func _play(clip: String, rate := 1.0) -> void:
	if animation.current_animation != clip:
		animation.play(clip, 0.16, rate)


func apply_damage(amount: int, _zone: String, source:=Vector3.INF) -> int:
	if health <= 0:
		return 0
	health = maxi(0, health - amount)
	attack = 0.0
	if flash <= 0:
		for mesh in surfaces:
			mesh.material_overlay = tint
	flash = 0.15
	repath = 0.0
	landing = 0.0
	var away := global_position - (source if source.is_finite() else (player.global_position as Vector3))
	away.y = 0
	recoil = away.normalized() * (12.0 if health == 0 else (9.2 if _zone == "head" else 6.6))
	if entry:
		recoil *= 0.15
	running = true
	_choose_gait()
	gait_time = randf_range(2.8, 5.5)
	tint.albedo_color = Color(1, 0.015, 0.01, 0.58)
	if health > 0:
		sounds.vocal("hurt")
		if variant:
			hurt = 0.38
			_gesture(0.24,hurt)
			return health
		var reaction := "UAL/Hit_Head" if _zone=="head" else ("UAL/Hit_Chest" if randf()<0.7 else "ZombieStumble")
		hurt = 0.72 if reaction=="ZombieStumble" else animation.get_animation(reaction).length
		animation.play(reaction, 0.045, 2.5 if reaction=="ZombieStumble" else 1.0)
		animation.seek(0.0)
	else:
		collision_layer = 0
		$BodyHitbox.collision_layer = 0
		$HeadHitbox.collision_layer = 0
		sounds.vocal("death")
		if variant:
			animation.pause()
			_gesture(PI*0.48,0.54,true)
		else:
			_play("ZombieDie" if randf()<0.55 else "UAL/Death01")
		swarm.kills += 1
		if swarm.village:
			swarm.village.points += 100
		get_tree().create_timer(3.4).timeout.connect(queue_free)
	return health

func _can_reach(distance := 1.65) -> bool:
	if global_position.distance_to(player.global_position) > distance:
		return false
	var ray := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.25, player.global_position + Vector3.UP, 1)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player): return
	if flash > 0:
		flash -= delta
		if not player.gameplay_suspended:
			velocity = recoil + Vector3.DOWN * 1.5
			move_and_slide()
			recoil *= exp(-10.0 * delta)
		tint.albedo_color.a = clampf(flash * 4.0, 0, 0.56)
		if flash <= 0:
			for mesh in surfaces:
				mesh.material_overlay = null
	hurt -= delta
	if health <= 0 or player.is_dead or player.gameplay_suspended or hurt > 0:
		return
	if landing > 0:
		landing -= delta
		return
	if entry:
		if entry.hp > 0 and not vaulting:
			var old := smash
			smash -= delta
			if smash <= 0:
				if variant:
					_lunge()
					smash = 1.4
					return
				animation.play("UAL/Push" if push_boards else "ZombieSwipe",0.08,1.9 if push_boards else 1.45)
				animation.seek(0)
				smash = 1.4
			elif old > 0.75 and smash <= 0.75:
				entry.hp -= 1
				entry.boards[entry.hp].hide()
				sounds.strike(false)
			return
		vaulting = true
		var inside:Vector3 = entry.node.to_global(Vector3(0,0,-1.1))
		_move_clip()
		inside.y = global_position.y
		var step := global_position.move_toward(inside,delta*2.2)
		for other in swarm.enemies:
			if other != self and other.health>0:
				var gap:Vector3 = other.position-step
				if absf(gap.y)<1.8 and Vector2(gap.x,gap.z).length()<0.70:
					return
		global_position = step
		global_position.y = 0.06 + sin(clampf(global_position.distance_to(inside)/2.4,0,1)*PI)*0.82
		if Vector2(position.x-inside.x,position.z-inside.z).length()<0.1:
			entry = null
			landing = 0.32
			if variant:
				_gesture(-0.14,landing)
			else:
				animation.play("UAL/Jump_Land",0.08,2.0)
			position.y = 0.05
		return
	repath -= delta
	var goal: Vector3 = player.global_position
	goal.y = global_position.y
	if attack > 0:
		var before := attack
		attack -= delta
		if before > contact and attack <= contact:
			sounds.strike(biting)
			if _can_reach(1.22 if biting else 1.75) and -global_basis.z.dot(global_position.direction_to(goal)) > 0.45:
				if player.networked:
					NetworkManager.zombie_strike(player,18 if biting else 10)
				else:
					player.apply_damage(18 if biting else 10)
		return
	if _can_reach(1.08 if close_in else 1.55):
		if global_position.distance_squared_to(goal) > 0.001:
			look_at(goal)
		biting = _can_reach(1.12) and (close_in or randf() < 0.65)
		close_in = randf() < 0.45
		var clip := "ZombieBite" if biting else "ZombieSwipe"
		if not biting and randf() < 0.48 and _can_reach(1.36):
			clip = ["UAL/Punch_Jab","UAL/Punch_Cross"].pick_random()
		swing = clip
		sounds.vocal("bite" if biting else "swipe")
		if variant:
			attack = 1.25
			contact = 0.65
			_lunge()
			return
		attack = animation.get_animation(clip).length
		contact = attack - (0.82 if biting else 0.947917)
		if clip.begins_with("UAL/"):
			contact = attack * 0.62
		animation.play(clip, 0.09)
		animation.seek(0.0)
		return
	gait_time -= delta
	if gait_time <= 0:
		running = not running
		gait_time = randf_range(3.0, 6.0) if running else randf_range(0.45, 1.5)
		_choose_gait()
	_move_clip()
	var speed := pace * (1.619 if running else 0.433)
	if stride == "UAL/Sprint":
		speed = pace * 4.4
	elif stride == "UAL/Jog_Fwd":
		speed = pace * 2.9
	elif stride == "UAL/Crouch_Fwd":
		speed = pace * 0.82
	# Finish a clear approach directly instead of turning back to a rounded cell.
	var offset := goal - global_position
	var direct: bool = absf(player.global_position.y - global_position.y) < 0.35 and offset.length_squared() < 10.0
	direct = direct and not test_move(global_transform, offset.limit_length(maxf(0.0, offset.length()-0.75)))
	if direct:
		path.clear()
		repath = 0.0
	elif repath <= 0:
		if swarm.village:
			var fresh:PackedVector3Array = swarm.routes.route(global_position, player.global_position)
			if fresh.size()>1 and not path.is_empty() and path[0]==fresh[1]:
				fresh.remove_at(0)
			path = fresh
		else:
			path.clear()
			for point in swarm.route(Vector2(position.x,position.z), Vector2(goal.x,goal.z)):
				path.append(Vector3(point.x,0,point.y))
		repath = randf_range(0.38,0.62)
	while not path.is_empty() and Vector2(path[0].x-position.x,path[0].z-position.z).length()<0.38:
		path.remove_at(0)
	if not path.is_empty() and not direct:
		goal = path[0]
		goal.y = global_position.y
	# Funnel into one lane before the jambs so three capsules cannot wedge
	# shoulder-to-shoulder across a two-metre doorway.
	var funnel := false
	if swarm.village and not direct and position.y<0.25 and player.global_position.y>1.0:
		for center in swarm.village.stair_centers:
			var dz:float = position.z-center.y
			var dx:float = absf(position.x-center.x)
			if dz>2.7 and dz<6.6 and dx<1.8 and path.has(Vector3(center.x,0,center.y+3)):
				funnel = true
				goal = Vector3(center.x,position.y,center.y+2.5)
				if dx>0.55 and dz>4.2:
					goal.z = center.y+4.45
				# Leave room for the front row to turn inward.
				for other in swarm.enemies:
					if other==self or other.health<=0 or other.position.y>0.3:
						continue
					var ahead:float = position.z-other.position.z
					if ahead>0.1 and ahead<0.84 and absf(other.position.x-center.x)<0.92 and absf(other.position.x-position.x)<0.78:
						goal = position+Vector3.BACK*(0.84-ahead)
						speed = minf(speed,1.1)
						break
				break
	var direction := global_position.direction_to(goal)
	if direction.length_squared() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), minf(1, delta * 12))
	var spread := Vector3.ZERO
	for other in swarm.enemies:
		if other != self and other.health > 0:
			var gap := position - (other.position as Vector3)
			if absf(gap.y)>1.5:
				continue
			gap.y = 0
			if gap.length_squared() < 1.0:
				spread += gap.normalized() * (1.0-gap.length()) * 1.6
	spread.y = 0
	velocity = (direction + spread.limit_length(0.14 if funnel else 0.42)).normalized() * speed
	velocity.y = -1.0 if is_on_floor() else minf(-1.0, get_real_velocity().y - 22*delta)
	move_and_slide()
	if get_position_delta().length_squared() > 0.000001:
		sounds.chase(delta, running, pace)

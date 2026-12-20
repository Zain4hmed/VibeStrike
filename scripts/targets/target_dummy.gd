extends StaticBody3D

const MAX_HEALTH := 100
var health := MAX_HEALTH
var active := true
var network_target_index := -1
var _parts: Array[MeshInstance3D] = []
var _body_hitbox: Area3D
var _head_hitbox: Area3D
var _body_shape: CollisionShape3D
var _head_shape: CollisionShape3D

func _ready() -> void:
	add_to_group("targets")
	_build_visuals()
	_build_hitboxes()

func _build_visuals() -> void:
	_part(Vector3(0,1.4,0),Vector3(.48,.55,.32),Color("#d7d0bd"))
	_part(Vector3(0,1.98,0),Vector3(.38,.38,.36),Color("#d7d0bd"))
	for x in [-.39,.39]:
		_part(Vector3(x,1.4,0),Vector3(.24,.7,.28),Color("#b7c0b8"))
	for x in [-.15,.15]:
		_part(Vector3(x,.64,0),Vector3(.25,.72,.3),Color("#43565a"))
	var body := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = .48
	capsule.height = 2.35
	body.shape = capsule
	body.position.y = 1.17
	add_child(body)

func _build_hitboxes() -> void:
	_body_hitbox = Area3D.new()
	_body_hitbox.name = "BodyHitbox"
	_body_hitbox.collision_layer = 2
	_body_hitbox.collision_mask = 0
	_body_shape = CollisionShape3D.new()
	var body_capsule := CapsuleShape3D.new()
	body_capsule.radius = 0.43
	body_capsule.height = 1.38
	_body_shape.shape = body_capsule
	_body_shape.position.y = 1.32
	_body_hitbox.add_child(_body_shape)
	add_child(_body_hitbox)
	_head_hitbox = Area3D.new()
	_head_hitbox.name = "HeadHitbox"
	_head_hitbox.collision_layer = 2
	_head_hitbox.collision_mask = 0
	_head_shape = CollisionShape3D.new()
	var head_sphere := SphereShape3D.new()
	head_sphere.radius = 0.23
	_head_shape.shape = head_sphere
	_head_shape.position.y = 2.02
	_head_hitbox.add_child(_head_shape)
	add_child(_head_hitbox)

func _part(position: Vector3, size: Vector3, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = position
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material_override = material
	add_child(mesh)
	_parts.append(mesh)

func apply_damage(amount: int, _hit_zone: String = "body") -> bool:
	if NetworkManager.networked and not multiplayer.is_server():
		return false
	if not active or amount <= 0:
		return false
	health = maxi(0, health - amount)
	var killed := health == 0
	if killed:
		active = false
		visible = false
		collision_layer = 0
		collision_mask = 0
		_body_hitbox.collision_layer = 0
		_head_hitbox.collision_layer = 0
		get_tree().call_group("hud", "target_eliminated")
	if NetworkManager.networked and multiplayer.is_server():
		sync_network_state.rpc(health, active)
	if killed:
		_respawn()
	return killed

func _respawn() -> void:
	await get_tree().create_timer(3.0).timeout
	if not is_inside_tree():
		return
	health = MAX_HEALTH
	active = true
	visible = true
	collision_layer = 1
	collision_mask = 1
	_body_hitbox.collision_layer = 2
	_head_hitbox.collision_layer = 2
	if NetworkManager.networked and multiplayer.is_server():
		sync_network_state.rpc(health, true)

@rpc("authority", "call_local", "reliable")
func sync_network_state(health_value: int, is_active: bool) -> void:
	var was_active := active
	health = clampi(health_value, 0, MAX_HEALTH)
	active = is_active and health > 0
	visible = active
	collision_layer = 1 if active else 0
	collision_mask = 1 if active else 0
	_body_hitbox.collision_layer = 2 if active else 0
	_head_hitbox.collision_layer = 2 if active else 0
	for part in _parts:
		part.visible = active
	if was_active and not active:
		get_tree().call_group("hud", "target_eliminated")

extends Node3D
"""Rigged military visual and animation driver for remote-only pawns."""

const SOLDIER_SCENE: PackedScene = preload("res://assets/characters/poly_molly/soldier.glb")

var _team := 0
var _parent_player: CharacterBody3D
var _model_root: Node3D
var _animation_player: AnimationPlayer
var _last_position := Vector3.ZERO
var _last_height_delta := 0.0
var _active_animation := ""
var _death_animation_played := false
var _pose_angle := 0.0
var _pose_scale := 1.0
var _pose_offset := Vector3.ZERO

func configure(team: int) -> void:
	_team = clampi(team, 0, 1)

func _ready() -> void:
	_parent_player = get_parent() as CharacterBody3D
	if _parent_player:
		_last_position = _parent_player.global_position
	_model_root = SOLDIER_SCENE.instantiate() as Node3D
	_model_root.name = "RiggedSoldier"
	# The asset is authored facing +Z, while the FPS character forward axis is -Z.
	_model_root.rotation.y = PI
	add_child(_model_root)
	_animation_player = _find_animation_player(_model_root)
	_add_team_identifiers()
	_play_animation("idle")

func _process(delta: float) -> void:
	if not is_instance_valid(_parent_player):
		return
	# Match the replicated collision stance without changing the local viewmodel.
	var posture: int = _parent_player.stance
	var angle := PI * 0.5 if posture == 2 else 0.0
	var scale_y := 0.64 if posture in [1,3] else 1.0
	var offset := Vector3(0,0.32,0.7) if posture == 2 else Vector3.ZERO
	_pose_angle = move_toward(_pose_angle, angle, delta * 7.0)
	_pose_scale = move_toward(_pose_scale, scale_y, delta * 3.0)
	_pose_offset = _pose_offset.move_toward(offset, delta * 4.0)
	var pose_basis := Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, _pose_angle) * Basis.IDENTITY.scaled(Vector3(1,_pose_scale,1))
	_model_root.transform = Transform3D(pose_basis, _pose_offset)
	for patch in get_children():
		if patch is MeshInstance3D and patch.name.begins_with("TeamShoulderPatch"):
			patch.position.y = lerpf(1.39 * _pose_scale, 0.32, _pose_angle / (PI * 0.5))
			patch.position.z = lerpf(0.0, -0.65, _pose_angle / (PI * 0.5))
	if _parent_player.is_dead:
		if not _death_animation_played:
			_play_animation("death")
			_death_animation_played = true
		return
	if _death_animation_played:
		_death_animation_played = false
		_active_animation = ""
		_play_animation("idle")
	var displacement := _parent_player.global_position - _last_position
	_last_position = _parent_player.global_position
	var horizontal_distance := Vector2(displacement.x, displacement.z).length()
	var speed := horizontal_distance / maxf(delta, 0.0001)
	_last_height_delta = displacement.y / maxf(delta, 0.0001)
	if _last_height_delta > 0.8 or _parent_player.velocity.y > 1.0:
		_play_animation("jump_start" if _last_height_delta > 3.5 else "jump_air")
	elif speed > 7.3:
		_play_animation("run")
	elif speed > 0.12:
		_play_animation("walk")
	else:
		_play_animation("idle")

func _play_animation(animation_name: String) -> void:
	if not is_instance_valid(_animation_player) or _active_animation == animation_name:
		return
	var selected := ""
	for clip in _animation_player.get_animation_list():
		if String(clip).to_lower() == animation_name:
			selected = String(clip)
			break
	if selected.is_empty():
		return
	_animation_player.play(selected, 0.12)
	_active_animation = animation_name

func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var result := _find_animation_player(child)
		if result:
			return result
	return null

func _add_team_identifiers() -> void:
	var team_material := StandardMaterial3D.new()
	team_material.albedo_color = Color("#258fd4") if _team == 0 else Color("#d94740")
	team_material.roughness = 0.72
	for side in [-1.0,1.0]:
		var patch := MeshInstance3D.new()
		patch.name = "TeamShoulderPatch"
		var patch_mesh := BoxMesh.new()
		patch_mesh.size = Vector3(0.13,0.12,0.045)
		patch.mesh = patch_mesh
		patch.position = Vector3(side*0.27,1.39,0.0)
		patch.material_override = team_material
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(patch)

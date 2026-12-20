extends Node3D
class_name WeaponPickup

var drop_id := -1
var owner_peer_id := -1
var magazine := 0
var reserve_ammo := 0
var _model: Node3D

func _ready() -> void:
	var model_scene := load("res://assets/weapons/models/assault_rifle_new.glb") as PackedScene
	if model_scene:
		_model = model_scene.instantiate()
		_model.rotation_degrees.y = 180.0
		_model.scale = Vector3.ONE * 0.19
		add_child(_model)
	var light := OmniLight3D.new()
	light.light_color = Color("#d8b85b")
	light.light_energy = 0.45
	light.omni_range = 2.1
	light.shadow_enabled = false
	add_child(light)


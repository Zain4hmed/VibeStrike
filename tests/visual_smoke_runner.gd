extends Node

var _failures := 0

func _ready() -> void:
	await _test_scene_builds()
	_test_impact_cap_and_validation()
	_test_rig_and_animation_clips()
	await _test_remote_visual_runtime()
	_test_match_rules()
	if _failures == 0:
		print("PASS visual and multiplayer smoke checks")
		get_tree().quit(0)
	else:
		push_error("FAIL visual smoke checks: %d" % _failures)
		get_tree().quit(1)

func _test_scene_builds() -> void:
	var map_scene := load("res://scenes/arena/arena.tscn") as PackedScene
	var map_root := map_scene.instantiate()
	add_child(map_root)
	await get_tree().process_frame
	_expect(map_root.get_child_count() >= 20, "arena scene generation completes")
	_expect(map_root.find_child("Arena boundary", true, false) != null, "arena bounds remain")
	_expect(map_root.find_child("Watchtower deck", true, false) != null, "elevated cover builds")
	_expect(map_root.find_child("DistantHill_00", true, false) != null, "distant scenery builds")
	_expect(map_root.find_child("DistantCloud_00", true, false) != null, "distant cloud banks build")
	map_root.queue_free()

func _test_impact_cap_and_validation() -> void:
	ImpactEffects._bullet_holes.clear()
	for index in range(70):
		NetworkManager.replicate_environment_impact(Vector3(index,1.0,0.0), Vector3.UP, "metal")
	_expect(ImpactEffects._bullet_holes.size() == 64, "impact decals stay capped at 64")
	var before := ImpactEffects._bullet_holes.size()
	NetworkManager.replicate_environment_impact(Vector3.ZERO, Vector3.ZERO, "metal")
	_expect(ImpactEffects._bullet_holes.size() == before, "invalid normal rejected")

func _test_rig_and_animation_clips() -> void:
	var model_scene := load("res://assets/characters/poly_molly/soldier.glb") as PackedScene
	var model := model_scene.instantiate()
	var animation_player := _find_animation_player(model)
	_expect(animation_player != null, "rigged soldier animation player imports")
	if animation_player == null:
		model.free()
		return
	var available := animation_player.get_animation_list()
	for expected in ["idle", "walk", "run", "jump_air", "death"]:
		_expect(expected in available, "missing remote soldier clip: %s" % expected)
	model.free()

func _test_match_rules() -> void:
	_expect(NetworkManager.choose_balanced_team(-1, 1, 0, 0) == 1, "auto-balance picks the smaller team")
	_expect(not NetworkManager.teams_can_damage(0, 0, false, false), "friendly fire remains disabled")
	_expect(not NetworkManager.teams_can_damage(0, 1, true, false), "spawn protection blocks damage")
	_expect(NetworkManager.has_team_won(5, 5), "first-to-five match win rule remains active")

func _test_remote_visual_runtime() -> void:
	var player_scene := load("res://scenes/player/player.tscn") as PackedScene
	var remote := player_scene.instantiate()
	remote.configure_network(2, true, 1)
	add_child(remote)
	var visual := Node3D.new()
	visual.name = "RemoteSoldierVisual"
	visual.set_script(load("res://scripts/player/remote_soldier_visual.gd"))
	visual.configure(1)
	remote.add_child(visual)
	await get_tree().process_frame
	var animation_player := visual.get("_animation_player") as AnimationPlayer
	_expect(animation_player != null and animation_player.current_animation == "idle", "remote soldier starts in idle")
	remote.global_position += Vector3(0.0,0.0,-0.1)
	await get_tree().process_frame
	_expect(animation_player != null and animation_player.current_animation == "walk", "remote soldier follows replicated movement with walk")
	remote.is_dead = true
	await get_tree().process_frame
	_expect(animation_player != null and animation_player.current_animation == "death", "remote soldier uses death clip")
	remote.free()

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)

func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found:
			return found
	return null

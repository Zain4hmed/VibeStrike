extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    seed(148)
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    await scene_changed
    var game = current_scene
    var failures := 0
    if game.rooms.size() != 3 or game.rooms[0].text != "Local Offline Play":
        print("Missing solo menu button")
        failures += 1
    game.rooms[0].pressed.emit()
    await physics_frame
    await physics_frame
    var swarm = get_first_node_in_group("offline_survival")
    var player = game.players.get(1)
    if not swarm or not player or root.get_node("NetworkManager").networked or not swarm.halo_map:
        print("Solo startup failed")
        quit(1)
        return
    swarm.set_physics_process(false)
    if swarm.supplies.size() != 4 or not player.local_control:
        print("Missing supplies or local control")
        failures += 1
    swarm.break_time = 0
    swarm._physics_process(0.1)
    if swarm.wave != 1 or swarm.pending + swarm.enemies.size() != 2:
        print("Unexpected first wave size ",swarm.pending, " / ",swarm.enemies.size())
        failures += 1
    for i in 5:
        swarm.next_spawn = 0
        swarm._physics_process(0.1)
        await physics_frame
    if swarm.enemies.size() > 3:
        print("Solo active cap exceeded")
        failures += 1
    for enemy in swarm.enemies.duplicate():
        enemy.queue_free()
    await process_frame
    await process_frame
    swarm.wave = 20
    swarm.supplied_wave = 20
    swarm.pending = 0
    swarm.break_time = 0
    swarm._physics_process(0.1)
    if swarm.pending + swarm.enemies.size() != 6:
        print("Solo late wave cap failed")
        failures += 1
    var slots = player.get_node_or_null("Loadout")
    player.global_position = Vector3(-23,0.19,8)
    var key := InputEventKey.new()
    key.keycode = KEY_E
    key.pressed = true
    Input.parse_input_event(key)
    await process_frame
    await process_frame
    if not slots or slots.slot != 1:
        print("Solo pickup input failed")
        failures += 1
    game.return_to_main_menu()
    await process_frame
    if not game.menu_layer.visible or not game.players.is_empty():
        print("Return to menu failed")
        failures += 1
    print("Solo mode failures ",failures)
    game.queue_free()
    await create_timer(0.5).timeout
    quit(0 if failures == 0 else 1)


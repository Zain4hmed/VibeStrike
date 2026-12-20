extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func box(parent: Node3D, at: Vector3, dimensions: Vector3) -> void:
    var body := StaticBody3D.new()
    body.position = at
    var collider := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = dimensions
    collider.shape = shape
    body.add_child(collider)
    parent.add_child(body)

func run() -> void:
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    await scene_changed
    var game = current_scene
    game._play_solo()
    var player = game.players[1]
    player.set_physics_process(false)
    player.set_process(false)
    var swarm = get_first_node_in_group("offline_survival")
    swarm.set_physics_process(false)
    var geometry := Node3D.new()
    game.add_child(geometry)
    box(geometry,Vector3(500,-0.25,500),Vector3(20,0.5,30))
    for i in 6:
        var height := (i+1)*0.25
        box(geometry,Vector3(500,height*0.5,503-i),Vector3(4,height,1))
    player.global_position = Vector3(500,0.08,505)
    player.velocity = Vector3.ZERO
    await physics_frame
    await physics_frame
    for i in 115:
        player._simulate_movement(Vector2(0,-1),0,0,false,false,1.0/60.0,0)
        await physics_frame
        if player.global_position.z <= 499.5:
            break
    var failures := 0
    print("Stair endpoint ",player.global_position)
    if player.global_position.z > 499.5 or player.global_position.y < 0.8:
        failures += 1
        print("Stair climb failed")
    player._apply_stance(1)
    if player.stance != 1:
        failures += 1
    player._apply_stance(2)
    if player.stance != 2:
        failures += 1
    player._apply_stance(0)
    if player.stance != 0:
        failures += 1
    # A crouched player must not stand through a low ceiling.
    box(geometry,Vector3(520,-0.25,500),Vector3(8,0.5,8))
    box(geometry,Vector3(520,1.6,500),Vector3(4,0.4,4))
    player.global_position = Vector3(520,0.03,500)
    player.velocity = Vector3.ZERO
    player._apply_stance(1,true)
    await physics_frame
    await physics_frame
    player._apply_stance(0)
    if player.stance != 1:
        failures += 1
        print("Standing passed through the ceiling")
    player.global_position = Vector3(520,0.03,503.5)
    player._apply_stance(0,true)
    player.velocity = Vector3(0,0,-10)
    player._simulate_movement(Vector2(0,-1),0,0,false,true,1.0/60.0,0)
    player._simulate_movement(Vector2(0,-1),0,0,false,true,1.0/60.0,3)
    if player.stance != 3 or player._slide_remaining <= 0:
        failures += 1
        print("Slide did not start")
    for i in 60:
        player._simulate_movement(Vector2(0,-1),0,0,false,true,1.0/60.0,3)
        await physics_frame
    if player.stance == 3:
        failures += 1
        print("Slide did not end")
    print("Locomotion failures ",failures)
    game.queue_free()
    await create_timer(0.5).timeout
    quit(0 if failures==0 else 1)

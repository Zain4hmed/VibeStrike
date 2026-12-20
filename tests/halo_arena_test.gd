extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
    await scene_changed
    var arena: Node3D = current_scene.active_map
    await physics_frame
    await physics_frame
    var ground = load("res://assets/maps/halo/ground.res")
    var space := arena.get_world_3d().direct_space_state
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.35
    capsule.height = 1.8
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = capsule
    var points := [Vector2i(-25,-6),Vector2i(-23,-4),Vector2i(-25,0),Vector2i(-23,0),
        Vector2i(-25,4),Vector2i(-23,4),Vector2i(-25,6),Vector2i(-23,8)]
    var failures := 0
    for cell in points:
        var height: float = ground.height_at(cell)
        if not is_finite(height):
            failures += 1
            print("Invalid ground ",cell)
            continue
        var ray := PhysicsRayQueryParameters3D.create(Vector3(cell.x,height+0.3,cell.y),Vector3(cell.x,height-0.3,cell.y))
        var hit := space.intersect_ray(ray)
        query.transform = Transform3D(Basis.IDENTITY,Vector3(cell.x,height+1.0,cell.y))
        if hit.is_empty() or not space.intersect_shape(query,1).is_empty():
            failures += 1
            print("Collision at spawn ",cell)
    current_scene.offline_map.select(1)
    current_scene._play_offline()
    await physics_frame
    await physics_frame
    var swarm = get_first_node_in_group("offline_survival")
    if not swarm or not swarm.halo_map:
        failures += 1
    else:
        var path = swarm.route(Vector2(-25,-6),Vector2(-23,8))
        if path.size()<2:
            failures += 1
            print("No route between spawn and pickup")
        swarm._drop_supplies()
        if swarm.supplies.size()<4:
            failures += 1
            print("Missing supplies")
    print("Halo spawn, collision, route and supply failures ",failures)
    current_scene.queue_free()
    await create_timer(0.5).timeout
    quit(0 if failures==0 else 1)


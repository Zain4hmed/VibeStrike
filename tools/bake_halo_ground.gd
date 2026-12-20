extends SceneTree

# Bake a single ground layer for the existing 2D swarm pathfinder.
func _initialize() -> void:
    call_deferred("bake")

func bake() -> void:
    var collision: Node3D = load("res://assets/maps/halo/collision.scn").instantiate()
    collision.position = Vector3(2,-2.7,0)
    root.add_child(collision)
    await physics_frame
    await physics_frame
    var space := collision.get_world_3d().direct_space_state
    var region := Rect2i(-75,-184,231,369)
    var bytes := PackedByteArray()
    bytes.resize(region.size.x * region.size.y * 2)
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.48
    capsule.height = 1.9
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = capsule
    var count := 0
    for z in range(region.position.y,region.end.y):
        for x in range(region.position.x,region.end.x):
            var index: int = ((z-region.position.y)*region.size.x+x-region.position.x)*2
            bytes.encode_s16(index,-32768)
            var ray := PhysicsRayQueryParameters3D.create(Vector3(x,5.3,z),Vector3(x,-6.7,z))
            var hit := space.intersect_ray(ray)
            if hit.is_empty() or hit.normal.y < 0.72:
                continue
            query.transform = Transform3D(Basis.IDENTITY,hit.position + Vector3.UP * 0.99)
            if not space.intersect_shape(query,1).is_empty():
                continue
            bytes.encode_s16(index,roundi(hit.position.y*100))
            count += 1
    var ground = preload("res://scripts/environment/halo_ground.gd").new()
    ground.heights = bytes
    var err := ResourceSaver.save(ground,"res://assets/maps/halo/ground.res")
    if err != OK:
        push_error("Could not save ground: %d" % err)
        quit(1)
        return
    print("Walkable cells ",count," / ",region.size.x*region.size.y)
    for z in [-6,-4,-2,0,2,4,6,8]:
        var row := []
        for x in [-25,-23,-21,-19,-17,-15]:
            var index: int = ((z-region.position.y)*region.size.x+x-region.position.x)*2
            row.append(bytes.decode_s16(index)/100.0)
        print("z ",z,": ",row)
    quit()


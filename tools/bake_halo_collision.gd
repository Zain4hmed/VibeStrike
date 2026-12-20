extends SceneTree

# Run after importing arena.glb. Saves collision separately from the visual scene.
func _initialize() -> void:
    call_deferred("bake")

func bake() -> void:
    var model: Node3D = load("res://assets/maps/halo/arena.glb").instantiate()
    root.add_child(model)
    var body := StaticBody3D.new()
    body.name = "HaloCollision"
    for mesh in model.find_children("*", "MeshInstance3D", true, false):
        if not mesh.mesh:
            continue
        var shape: ConcavePolygonShape3D = mesh.mesh.create_trimesh_shape()
        if not shape:
            continue
        shape.backface_collision = true
        var col := CollisionShape3D.new()
        col.shape = shape
        col.transform = mesh.global_transform
        body.add_child(col)
        col.owner = body
    var scene := PackedScene.new()
    var err := scene.pack(body)
    if err == OK:
        err = ResourceSaver.save(scene, "res://assets/maps/halo/collision.scn")
    print("Collision shapes: ", body.get_child_count(), " save: ", err)
    body.free()
    model.queue_free()
    quit(0 if err == OK else 1)

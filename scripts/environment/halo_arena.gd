extends Node3D

const Ground = preload("res://scripts/environment/halo_ground.gd")
const MODEL = preload("res://assets/maps/halo/arena.glb")
const COLLISION = preload("res://assets/maps/halo/collision.scn")
const GROUND = preload("res://assets/maps/halo/ground.res")
const OFFSET := Vector3(2,-2.7,0)

func get_navigation_height(cell: Vector2i) -> float:
    return GROUND.height_at(cell)

func _ready() -> void:
    var model: Node3D = MODEL.instantiate()
    model.position += OFFSET
    add_child(model)
    var collision: Node3D = COLLISION.instantiate()
    collision.position += OFFSET
    add_child(collision)
    var world := WorldEnvironment.new()
    var env := Environment.new()
    var sky := Sky.new()
    var material := ProceduralSkyMaterial.new()
    material.sky_top_color = Color("#405b78")
    material.sky_horizon_color = Color("#becbd3")
    material.ground_horizon_color = material.sky_horizon_color
    material.ground_bottom_color = Color("#59616b")
    sky.sky_material = material
    env.background_mode = Environment.BG_SKY
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color("#c4d4e5")
    env.ambient_light_energy = 0.65
    env.fog_enabled = true
    env.fog_light_color = Color("#b4c3ce")
    env.fog_density = 0.003
    world.environment = env
    add_child(world)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48,-35,0)
    sun.light_color = Color("#fff0d4")
    sun.light_energy = 1.0
    sun.shadow_enabled = false
    add_child(sun)

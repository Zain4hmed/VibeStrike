extends CharacterBody3D

signal health_changed(value: int)

@export_range(0.0005, 0.01, 0.0001) var mouse_sensitivity: float = 0.0022
@export_range(60.0, 89.0, 1.0) var max_look_angle_degrees: float = 85.0

var health: int = 100
var pitch: float = 0.0
const GRAVITY: float = 22.0
const WALK_SPEED: float = 7.0
const SPRINT_SPEED: float = 10.5
const ACCELERATION: float = 28.0

@onready var camera_pivot: Node3D = $Head
@onready var rifle: Node = $Head/Camera3D/Rifle

func _ready() -> void:
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    add_to_group("player")

func _input(event: InputEvent) -> void:
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        rotate_y(-event.relative.x * mouse_sensitivity)
        var max_pitch := deg_to_rad(max_look_angle_degrees)
        pitch = clampf(pitch - event.relative.y * mouse_sensitivity, -max_pitch, max_pitch)
        camera_pivot.rotation.x = pitch
        return

    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
        return

    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
            Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
        # When already captured, firing remains driven by _physics_process below.

func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y -= GRAVITY * delta
    elif Input.is_action_just_pressed("jump"):
        velocity.y = 8.0

    var input_vector := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
    var direction := (transform.basis * Vector3(input_vector.x, 0.0, input_vector.y)).normalized()
    var speed := SPRINT_SPEED if Input.is_action_pressed("sprint") else WALK_SPEED
    velocity.x = move_toward(velocity.x, direction.x * speed, ACCELERATION * delta)
    velocity.z = move_toward(velocity.z, direction.z * speed, ACCELERATION * delta)
    move_and_slide()

    if Input.is_action_just_pressed("reload"):
        rifle.reload()
    if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        rifle.shoot()

func apply_damage(amount: int) -> void:
    health = maxi(0, health - amount)
    health_changed.emit(health)
    if health == 0:
        health = 100
        global_position = Vector3(0.0, 0.1, 21.0)
        health_changed.emit(health)

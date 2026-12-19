extends CharacterBody3D
signal health_changed(value:int)
var health=100
var sensitivity=.0022
var pitch=0.0
func _ready(): Input.mouse_mode=Input.MOUSE_MODE_CAPTURED; add_to_group("player")
func _unhandled_input(e):
    if e is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
        rotate_y(-e.relative.x*sensitivity); pitch=clampf(pitch-e.relative.y*sensitivity,-1.5,1.5); $Head.rotation.x=pitch
    if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE: Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
    if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT: Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
func _physics_process(d):
    if not is_on_floor(): velocity.y-=22*d
    elif Input.is_action_just_pressed("jump"): velocity.y=8
    var i=Input.get_vector("move_left","move_right","move_forward","move_backward"); var dir=(transform.basis*Vector3(i.x,0,i.y)).normalized(); var s=10.5 if Input.is_action_pressed("sprint") else 7.0
    velocity.x=move_toward(velocity.x,dir.x*s,28*d); velocity.z=move_toward(velocity.z,dir.z*s,28*d); move_and_slide()
    if Input.is_action_just_pressed("reload"): $Head/Camera3D/Rifle.reload()
    if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): $Head/Camera3D/Rifle.shoot()
func apply_damage(amount): health=maxi(0,health-amount); health_changed.emit(health); if health==0: health=100; global_position=Vector3(0,.1,21); health_changed.emit(health)

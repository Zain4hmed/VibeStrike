extends Node3D
signal ammo_changed(current:int,reserve:int)
signal hit_confirmed(killed:bool)
var ammo=30
var reserve=120
var cooldown=0.0
var busy=false
var flash:MeshInstance3D
func _ready():
    for spec in [[Vector3.ZERO,Vector3(.22,.18,.58)],[Vector3(0,0,-.39),Vector3(.07,.07,.34)],[Vector3(0,-.19,.08),Vector3(.11,.28,.14)]]:
        var m=MeshInstance3D.new(); var b=BoxMesh.new(); b.size=spec[1]; m.mesh=b; m.position=spec[0]; m.material_override=_mat(Color("#263035")); add_child(m)
    flash=MeshInstance3D.new(); var sp=SphereMesh.new(); sp.radius=.1; flash.mesh=sp; flash.position.z=-.59; flash.material_override=_mat(Color("#ff9b39")); flash.visible=false; add_child(flash)
    ammo_changed.emit(ammo,reserve)
func _mat(c): var m=StandardMaterial3D.new(); m.albedo_color=c; m.metallic=.35; return m
func _process(d): cooldown=maxf(0,cooldown-d)
func shoot():
    if cooldown>0 or busy:return
    if ammo<=0:reload();return
    ammo-=1; cooldown=.11; ammo_changed.emit(ammo,reserve); flash.visible=true; await get_tree().create_timer(.04).timeout; if is_instance_valid(flash):flash.visible=false
    var cam=get_viewport().get_camera_3d(); var o=cam.global_position; var q=PhysicsRayQueryParameters3D.create(o,o-cam.global_transform.basis.z*110); q.exclude=[get_parent().get_parent().get_parent().get_rid()]; var r=get_world_3d().direct_space_state.intersect_ray(q)
    if r and r.collider.has_method("apply_damage"): hit_confirmed.emit(r.collider.apply_damage(34))
func reload():
    if busy or ammo==30 or reserve==0:return
    busy=true; await get_tree().create_timer(1.15).timeout
    if not is_inside_tree():return
    var n=mini(30-ammo,reserve); ammo+=n; reserve-=n; busy=false; ammo_changed.emit(ammo,reserve)

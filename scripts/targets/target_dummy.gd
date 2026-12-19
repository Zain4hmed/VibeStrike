extends StaticBody3D
var health=100
var active=true
var parts=[]
func _ready():
    add_to_group("targets")
    _part(Vector3(0,1.4,0),Vector3(.48,.55,.32),Color("#d7d0bd"));_part(Vector3(0,1.98,0),Vector3(.38,.38,.36),Color("#d7d0bd"))
    for x in [-.39,.39]:_part(Vector3(x,1.4,0),Vector3(.24,.7,.28),Color("#b7c0b8"))
    for x in [-.15,.15]:_part(Vector3(x,.64,0),Vector3(.25,.72,.3),Color("#43565a"))
    var s=CollisionShape3D.new();var c=CapsuleShape3D.new();c.radius=.48;c.height=2.35;s.shape=c;s.position.y=1.17;add_child(s)
func _part(p,sz,col):
    var n=MeshInstance3D.new();var b=BoxMesh.new();b.size=sz;n.mesh=b;n.position=p;var m=StandardMaterial3D.new();m.albedo_color=col;n.material_override=m;add_child(n);parts.append(n)
func apply_damage(amount:int)->bool:
    if not active:return false
    health-=amount
    if health<=0:
        active=false;visible=false;collision_layer=0;collision_mask=0;get_tree().call_group("hud","target_eliminated")
        for p in parts:p.visible=false
        _respawn()
        return true
    return false
func _respawn():
    await get_tree().create_timer(3).timeout
    if not is_inside_tree():return
    health=100;active=true;visible=true;collision_layer=1;collision_mask=1
    for p in parts:p.visible=true

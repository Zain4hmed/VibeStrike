extends Node3D
func _ready():
    _build()
func mat(c):
    var m=StandardMaterial3D.new(); m.albedo_color=c; m.roughness=0.82; return m
func box(n,p,s,c,solid=true,parent=self):
    var b=StaticBody3D.new(); b.name=n; b.position=p; parent.add_child(b)
    var mesh=MeshInstance3D.new(); var bm=BoxMesh.new(); bm.size=s; mesh.mesh=bm; mesh.material_override=mat(c); b.add_child(mesh)
    if solid:
        var cs=CollisionShape3D.new(); var sh=BoxShape3D.new(); sh.size=s; cs.shape=sh; b.add_child(cs)
    return b
func _build():
    var we=WorldEnvironment.new(); var e=Environment.new(); e.background_mode=Environment.BG_SKY
    var sky=Sky.new(); var sm=ProceduralSkyMaterial.new(); sm.sky_top_color=Color("#1b2a36"); sm.sky_horizon_color=Color("#87959a"); sky.sky_material=sm; e.sky=sky; e.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color=Color("#a6aaa1"); we.environment=e; add_child(we)
    var sun=DirectionalLight3D.new(); sun.rotation_degrees=Vector3(-52,-28,0); sun.shadow_enabled=true; add_child(sun)
    box("Concrete combat floor",Vector3(0,-.35,0),Vector3(60,.7,60),Color("#42494b"))
    for p in [Vector3(0,2.5,-30),Vector3(0,2.5,30),Vector3(-30,2.5,0),Vector3(30,2.5,0)]: box("Perimeter",p,Vector3(60,5,1) if abs(p.z)>0 else Vector3(1,5,60),Color("#333c40"))
    box("Blue spawn",Vector3(0,.03,24),Vector3(17,.05,9),Color("#254b60"),false); box("Red spawn",Vector3(0,.04,-24),Vector3(17,.05,9),Color("#653c35"),false)
    for x in [-24,24]:
        box("Flank lane divider",Vector3(x,1.15,0),Vector3(1,2.3,41),Color("#59615c"))
        for z in [-14,0,14]: box("Divider buttress",Vector3(x,1.3,z),Vector3(2.8,2.6,.5),Color("#394346"))
    for z in [-12,12]:
        box("Crossfire wall",Vector3(-12,1,z),Vector3(12,2,.8),Color("#59615c")); box("Crossfire wall",Vector3(12,1,z),Vector3(12,2,.8),Color("#59615c"))
    for sp in [[Vector3(-18,1.35,-8),Color("#40555b")],[Vector3(18,1.35,8),Color("#40555b")],[Vector3(18,1.35,-8),Color("#59604b")],[Vector3(-18,1.35,8),Color("#59604b")]]:
        var c=box("Shipping container",sp[0],Vector3(10,2.7,3),sp[1])
        for k in range(5): box("Container rib",Vector3(-4+k*2,0,1.54),Vector3(.12,2.4,.08),Color("#ad7048"),false,c)
    box("Central platform",Vector3(0,.65,0),Vector3(13,1.3,8),Color("#535c5c"))
    for x in [-5,5]: box("Accessible ramp",Vector3(x,.35,5),Vector3(3,.65,4),Color("#66706d"))
    for p in [Vector3(-9,.75,-3),Vector3(9,.75,3),Vector3(-9,.75,3),Vector3(9,.75,-3),Vector3(-4,.65,-16),Vector3(4,.65,16),Vector3(-4,.65,16),Vector3(4,.65,-16)]: box("Concrete barricade",p,Vector3(4,1.5,1.2),Color("#73766e"))
    for x in [-14,14]:
        for z in [-20,20]: box("Olive crate",Vector3(x,.7,z),Vector3(1.5,1.4,1.5),Color("#59604b"))
    for side in [-1,1]:
        var sign=Label3D.new(); sign.text="BLUE TEAM / SPAWN" if side==1 else "RED TEAM / SPAWN"; sign.position=Vector3(0,3.4,side*25); sign.font_size=48; sign.modulate=Color("#299be4") if side==1 else Color("#ed5144"); add_child(sign)
    for x in [-2,2]: box("Lane stripe",Vector3(x,.02,0),Vector3(.12,.03,52),Color("#a3a18a"),false)


extends CanvasLayer
var ammo:Label
var hp:Label
var fps:Label
var count:Label
var msg:Label
var eliminations=0
var timer=0.0
func _ready():
    add_to_group("hud");var root=Control.new();root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);root.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(root)
    ammo=_label(root,"30 / 120",Vector2(-110,-72),Vector2(220,48),Vector2(1,1),28,Color("#f0eee5"));hp=_label(root,"HEALTH 100",Vector2(24,-72),Vector2(220,40),Vector2(0,1),22,Color("#80d4b3"));fps=_label(root,"FPS 0",Vector2(-110,22),Vector2(100,28),Vector2(1,0),15,Color("#b8c4c2"));count=_label(root,"TARGETS 0",Vector2(24,22),Vector2(180,30),Vector2(0,0),18,Color("#e8c27a"))
    _label(root,"WASD MOVE  •  SHIFT SPRINT  •  SPACE JUMP  •  R RELOAD  •  ESC CURSOR",Vector2(0,-32),Vector2(640,24),Vector2(.5,1),13,Color("#c0c7c2"))
    for a in [[Vector2(-1,-12),Vector2(2,7)],[Vector2(-1,5),Vector2(2,7)],[Vector2(-12,-1),Vector2(7,2)],[Vector2(5,-1),Vector2(7,2)]]:
        var r=ColorRect.new();r.position=a[0];r.size=a[1];r.color=Color("#eeeade");r.set_anchors_preset(Control.PRESET_CENTER);root.add_child(r)
    msg=_label(root,"",Vector2(0,65),Vector2(300,32),Vector2(.5,.5),20,Color("#91f4d1"))
    await get_tree().process_frame
    var p=get_tree().get_first_node_in_group("player");p.health_changed.connect(_on_hp);p.get_node("Head/Camera3D/Rifle").ammo_changed.connect(_on_ammo);p.get_node("Head/Camera3D/Rifle").hit_confirmed.connect(_on_hit)
func _label(parent,t,pos,sz,anchor,fs,col):
    var l=Label.new();l.text=t;l.position=pos;l.size=sz;l.set_anchors_preset(Control.PRESET_CENTER);l.anchor_left=anchor.x;l.anchor_right=anchor.x;l.anchor_top=anchor.y;l.anchor_bottom=anchor.y;l.add_theme_font_size_override("font_size",fs);l.add_theme_color_override("font_color",col);l.add_theme_color_override("font_shadow_color",Color(0,0,0,.85));l.add_theme_constant_override("shadow_offset_x",2);l.add_theme_constant_override("shadow_offset_y",2);parent.add_child(l);return l
func _process(d): fps.text="FPS %d"%Engine.get_frames_per_second();timer=maxf(0,timer-d);if timer==0:msg.text=""
func _on_hp(v): hp.text="HEALTH %03d"%v
func _on_ammo(a,r): ammo.text="%02d / %03d"%[a,r]
func _on_hit(k): msg.text="TARGET ELIMINATED" if k else "HIT CONFIRMED";timer=.7
func target_eliminated(): eliminations+=1;count.text="TARGETS %d"%eliminations


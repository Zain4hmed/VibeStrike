extends Node3D
const Arena=preload("res://scenes/arena/arena.tscn")
const Hud=preload("res://scripts/ui/hud.gd")
func _ready():
    add_child(Arena.instantiate());var p=preload("res://scenes/player/player.tscn").instantiate();p.position=Vector3(0,0.1,21);add_child(p)
    for v in [Vector3(-18,0,-18),Vector3(0,0,-22),Vector3(18,0,-18),Vector3(-20,0,2),Vector3(20,0,2),Vector3(-8,0,-8),Vector3(8,0,-8)]:var t=preload("res://scenes/targets/target_dummy.tscn").instantiate();t.position=v;add_child(t)
    var h=CanvasLayer.new();h.set_script(Hud);add_child(h)


# Run with --script tests/warehouse_targeting.gd -- --server --map=coop --port=19181
extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	var s=current_scene.active_map.get_node("Survival")
	s.set_physics_process(false)
	var a=CharacterBody3D.new()
	var b=CharacterBody3D.new()
	s.add_child(a)
	s.add_child(b)
	a.position=Vector3(-22,0,-1)
	b.position=Vector3(-22,0,1)
	s.survivors=[a,b]
	s.player=a
	s.target_load[a]=8
	for i in 8:
		var z=s.Infected.new()
		z.position=Vector3(-17,0,0)
		s.add_child(z)
		z.set_physics_process(false)
		s._target(z)
	var first=s.enemies.filter(func(z):return z.player==a).size()
	print("Balanced assignments ",first,"/",8-first)
	var z=s.enemies[0]
	s.survivors=[b]
	s._target(z)
	var switched=z.player==b
	print("Retargeted ",switched)
	s.survivors=[a,b]
	z.position=a.position+Vector3.RIGHT
	s._target(z)
	print("Melee priority ",z.player==a)
	quit(0 if first==4 and switched and z.player==a else 1)


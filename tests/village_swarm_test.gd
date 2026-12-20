extends SceneTree
# Run headless with --fixed-fps 30 --script tests/village_swarm_test.gd
var failed := false

func check(ok:bool, detail:String):
	if not ok:
		push_error(detail)
		failed = true

func press_x(pressed:bool):
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_X
	event.pressed = pressed
	root.push_input(event)

func _initialize():
	run.call_deferred()
func run():
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	current_scene._play_offline()
	var v=current_scene.active_map
	var p=v.player
	var s=v.swarm
	s.break_time=9999
	var w = v.windows[0]
	w.hp = 3
	w.boards[3].hide()
	p.position = w.node.to_global(Vector3(0,0.05,-1.3))
	for i in 6:await physics_frame
	press_x(true)
	for i in 45:await physics_frame
	press_x(false)
	check(w.hp==4 and v.points==510,"Hold X to repair")
	p.position = Vector3(1.4,0.05,21.5)
	for i in 6:await physics_frame
	v.points = 349
	press_x(true)
	press_x(false)
	for i in 4:await physics_frame
	check(not v.unlocked("Village Square") and v.points==349,"Reject underpayment")
	v.points = 350
	press_x(true)
	press_x(false)
	for i in 4:await physics_frame
	check(v.unlocked("Village Square") and v.points==0,"Exact price unlock")
	v.points=5000
	for c in [Vector3(0,0,28),Vector3(20,0,0)]:
		p.position=c+Vector3(5,0.05,5)
		for i in 6:await physics_frame
		var gate = v.focus
		var balance = v.points
		press_x(true)
		press_x(false)
		for i in 5:await physics_frame
		check(gate != null and gate.open and gate.body.get_child(0).disabled and v.points==balance-gate.price,"Stair gate")
		var pack=[]
		for up in [true,false]:
			var crossed=[]
			p.position=c+(Vector3(0,3.05,-1) if up else Vector3(0,0.05,0))
			p.velocity=Vector3.ZERO
			for n in (12 if up else 0):
				var z=s._enemy()
				z.position=c+(Vector3(4+n%4,0.05,5+n/4) if up else Vector3(-1+n%4,3.05,-6+n/4))
				s.add_child(z)
				pack.append(z)
			var closest=10.
			for i in 1350:
				await physics_frame
				p.health=100
				for z in pack:
					for b in pack:
						if b!=z and abs(z.position.y-b.position.y)<1.4:
							var d=z.position-b.position
							closest=min(closest,Vector2(d.x,d.z).length())
					var a=z.position-c
					if (up and a.y>2.95 and a.z< -4.4) or (not up and a.y<0.1 and a.z>4.4):
						if not crossed.has(z):crossed.append(z)
				if crossed.size()==12:break
			check(crossed.size()==12 and closest>0.60,"Blocked or overlapping swarm")
			print(c," up ",up," left ",12-crossed.size()," min ",closest," ",pack.filter(func(z):return not crossed.has(z)).map(func(z):return z.position-c))
		for z in pack:z.queue_free()
		await physics_frame
	await create_timer(3.0).timeout
	current_scene.queue_free()
	# The audio mixer drains playback on wall time, even with --fixed-fps.
	var deadline := Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(5)
		await process_frame
	print("Village test failed: ",failed)
	quit(int(failed))

extends RefCounted

# Ground and both upper storeys share XZ coordinates, but never graph IDs.
var space: PhysicsDirectSpaceState3D
var graph := AStar3D.new()
var ids := {}
var stairs: Array[Vector2i] = []

func build(map: Node3D, ground: AStarGrid2D) -> void:
	space = map.get_world_3d().direct_space_state
	graph.clear()
	ids.clear()
	stairs.clear()
	var landing := AStarGrid2D.new()
	landing.region = ground.region
	landing.update()
	for col in map.find_children("*", "CollisionShape3D", true, false):
		if col.disabled or not col.shape is BoxShape3D:
			continue
		var size: Vector3 = col.shape.size
		var box: AABB = col.global_transform * AABB(-size / 2, size)
		if box.end.y <= 3.08 or box.position.y >= 4.8:
			continue
		box = box.grow(0.36)
		for x in range(ceili(box.position.x), floori(box.end.x)+1):
			for z in range(ceili(box.position.z), floori(box.end.z)+1):
				landing.set_point_solid(Vector2i(x,z))
	for cell in map.cells:
		for x in range(cell.x-1,cell.x+2):
			for z in range(cell.y-1,cell.y+2):
				var p := Vector2i(x,z)
				if not ground.is_point_solid(p):
					_add(Vector3i(x,0,z))
	for center in map.stair_centers:
		var c: Vector2i = center
		stairs.append(c)
		for x in range(-7,8):
			for z in range(-7,8):
				if abs(x)<=1 and z>=-4 and z<=2:
					continue
				var p := c + Vector2i(x,z)
				if not landing.is_point_solid(p):
					_add(Vector3i(p.x,3,p.y))
	for key in ids:
		for offset in [Vector3i.RIGHT, Vector3i.BACK]:
			if ids.has(key+offset):
				graph.connect_points(ids[key],ids[key+offset])
	for c in stairs:
		var bottom := Vector3i(c.x,0,c.y+4)
		if not ids.has(bottom):
			continue
		var last: int = ids[bottom]
		# Replace the flat approach cell with one continuous ramp chain.
		for z in range(3,-5,-1):
			var flat := Vector3i(c.x,0,c.y+z)
			if ids.has(flat):
				graph.remove_point(ids[flat])
				ids.erase(flat)
			var id := graph.get_available_point_id()
			graph.add_point(id,Vector3(c.x,clampf((2-z)*0.5,0,3),c.y+z))
			graph.connect_points(last,id)
			last = id
		graph.connect_points(last,ids[Vector3i(c.x,3,c.y-5)])

func _add(key:Vector3i) -> void:
	if ids.has(key):
		return
	var id := graph.get_available_point_id()
	graph.add_point(id,Vector3(key))
	ids[key] = id

# Near thin partitions, the nearest grid point may be in the next room.
func _anchor(pos:Vector3) -> int:
	var nearest := graph.get_closest_point(pos)
	if _visible(pos,graph.get_point_position(nearest)):
		return nearest
	var best := 10.0
	for x in range(roundi(pos.x)-2,roundi(pos.x)+3):
		for z in range(roundi(pos.z)-2,roundi(pos.z)+3):
			var key := Vector3i(x,3 if pos.y>1.5 else 0,z)
			var distance := pos.distance_squared_to(Vector3(key))
			if distance<best and ids.has(key) and _visible(pos,Vector3(key)):
				best = distance
				nearest = ids[key]
	return nearest

func _visible(a:Vector3,b:Vector3) -> bool:
	var offset := Vector3.UP*0.58
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(a+offset,b+offset,1)).is_empty()

func route(from:Vector3, to:Vector3) -> PackedVector3Array:
	var a := _anchor(from)
	var b := _anchor(to)
	var path := graph.get_point_path(a,b)
	if path.size()>1 and path[0].distance_to(from)<0.75 and _visible(from,path[1]):
		path.remove_at(0)
	return path

extends Control

const BLUE := Color("#42b7ff")
const RED := Color("#ff655b")
var _refresh := 0.0

func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.12
		queue_redraw()

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, Color(0.025, 0.04, 0.045, 0.84), true)
	var pad := 9.0
	var map_rect := Rect2(Vector2(pad, pad), size - Vector2.ONE * pad * 2.0)
	draw_rect(map_rect, Color("#18251f"), true)
	# Existing Training Ground walls and major cover, expressed in the arena's
	# 60m square coordinate bounds. This is only a schematic, never a radar.
	draw_rect(map_rect, Color("#94a095"), false, 1.5)
	_draw_obstacle(map_rect, Vector2(-24, 0), Vector2(1, 41), Color("#77847c"))
	_draw_obstacle(map_rect, Vector2(24, 0), Vector2(1, 41), Color("#77847c"))
	for z in [-12.0, 12.0]:
		_draw_obstacle(map_rect, Vector2(-12, z), Vector2(12, 0.8), Color("#849188"))
		_draw_obstacle(map_rect, Vector2(12, z), Vector2(12, 0.8), Color("#849188"))
	_draw_obstacle(map_rect, Vector2.ZERO, Vector2(13, 8), Color("#a3a99a"))
	var local_player := get_tree().get_first_node_in_group("player")
	if local_player == null:
		return
	var local_team := int(NetworkManager.player_teams.get(local_player.peer_identifier, local_player.team_id))
	for peer_key in NetworkManager.player_teams:
		var peer_id := int(peer_key)
		if int(NetworkManager.player_teams[peer_key]) != local_team:
			continue # Enemy coordinates are never rendered or exposed by this minimap.
		var teammate := get_tree().get_first_node_in_group("player_%d" % peer_id)
		if teammate == null:
			continue
		var point := _world_to_map(map_rect, teammate.global_position)
		if peer_id == local_player.peer_identifier:
			var forward := Vector2(sin(teammate.rotation.y), -cos(teammate.rotation.y))
			var tip := point + forward * 7.0
			var side := Vector2(-forward.y, forward.x) * 4.0
			draw_colored_polygon(PackedVector2Array([tip, point - forward * 4.0 + side, point - forward * 4.0 - side]), BLUE if local_team == 0 else RED)
		else:
			draw_circle(point, 3.2, BLUE)

func _draw_obstacle(map_rect: Rect2, center: Vector2, world_size: Vector2, color: Color) -> void:
	var scale := map_rect.size / 60.0
	var size_px := world_size * scale
	var point := _world_to_map(map_rect, Vector3(center.x, 0.0, center.y))
	draw_rect(Rect2(point - size_px * 0.5, size_px), color, true)

func _world_to_map(map_rect: Rect2, world: Vector3) -> Vector2:
	return Vector2(map_rect.position.x + (world.x + 30.0) / 60.0 * map_rect.size.x,
		map_rect.position.y + (30.0 - world.z) / 60.0 * map_rect.size.y)

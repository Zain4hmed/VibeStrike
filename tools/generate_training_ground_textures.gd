extends SceneTree

const SIZE := 512

func _initialize() -> void:
	call_deferred("_generate")

func _generate() -> void:
	var output_dir := ProjectSettings.globalize_path("res://assets/maps/training_ground")
	DirAccess.make_dir_recursive_absolute(output_dir)
	_write_grass(output_dir.path_join("grass_tile.png"))
	_write_dirt(output_dir.path_join("dirt_tile.png"))
	_write_gravel(output_dir.path_join("gravel_tile.png"))
	_write_concrete(output_dir.path_join("concrete_tile.png"))
	print("Generated tileable 512px training-ground textures.")
	quit(0)

func _write_grass(path: String) -> void:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var broad := _fbm(float(x), float(y), 17)
			var detail := _periodic_noise(float(x), float(y), 96, 43)
			var grain := _periodic_noise(float(x), float(y), 192, 71)
			var shade := (broad - 0.5) * 36.0 + (detail - 0.5) * 22.0 + (grain - 0.5) * 13.0
			image.set_pixel(x, y, Color8(_channel(53.0 + shade * 0.62), _channel(78.0 + shade), _channel(41.0 + shade * 0.48)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 201
	for blade in 18000:
		var x := rng.randi_range(0, SIZE - 1)
		var y := rng.randi_range(0, SIZE - 1)
		var length := rng.randi_range(2, 7)
		var lean := rng.randi_range(-1, 1)
		var tint := rng.randf_range(-12.0, 16.0)
		for step in length:
			var px := posmod(x + lean * step, SIZE)
			var py := posmod(y - step, SIZE)
			var old := image.get_pixel(px, py)
			image.set_pixel(px, py, Color8(_channel(old.r * 255.0 + tint * 0.7), _channel(old.g * 255.0 + tint), _channel(old.b * 255.0 + tint * 0.45)))
	image.save_png(path)

func _write_dirt(path: String) -> void:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var broad := _fbm(float(x), float(y), 89)
			var detail := _periodic_noise(float(x), float(y), 128, 101)
			var grain := _periodic_noise(float(x), float(y), 256, 133)
			var shade := (broad - 0.5) * 42.0 + (detail - 0.5) * 28.0 + (grain - 0.5) * 18.0
			image.set_pixel(x, y, Color8(_channel(103.0 + shade), _channel(82.0 + shade * 0.82), _channel(56.0 + shade * 0.62)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 503
	for grain_dot in 12000:
		var x := rng.randi_range(0, SIZE - 1)
		var y := rng.randi_range(0, SIZE - 1)
		var old := image.get_pixel(x, y)
		var change := rng.randf_range(-24.0, 24.0)
		image.set_pixel(x, y, Color8(_channel(old.r * 255.0 + change), _channel(old.g * 255.0 + change * 0.8), _channel(old.b * 255.0 + change * 0.5)))
	image.save_png(path)

func _write_gravel(path: String) -> void:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var broad := _fbm(float(x), float(y), 907)
			var detail := _periodic_noise(float(x), float(y), 144, 911)
			var grain := _periodic_noise(float(x), float(y), 256, 919)
			var shade := (broad - 0.5) * 38.0 + (detail - 0.5) * 33.0 + (grain - 0.5) * 24.0
			image.set_pixel(x, y, Color8(_channel(98.0 + shade), _channel(101.0 + shade), _channel(87.0 + shade * 0.8)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 9073
	for pebble in 13000:
		var x := rng.randi_range(0, SIZE - 1)
		var y := rng.randi_range(0, SIZE - 1)
		var radius := rng.randi_range(1, 2)
		var change := rng.randf_range(-34.0, 28.0)
		for py in range(-radius, radius + 1):
			for px in range(-radius, radius + 1):
				if px * px + py * py > radius * radius + 1:
					continue
				var tx := posmod(x + px, SIZE)
				var ty := posmod(y + py, SIZE)
				var old := image.get_pixel(tx, ty)
				image.set_pixel(tx, ty, Color8(_channel(old.r * 255.0 + change), _channel(old.g * 255.0 + change), _channel(old.b * 255.0 + change * 0.8)))
	image.save_png(path)

func _write_concrete(path: String) -> void:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var broad := _fbm(float(x), float(y), 1201)
			var detail := _periodic_noise(float(x), float(y), 160, 1207)
			var grain := _periodic_noise(float(x), float(y), 256, 1213)
			var shade := (broad - 0.5) * 26.0 + (detail - 0.5) * 24.0 + (grain - 0.5) * 15.0
			image.set_pixel(x, y, Color8(_channel(111.0 + shade), _channel(116.0 + shade), _channel(108.0 + shade)))
	image.save_png(path)

func _fbm(x: float, y: float, seed_value: int) -> float:
	return _periodic_noise(x, y, 5, seed_value) * 0.48 + _periodic_noise(x, y, 11, seed_value + 1) * 0.29 + _periodic_noise(x, y, 23, seed_value + 2) * 0.15 + _periodic_noise(x, y, 47, seed_value + 3) * 0.08

func _periodic_noise(x: float, y: float, cells: int, seed_value: int) -> float:
	var gx := x / float(SIZE) * cells
	var gy := y / float(SIZE) * cells
	var x0 := floori(gx)
	var y0 := floori(gy)
	var fx := gx - float(x0)
	var fy := gy - float(y0)
	var sx := fx * fx * (3.0 - 2.0 * fx)
	var sy := fy * fy * (3.0 - 2.0 * fy)
	var a := _noise_corner(x0, y0, cells, seed_value)
	var b := _noise_corner(x0 + 1, y0, cells, seed_value)
	var c := _noise_corner(x0, y0 + 1, cells, seed_value)
	var d := _noise_corner(x0 + 1, y0 + 1, cells, seed_value)
	return lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sy)

func _noise_corner(x: int, y: int, cells: int, seed_value: int) -> float:
	var wrapped_x := posmod(x, cells)
	var wrapped_y := posmod(y, cells)
	var wave := sin(float(wrapped_x) * 127.1 + float(wrapped_y) * 311.7 + float(seed_value) * 74.7) * 43758.5453
	return wave - floorf(wave)

func _channel(value: float) -> int:
	return clampi(roundi(value), 0, 255)

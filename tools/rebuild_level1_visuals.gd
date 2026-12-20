extends SceneTree

const LAYOUT_PATH := "res://scenes/maps/level1_layout.tscn"
const OUTPUT_PATH := "res://assets/maps/level1/level1_visuals.scn"

func _initialize() -> void:
	call_deferred("_rebuild")

func _rebuild() -> void:
	var layout_scene: PackedScene = load(LAYOUT_PATH)
	if layout_scene == null:
		printerr("Could not load the Level 1 layout scene: ", LAYOUT_PATH)
		quit(1)
		return
	var layout := layout_scene.instantiate()
	root.add_child(layout)
	await process_frame

	var tools_by_material: Dictionary = {}
	var materials_by_key: Dictionary = {}
	var source_meshes: Array[Node] = layout.find_children("*", "MeshInstance3D", true, false)
	for node in source_meshes:
		var instance := node as MeshInstance3D
		for surface in instance.mesh.get_surface_count():
			var material := instance.get_active_material(surface)
			var key := str(material.get_instance_id()) if material else "no_material"
			if not tools_by_material.has(key):
				var surface_tool := SurfaceTool.new()
				surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				if material:
					surface_tool.set_material(material)
				tools_by_material[key] = surface_tool
				materials_by_key[key] = material
			(tools_by_material[key] as SurfaceTool).append_from(instance.mesh, surface, instance.global_transform)

	var merged_root := Node3D.new()
	merged_root.name = "Level1Visuals"
	for key in tools_by_material:
		var mesh: ArrayMesh = (tools_by_material[key] as SurfaceTool).commit()
		if mesh == null:
			continue
		var instance := MeshInstance3D.new()
		instance.name = "MaterialBatch_%02d" % merged_root.get_child_count()
		instance.mesh = mesh
		instance.material_override = materials_by_key[key]
		merged_root.add_child(instance)
		instance.owner = merged_root

	var packed_scene := PackedScene.new()
	var pack_error := packed_scene.pack(merged_root)
	if pack_error != OK:
		printerr("Could not pack Level 1 visual batches: ", error_string(pack_error))
		quit(2)
		return
	var save_error := ResourceSaver.save(packed_scene, OUTPUT_PATH)
	if save_error != OK:
		printerr("Could not save Level 1 visual batches: ", error_string(save_error))
		quit(3)
		return
	print("Rebuilt Level 1: ", source_meshes.size(), " editable source mesh nodes -> ", merged_root.get_child_count(), " runtime material batches.")
	quit(0)

extends SceneTree
const MODEL = preload("res://voxel3d/taskabuk_model.gd")
func _initialize() -> void:
	if not MODEL.load_source():
		push_error("FAIL: C03 native rest model did not load")
		quit(1)
		return
	var a := MODEL.instantiate_model()
	var b := MODEL.instantiate_model()
	var ok := a != null and b != null
	if ok:
		var mesh: ArrayMesh = MODEL.shared_mesh
		var bounds := mesh.get_aabb()
		ok = a.mesh == b.mesh and mesh.get_surface_count() == 1
		ok = ok and mesh.surface_get_array_len(0) == 8745 and mesh.surface_get_array_index_len(0) == 3336 * 3
		ok = ok and MODEL.part_indices.size() == 8745 and MODEL.manifest["part_keys"].size() == 93
		ok = ok and absf(bounds.position.y) < 0.001 and absf(bounds.size.y - 2.2202165) < 0.001
		ok = ok and absf(bounds.size.x - 2.1203698) < 0.001 and absf(bounds.size.z - 4.1255293) < 0.001
		ok = ok and MODEL.shared_material.albedo_texture.get_size() == Vector2(256, 256)
		ok = ok and not MODEL.shared_material.normal_enabled
	if a != null:
		a.free()
	if b != null:
		b.free()
	if not ok:
		push_error("FAIL: C03 rest mesh dimensions, material, ownership or cache")
		quit(1)
		return
	print("C03_REST_FAILURES=0")
	quit()

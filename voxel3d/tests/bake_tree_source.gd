extends SceneTree
const Hybrid=preload("res://voxel3d/hybrid_oak.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var failures := 0
	var total_bytes := 0
	var generated_us := 0
	var loaded_us := 0
	DirAccess.make_dir_recursive_absolute(Hybrid.PACKED_TREE_DIR)
	for family: String in Hybrid.ALL_VARIANTS:
		var start := Time.get_ticks_usec()
		var expected := Hybrid.generate_parts(family)
		generated_us+=Time.get_ticks_usec()-start
		var library := MeshLibrary.new()
		for i: int in range(2):
			library.create_item(i)
			var mesh := expected[i].duplicate() as ArrayMesh
			mesh.surface_set_material(0,null)
			library.set_item_mesh(i,mesh)
		var path := Hybrid.PACKED_TREE_DIR+family+".res"
		if ResourceSaver.save(library,path,ResourceSaver.FLAG_COMPRESS)!=OK:
			push_error("FAIL: pack "+family)
			failures+=1
			continue
		total_bytes+=FileAccess.get_file_as_bytes(path).size()
		start=Time.get_ticks_usec()
		var actual := Hybrid.packed_parts(family)
		loaded_us+=Time.get_ticks_usec()-start
		if actual.size()!=2:
			push_error("FAIL: load "+family)
			failures+=1
			continue
		for i: int in range(2):
			if actual[i].surface_get_arrays(0)!=expected[i].surface_get_arrays(0) or actual[i].get_aabb()!=expected[i].get_aabb() or actual[i].surface_get_material(0)!=expected[i].surface_get_material(0):
				push_error("FAIL: geometry or material parity "+family+" part "+str(i))
				failures+=1
	print("TAMU_TREE_SOURCE_PACK ",JSON.stringify({"families":Hybrid.ALL_VARIANTS.size(),"bytes":total_bytes,"generated_us":generated_us,"loaded_us":loaded_us,"failures":failures}))
	print("TREE_SOURCE_PACK_FAILURES=",failures)
	quit(0 if failures==0 else 1)

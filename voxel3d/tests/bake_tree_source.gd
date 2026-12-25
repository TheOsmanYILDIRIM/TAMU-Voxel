extends SceneTree
const Hybrid=preload("res://voxel3d/hybrid_oak.gd")
const Trees=preload("res://voxel3d/voxel_trees.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var failures := 0
	var total_bytes := 0
	var generated_us := 0
	var loaded_us := 0
	var branch_generated_us := 0
	var branch_loaded_us := 0
	var branch_count := 0
	var old_wood_triangles:=0
	var new_wood_triangles:=0
	DirAccess.make_dir_recursive_absolute(Hybrid.PACKED_TREE_DIR)
	for family: String in Hybrid.ALL_VARIANTS:
		var start := Time.get_ticks_usec()
		var expected := Hybrid.generate_parts(family)
		generated_us+=Time.get_ticks_usec()-start
		var cells: Dictionary={}
		for row: Array in Hybrid.read_source(family)["wood_voxels"]: cells[Vector3i(int(row[0]),int(row[1]),int(row[2]))]=true
		for cell: Vector3i in cells:
			for d: Vector3i in Hybrid.FACE_DIRS:
				if not cells.has(cell+d): old_wood_triangles+=2
		new_wood_triangles+=expected[0].surface_get_array_index_len(0)/3
		if not Hybrid.wood_surface_matches(family,cells,expected[0]):
			push_error("FAIL: exposed surface/UV parity "+family); failures+=1
		var library := MeshLibrary.new()
		for i: int in range(2):
			library.create_item(i)
			var mesh := expected[i].duplicate() as ArrayMesh
			mesh.surface_set_material(0,null)
			library.set_item_mesh(i,mesh)
		var branches: Array[Dictionary]=[]
		for style: int in range(2):
			start=Time.get_ticks_usec()
			var branch := Trees.generate_branch_data(family,style)
			branch_generated_us+=Time.get_ticks_usec()-start
			branches.append(branch)
			var meta: Dictionary={}
			if not branch.is_empty():
				meta={"cells":branch["cells"],"basis":branch["basis"]}
				var mesh := (branch["mesh"] as ArrayMesh).duplicate() as ArrayMesh
				mesh.surface_set_material(0,null)
				library.create_item(2+style)
				library.set_item_mesh(2+style,mesh)
				branch_count+=1
			library.set_meta("branch_style_"+str(style),meta)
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
		for style: int in range(2):
			start=Time.get_ticks_usec()
			var packed: Variant=Trees.packed_branch_data(family,style)
			branch_loaded_us+=Time.get_ticks_usec()-start
			var branch: Dictionary=branches[style]
			if not packed is Dictionary or packed.is_empty()!=branch.is_empty():
				push_error("FAIL: branch load "+family+" style "+str(style))
				failures+=1
				continue
			if not branch.is_empty():
				var expected_mesh: Mesh=branch["mesh"]
				var actual_mesh: Mesh=packed["mesh"]
				if packed["cells"]!=branch["cells"] or packed["basis"]!=branch["basis"] or actual_mesh.surface_get_arrays(0)!=expected_mesh.surface_get_arrays(0) or actual_mesh.get_aabb()!=expected_mesh.get_aabb() or actual_mesh.surface_get_material(0)!=expected_mesh.surface_get_material(0):
					push_error("FAIL: branch geometry parity "+family+" style "+str(style))
					failures+=1
		Trees.branch_cache.erase(family+":0")
		Trees.branch_cache.erase(family+":1")
		Trees.fallen_cache.erase(family)
	print("TAMU_BRANCH_SOURCE_PACK ",JSON.stringify({"styles":160,"nonempty":branch_count,"generated_us":branch_generated_us,"loaded_us":branch_loaded_us,"failures":failures}))
	print("TAMU_TREE_GREEDY ",JSON.stringify({"original_triangles":old_wood_triangles,"merged_triangles":new_wood_triangles,"families":Hybrid.ALL_VARIANTS.size()}))
	print("TAMU_TREE_SOURCE_PACK ",JSON.stringify({"families":Hybrid.ALL_VARIANTS.size(),"bytes":total_bytes,"generated_us":generated_us,"loaded_us":loaded_us,"failures":failures}))
	print("TREE_SOURCE_PACK_FAILURES=",failures)
	quit(0 if failures==0 else 1)

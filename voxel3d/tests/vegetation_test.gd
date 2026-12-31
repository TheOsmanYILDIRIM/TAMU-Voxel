extends SceneTree
const Plants = preload("res://voxel3d/vegetation.gd")
const World = preload("res://voxel3d/world.gd")
var failures := 0
func check(ok: bool, msg: String) -> void:
	if ok: print("PASS: ",msg)
	else:
		failures+=1
		printerr("FAIL: ",msg)
# Compare the complete indexed triangle stream (including winding, UV and normal)
# against the original unindexed generator. Vertex-count-only tests cannot
# prove geometry equality after indexing.
func exact_card(mesh: ArrayMesh, segments: int) -> bool:
	var reference: Array=Plants.card_mesh(segments).surface_get_arrays(0)
	var candidate: Array=mesh.surface_get_arrays(0)
	var indices: PackedInt32Array=candidate[Mesh.ARRAY_INDEX]
	if indices.size()!=segments*12 or candidate[Mesh.ARRAY_VERTEX].size()!=4*(segments+1): return false
	for i: int in range(indices.size()):
		var j:=indices[i]
		for channel: int in [Mesh.ARRAY_VERTEX,Mesh.ARRAY_NORMAL,Mesh.ARRAY_TEX_UV]:
			if not candidate[channel][j].is_equal_approx(reference[channel][i]): return false
	return true
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var world := World.new()
	root.add_child(world)
	world.setup(20261205,false,{})
	world.rebuild_decor()
	var plants: Plants=world.vegetation
	check(plants!=null and plants.plant_count>100,"B01–B03 actual surface vegetation")
	check(plants.family_counts[0]>0 and plants.family_counts[1]>0 and plants.family_counts[2]>0,"all three families generated")
	print("TAMU_VEGETATION_COUNTS ",plants.family_counts," regions=",plants.batches.size())
	check(not DisplayServer.get_name()=="headless","real rendering backend for MultiMesh transform readback")
	check(exact_card(plants.static_mesh,1),"normal crossed cards exactly 4 triangles")
	check(exact_card(plants.curved_mesh,4),"shared curved cards exactly 16 triangles")
	check(plants.pool.instance_count==Plants.POOL_LIMIT and plants.pool.visible_instance_count==0,"bounded initially empty pool")
	var image := Plants.ATLAS.get_image()
	check(image.get_width()==640 and image.get_height()==384 and image.has_mipmaps(),"packed atlas resolution and mipmaps")
	var nonphysics := true
	for node: Node in plants.get_children():
		nonphysics=nonphysics and node is MultiMeshInstance3D and node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	check(nonphysics,"only batches; no plant physics or dynamic shadow casting")
	check(not plants.contacts_due(Plants.TICK*0.5) and plants.contacts_due(Plants.TICK),"actor snapshot needed only at original contact tick")
	var key: Vector2i=plants.records.keys()[0]
	var record: Dictionary=plants.records[key]
	var tr: Transform3D=record.transform
	plants.tick(0.1,{"actor":tr.origin-Vector3(0.6,0,0)},null)
	plants.tick(0.1,{"actor":tr.origin+Vector3(0.6,0,0)},null)
	check(plants.active.has(key) and plants.pool.visible_instance_count>0,"swept crossing activates pool")
	check(plants.checked_last<100,"local contact grid, no full plant scan")
	var cards: MultiMesh=plants.batches[record.region].cards.multimesh
	check(cards.get_instance_transform(record.slot).basis.x.length()<0.001,"static card hidden during bend")
	for i: int in range(50): plants.tick(0.1,{},null)
	check(plants.active.is_empty() and plants.pool.visible_instance_count==0,"all transient records expire")
	check(cards.get_instance_transform(record.slot).is_equal_approx(tr),"static transform restored")
	# A real camera looking away from the contacted plant must release the record.
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position=tr.origin+Vector3(0,2,5)
	camera.look_at(camera.position+Vector3.BACK,Vector3.UP)
	camera.current=true
	plants.contact_segment(tr.origin-Vector3(0.6,0,0),tr.origin+Vector3(0.6,0,0),camera)
	check(not plants.active.has(key),"offscreen contact does not allocate a record")
	plants.contact_segment(tr.origin-Vector3(0.6,0,0),tr.origin+Vector3(0.6,0,0),null)
	plants.tick(0.1,{},camera)
	check(not plants.active.has(key),"offscreen active record released immediately")
	var count := plants.plant_count
	plants.rebuild_near(Vector2i.ZERO,1)
	check(plants.plant_count==count and plants.records.size()==count,"deterministic local rebuild")
	world.free()
	print("vegetation failures=",failures)
	quit(failures)

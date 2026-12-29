extends SceneTree
const Visual = preload("res://voxel3d/yosun_gezgincigi.gd")
const Preview = preload("res://voxel3d/yosun_gezgincigi_preview.gd")
var failures := 0
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1; push_error("FAIL: "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	check(Visual.load_source(),"C04 archive loads")
	if failures>0: quit(1); return
	var game: Node3D = load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.show_settings()
	var found := false
	for node: Node in game.overlay.find_children("*","Button",true,false):
		if node.text=="Yosun Gezginciği animasyonlarını incele":
			node.pressed.emit(); found=true; break
	check(found and is_instance_valid(game.customization_layer),"actual C04 settings button")
	if failures>0: quit(1); return
	var ui := game.customization_layer.get_child(0) as Preview
	await process_frame
	await process_frame
	check(ui!=null and is_instance_valid(ui.animal) and ui.animal.model!=null and game.paused_game,"C04 private preview loads and pauses world")
	if failures>0: quit(1); return
	ui.playing=false
	var a := ui.animal
	check(a.scale.is_equal_approx(Vector3.ONE*0.5),"candidate size on actual preview instance")
	var rest_vertices: PackedVector3Array=Visual.shared_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var lo := rest_vertices[0]; var hi := lo
	for vertex: Vector3 in rest_vertices:
		lo=lo.min(vertex); hi=hi.max(vertex)
	var physical := (hi-lo)*a.scale
	check(physical.distance_to(Vector3(1.085511446,0.754274905,0.796048045))<0.0001,"rest size in world metres")
	check(is_equal_approx(a.to_global(Vector3.RIGHT).distance_to(a.to_global(Vector3.ZERO)),0.5),"preview actual world unit conversion")
	check(a.skeleton.get_bone_count()==24 and a.model.mesh==Visual.shared_mesh and a.model.skin==Visual.shared_skin,"native rig and shared mesh")
	check(a.model.mesh.surface_get_array_index_len(0)==1668 and Visual.shared_material.albedo_texture.get_size()==Vector2(512,512),"approved triangles and texture")
	check(Visual.shared_material.roughness==1.0 and Visual.shared_material.metallic==0.0 and Visual.shared_material.metallic_specular==0.0 and Visual.shared_material.specular_mode==BaseMaterial3D.SPECULAR_DISABLED,"C04 matte material without glossy highlights")
	check(ui.viewport.own_world_3d and ui.selector.item_count==8,"isolated preview and all clips")
	var fixture: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://voxel3d/tests/c04_v3_pose_fixture.json"))
	var vertices: PackedVector3Array=Visual.shared_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array=Visual.shared_mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array=Visual.shared_mesh.surface_get_arrays(0)[Mesh.ARRAY_WEIGHTS]
	var max_error := 0.0
	for sample: Dictionary in fixture["samples"]:
		a.seek(str(sample["clip"]),float(sample["t"]))
		a.skeleton.force_update_all_bone_transforms()
		for i: int in range(fixture["indices"].size()):
			var index := int(fixture["indices"][i])
			var actual := Vector3.ZERO
			for j: int in range(4):
				var bone := joints[index*4+j]
				actual+=(a.skeleton.get_bone_global_pose(bone)*Visual.shared_skin.get_bind_pose(bone)*vertices[index])*weights[index*4+j]
			var expected := Visual.vec(sample["points"][i])
			max_error=maxf(max_error,actual.distance_to(expected))
	check(max_error<0.0001,"engine skin transforms match independent approved-source vertices")
	print("C04_SOURCE_VERTEX_ERROR_M=",max_error)
	for index: int in range(8):
		ui._select(index); ui.playing=false
		check(a.clip==Visual.CLIPS[index] and a.elapsed==0.0,"clip selection")
	a.seek("death",2.8); a.advance_preview(10.0)
	check(is_equal_approx(a.elapsed,2.8),"death final pose held")
	a.seek("walk",0.0); a.advance_preview(float(Visual.data["clips"]["walk"]["duration"]))
	check(is_zero_approx(a.elapsed),"walk loop seam")
	for i: int in range(8):
		ui._rotate(PI/4.0)
		var box: AABB=Visual.shared_mesh.custom_aabb
		for j: int in range(8):
			var screen := ui.camera.unproject_position(a.transform*box.get_endpoint(j))
			check(ui.viewport.get_visible_rect().has_point(screen),"animated bounds fit camera")
	a.seek("defend",11.0/30.0)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var image := ui.viewport.get_texture().get_image()
		check(image!=null and not image.is_empty(),"actual renderer image")
		if image!=null and not image.is_empty():
			var colors := {}
			for y: int in range(0,image.get_height(),8):
				for x: int in range(0,image.get_width(),8):
					colors[image.get_pixel(x,y).to_html()]=true
			check(colors.size()>30,"visible skinned model")
			check(image.save_png(OS.get_environment("RUNNER_TEMP").path_join("c04-v3-game.png"))==OK,"capture written")
	ui.dismissed.emit()
	check(game.customization_layer==null and not game.paused_game,"restore game pause state")
	print("C04_PREVIEW_FAILURES=",failures)
	quit(0 if failures==0 else 1)

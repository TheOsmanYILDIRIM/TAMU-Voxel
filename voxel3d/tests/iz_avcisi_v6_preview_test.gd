extends SceneTree
const Visual = preload("res://voxel3d/iz_avcisi_v6_preview_model.gd")
const Preview = preload("res://voxel3d/iz_avcisi_v6_preview.gd")
var failures := 0
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1; push_error("FAIL: "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	check(Visual.load_source(),"C05 V6 archive loads")
	if failures>0: quit(1); return
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.show_settings()
	var found := false
	for node: Node in game.overlay.find_children("*","Button",true,false):
		if node.text=="İz Avcısı V6 adayını incele":
			node.pressed.emit(); found=true; break
	check(found and is_instance_valid(game.customization_layer),"actual settings button")
	if failures>0: quit(1); return
	var ui := game.customization_layer.get_child(0) as Preview
	await process_frame
	await process_frame
	check(ui!=null and is_instance_valid(ui.animal) and ui.animal.model!=null and game.paused_game,"private preview and pause")
	if failures>0: quit(1); return
	ui.playing=false
	var a := ui.animal
	check(a.skeleton.get_bone_count()==38 and a.model.mesh==Visual.shared_mesh and a.model.skin==Visual.shared_skin,"native rig mesh skin")
	check(a.model.mesh.surface_get_array_index_len(0)==17322 and Visual.shared_material.albedo_texture.get_size()==Vector2(512,512),"triangles and texture")
	check(ui.viewport.own_world_3d and ui.selector.item_count==11,"all clips")
	var arrays := Visual.shared_mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array=arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array=arrays[Mesh.ARRAY_WEIGHTS]
	var fixture: Dictionary=Visual.data["fixture"]
	var max_error := 0.0
	for sample: Dictionary in fixture["samples"]:
		a.seek(str(sample["clip"]),float(sample["t"]))
		a.skeleton.force_update_all_bone_transforms()
		for i: int in range(fixture["indices"].size()):
			var index := int(fixture["indices"][i])
			var actual := Vector3.ZERO
			for q: int in range(4):
				var bone := joints[index*4+q]
				actual+=(a.skeleton.get_bone_global_pose(bone)*Visual.shared_skin.get_bind_pose(bone)*vertices[index])*weights[index*4+q]
			max_error=maxf(max_error,actual.distance_to(Visual.vec(sample["points"][i])))
	check(max_error<0.0001,"source fixture skin vertex parity")
	print("C05_V6_VERTEX_ERROR=",max_error)
	for i: int in range(11):
		ui._select(i); ui.playing=false
		check(a.clip==Visual.CLIPS[i] and a.elapsed==0.0,"clip selection")
	a.seek("death",2.8); a.advance_preview(10.0)
	check(is_equal_approx(a.elapsed,float(Visual.data["clips"]["death"]["duration"])),"death held")
	a.seek("walk",0.0); a.advance_preview(float(Visual.data["clips"]["walk"]["duration"]))
	check(is_zero_approx(a.elapsed),"walk loop")
	a.seek("attack",0.4)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var image := ui.viewport.get_texture().get_image()
		check(image!=null and not image.is_empty(),"actual rendered preview")
		if image!=null and not image.is_empty():
			var colors := {}
			for y: int in range(0,image.get_height(),8):
				for x: int in range(0,image.get_width(),8):
					colors[image.get_pixel(x,y).to_html()]=true
			check(colors.size()>30,"visible textured candidate")
			check(image.save_png(OS.get_environment("RUNNER_TEMP").path_join("c05-v6-preview.png"))==OK,"capture saved")
	ui.dismissed.emit()
	check(game.customization_layer==null and not game.paused_game,"pause restoration")
	print("C05_V6_PREVIEW_FAILURES=",failures)
	quit(0 if failures==0 else 1)

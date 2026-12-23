extends SceneTree
const Visual = preload("res://voxel3d/taskabuk.gd")
const Imp = preload("res://voxel3d/taskabuk_impostor.gd")
var failures := 0
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("FAIL: "+label)
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	check(Visual.load_source(),"native V5")
	check(Imp.available(),"all six baked sheets")
	check(not Imp.live_enabled,"opt-in default")
	for d: int in range(16):
		check(Imp.direction_index(TAU*d/16.0)==d,"direction")
	check(Imp.direction_index(-0.01)==0 and Imp.direction_index(TAU-0.01)==0,"angle wrap")
	check(Imp.frame_index(3.2,3.2,false,26)==25,"death hold")
	check(Imp.frame_index(1.65,1.65,true,20)==0,"loop wrap")
	if failures>0: quit(1); return
	var vp := SubViewport.new()
	vp.size=Vector2i(540,960)
	vp.own_world_3d=true
	vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color("#536044")
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	stage.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-66,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	stage.add_child(sun)
	var cam := Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.size=20
	stage.add_child(cam)
	cam.position=Vector3(0,0.5,0)+Imp.VIEW_OFFSET
	cam.look_at(Vector3(0,0.5,0))
	cam.current=true
	var a: Visual=Visual.new()
	a.impostor_mode=0
	a.position=-cam.global_basis.x*2.65
	stage.add_child(a)
	var b: Visual=Visual.new()
	b.impostor_mode=1
	b.position=cam.global_basis.x*2.65
	stage.add_child(b)
	for key: String in Imp.COUNTS:
		var tex := Imp.atlas(key)
		check(tex!=null,"atlas "+key)
		a.seek(key,0.4)
		b.seek(key,0.4)
		check(is_instance_valid(b.impostor) and b.impostor.visible and not b.model.visible,"single card "+key)
		check(a.model.visible,"native control")
	b.seek("step_up",1.0)
	check(b.model.visible and not b.impostor.visible,"terrain native fallback")
	b.seek("walk",0.4)
	cam.position.y+=10
	cam.look_at(Vector3(0,0.5,0))
	b.seek("walk",0.4)
	check(b.model.visible and not b.impostor.visible,"different pitch fallback")
	cam.position=Vector3(0,0.5,0)+Imp.VIEW_OFFSET
	cam.look_at(Vector3(0,0.5,0))
	a.rotation.y=PI/2.0
	b.rotation.y=PI/2.0
	a.seek("walk",0.4)
	b.seek("walk",0.4)
	check(b.impostor.visible and b.impostor.region_rect.position.x==4*Imp.TILE,"correct yaw tile")
	if DisplayServer.get_name()!="headless":
		await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		check(img!=null and not img.is_empty(),"comparison render")
		if img!=null:
			check(img.save_png(OS.get_environment("RUNNER_TEMP").path_join("c03-impostor-comparison.png"))==OK,"capture")
			# Compare translated silhouette and color, not only resource dimensions.
			var bg := img.get_pixel(0,0)
			var shift := roundi(5.3*float(vp.size.y)/cam.size)
			var union_count := 0
			var overlap := 0
			var color_error := 0.0
			for y: int in range(300,620):
				for x: int in range(0,vp.size.x-shift):
					var ca := img.get_pixel(x,y)
					var cb := img.get_pixel(x+shift,y)
					var aa := Vector3(ca.r-bg.r,ca.g-bg.g,ca.b-bg.b).length()>0.07
					var bb := Vector3(cb.r-bg.r,cb.g-bg.g,cb.b-bg.b).length()>0.07
					if aa or bb: union_count+=1
					if aa and bb:
						overlap+=1
						color_error+=Vector3(ca.r-cb.r,ca.g-cb.g,ca.b-cb.b).length()
			var iou := float(overlap)/maxf(1.0,float(union_count))
			var mae := color_error/maxf(1.0,float(overlap))
			print("C03_IMPOSTOR_VISUAL iou=",iou," color_error=",mae)
			check(overlap>1000 and iou>0.65 and mae<0.27,"actual GPU silhouette and color similarity")
	print("C03_IMPOSTOR_FAILURES=",failures)
	quit(0 if failures==0 else 1)

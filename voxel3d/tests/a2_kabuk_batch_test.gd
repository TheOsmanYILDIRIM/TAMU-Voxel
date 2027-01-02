extends SceneTree
const V=preload("res://voxel3d/kabuk_sirti.gd")
const B=preload("res://voxel3d/a2_kabuk_batch.gd")
const Contact=preload("res://voxel3d/a2_actor_contact_shadow.gd")
var receiver_mode:String="flat"
var shadow_metrics:Array[Dictionary]=[]
var stage:Node3D
var batch:B
var camera:Camera3D
var actors:Array[V]=[]
var checked:int=0
var failures:int=0
var metrics:Array[Dictionary]=[]

func _initialize()->void: call_deferred("run")

func check(ok:bool,tag:String)->void:
	checked+=1
	if not ok:
		failures+=1
		push_error("A2_BATCH_FAIL "+tag)

func ground(_p:Vector3)->float: return 0.0

func frames()->void:
	for i:int in range(4): await process_frame
	await RenderingServer.frame_post_draw

func draw_stats()->Dictionary:
	return {"draws":root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),"shadow_draws":root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),"objects":root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME),"primitives":root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)}

func pair(tag:String,offset:Vector3)->void:
	camera.position=offset
	camera.look_at(Vector3(0,0.45,0))
	batch.sync(actors,false)
	await frames()
	var before:=root.get_texture().get_image()
	var old:=draw_stats()
	batch.sync(actors,true)
	check(batch.members.size()==actors.size(),"batch membership "+tag)
	await frames()
	var after:=root.get_texture().get_image()
	var new:=draw_stats()
	check(not before.is_empty() and not after.is_empty(),"render "+tag)
	check(int(old.draws)-int(new.draws)>=actors.size()-1,"actual visible draw reduction "+tag)
	check(int(old.primitives)==int(new.primitives),"same visible triangles "+tag)
	check(int(old.shadow_draws)>=int(new.shadow_draws),"shadow draws not worse "+tag)
	var native_small:=before.duplicate() as Image
	var batch_small:=after.duplicate() as Image
	native_small.resize(480,270,Image.INTERPOLATE_LANCZOS)
	batch_small.resize(480,270,Image.INTERPOLATE_LANCZOS)
	var total:float=0.0
	var changed:int=0
	for y:int in range(270):
		for x:int in range(480):
			var a:=native_small.get_pixel(x,y); var b:=batch_small.get_pixel(x,y)
			var d:=maxf(absf(a.r-b.r),maxf(absf(a.g-b.g),absf(a.b-b.b)))
			total+=d
			if d>0.04: changed+=1
	var mean:=total/(480.0*270.0)
	check(mean<0.003 and changed<1300,"pixel parity "+tag)
	metrics.append({"tag":tag,"native":old,"batch":new,"mean_rgb_max_error":mean,"changed_pixels_gt_0_04":changed})
	var out:=OS.get_environment("A2_MOB_OUT")
	before.save_png(out.path_join(tag+"_native.png"))
	after.save_png(out.path_join(tag+"_batch.png"))
	var preview:=Image.create_empty(960,270,false,Image.FORMAT_RGB8)
	native_small.convert(Image.FORMAT_RGB8); batch_small.convert(Image.FORMAT_RGB8)
	preview.blit_rect(native_small,Rect2i(0,0,480,270),Vector2i.ZERO)
	preview.blit_rect(batch_small,Rect2i(0,0,480,270),Vector2i(480,0))
	print("A2_BATCH_VISUAL "+tag+" "+Marshalls.raw_to_base64(preview.save_jpg_to_buffer(0.82)))

func run()->void:
	stage=Node3D.new(); root.add_child(stage)
	var env:=WorldEnvironment.new(); env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(0.22,0.27,0.32)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color.WHITE; env.environment.ambient_light_energy=0.65
	stage.add_child(env)
	var light:=DirectionalLight3D.new(); stage.add_child(light)
	light.rotation_degrees=Vector3(-50,-35,0); light.shadow_enabled=true
	light.directional_shadow_max_distance=30.0
	var plane:=MeshInstance3D.new()
	var mesh:=PlaneMesh.new(); mesh.size=Vector2(20,20); plane.mesh=mesh
	var mat:=StandardMaterial3D.new(); mat.albedo_color=Color(0.31,0.38,0.26); mat.roughness=1.0
	plane.material_override=mat; stage.add_child(plane)
	camera=Camera3D.new(); stage.add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL; camera.size=8.0; camera.current=true
	batch=B.new(); stage.add_child(batch)
	for i:int in range(5):
		var v:=V.new(); stage.add_child(v)
		v.position=Vector3(float(i%3-1)*2.5,0,float(i/3)*2.5-1.25)
		v.rotation.y=float(i)*0.45
		v.heading=v.rotation.y
		actors.append(v)
		check(v.model!=null,"approved source "+str(i))
		for k:int in range(i*4+5): v.advance_motion(1.0/60.0,"walk",0.012,0.0)
	# Independent frame indices, phases and transition weights in the same draw.
	actors[1].advance_motion(0.04,"trot",0.02,0.0)
	actors[2].terrain_pose("step_up",Vector3(0,0,0.35),Vector3.ZERO,0.0,Callable(self,"ground"))
	actors[3].die(1); actors[3].advance_motion(0.09,"idle",0.0,0.0)
	await pair("front_transition",Vector3(0,4,10))
	for v:V in actors: v.advance_motion(0.09,"idle",0.0,0.0)
	await pair("side",Vector3(10,4,0))
	await pair("back",Vector3(0,4,-10))
	await pair("top",Vector3(0,13,0.01))
	var uploads:=batch.upload_count
	batch.sync(actors,true)
	check(batch.upload_count==uploads,"unchanged no upload")
	actors[0].hide()
	batch.sync(actors,true)
	check(batch.members.size()==4 and not batch.members.has(actors[0]),"hidden actor excluded")
	actors[0].show()
	actors[1].model.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.sync(actors,true)
	check(not batch.members.has(actors[1]) and actors[1].model.visible,"shadow mismatch fallback")
	batch.sync(actors,false)
	check(not batch.visible,"disabled batch hidden")
	for v:V in actors: check(v.model.visible,"native restored")
	actors[1].model.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	await contact_trial(light,env)
	print("A2_BATCH_METRIC ",JSON.stringify({"checked":checked,"failures":failures,"metrics":metrics,"upload_bytes":batch.upload_bytes,"uploads":batch.upload_count,"triangles_per_actor":800,"actor_count":5}))
	stage.free()
	quit(0 if failures==0 else 1)

# Synthetic receiver fixture with actual approved VAT meshes and real GL.
# A step crossing and cave intentionally fall back, not a claim of world integration.
func receiver(rect:Rect2,_root_y:float)->float:
	if receiver_mode=="cave": return NAN
	if receiver_mode=="step":
		if rect.position.x<0.0 and rect.end.x>0.0: return NAN
		return 0.2 if rect.position.x>=0.0 else 0.0
	return 0.0

func shadow_entries()->Array[Dictionary]:
	var entries:Array[Dictionary]=[]
	for v:V in actors:
		entries.append({"mesh":v.model,"center":v.global_position,"yaw":v.global_rotation.y,"half":Vector2(0.65,1.10),"visible":v.is_visible_in_tree(),"batched":batch.members.has(v)})
	return entries

func contact_trial(light:DirectionalLight3D,env:WorldEnvironment)->void:
	var contact:=Contact.new(); stage.add_child(contact)
	# Reset pose-independent shadow experiment layout. Use all five real meshes.
	for i:int in range(actors.size()):
		actors[i].position=Vector3(float(i%3-1)*2.7,0.0,float(i/3)*2.7-1.35)
	var card:=MeshInstance3D.new()
	var q:=QuadMesh.new(); q.size=Vector2(1.4,0.7); card.mesh=q
	var cm:=StandardMaterial3D.new(); cm.albedo_color=Color(0.27,0.55,0.35,0.45)
	cm.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA; cm.cull_mode=BaseMaterial3D.CULL_DISABLED
	card.material_override=cm; card.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(card); card.position=Vector3(0,0.35,-1.7)
	var out:=OS.get_environment("A2_MOB_OUT")
	var views:Array[Vector3]=[Vector3(0,4,10),Vector3(10,4,0),Vector3(0,4,-10),Vector3(0,13,0.01)]
	for i:int in range(4):
		var clock:=float(i)/4.0
		var day:=Contact.daylight(clock)
		light.rotation_degrees=Vector3(-38.0-day*28.0,-40,0)
		light.light_energy=day*0.82
		env.environment.ambient_light_energy=0.30+day*0.32
		camera.position=views[i]; camera.look_at(Vector3(0,0.45,0))
		contact.restore(); batch.sync(actors,true)
		await frames()
		var native:=root.get_texture().get_image()
		var old:=draw_stats()
		contact.sync(shadow_entries(),clock,Callable(self,"receiver"),true)
		batch.sync(actors,true,contact.suppressed)
		check(contact.suppressed.size()==5 and batch.members.size()==5,"contact + VAT membership "+str(i))
		check(batch.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"VAT cast disabled "+str(i))
		await frames()
		var candidate:=root.get_texture().get_image()
		var newer:=draw_stats()
		check(not native.is_empty() and not candidate.is_empty(),"contact actual render "+str(i))
		native.save_png(out.path_join("contact_%02d_native.png"%(i*6)))
		candidate.save_png(out.path_join("contact_%02d_proxy.png"%(i*6)))
		shadow_metrics.append({"hour":i*6,"native":old,"proxy":newer,"logical_actor_casters":0,"proxy_triangles":10})
		var uploads_before:=contact.uploads
		contact.sync(shadow_entries(),clock,Callable(self,"receiver"),true)
		check(contact.uploads==uploads_before,"unchanged contact upload "+str(i))
	# Moving actor shadow follows interpolated root, no baked old location.
	var previous:=contact.last_buffer.duplicate()
	actors[1].position.x+=0.8
	contact.sync(shadow_entries(),0.75,Callable(self,"receiver"),true)
	batch.sync(actors,true,contact.suppressed)
	check(previous!=contact.last_buffer,"moving contact updates")
	check(is_equal_approx(contact.last_buffer[15]-previous[15],0.8),"contact follows actor X exactly")
	await frames()
	root.get_texture().get_image().save_png(out.path_join("contact_moved.png"))
	actors[1].position.x=0.0
	# Actual raised step geometry under the right half. Ambiguous footprint
	# must fall back to original caster rather than projecting onto wrong floor.
	var step:=MeshInstance3D.new(); var box:=BoxMesh.new()
	box.size=Vector3(5,0.2,8); step.mesh=box; step.position=Vector3(2.5,0.1,0)
	stage.add_child(step)
	receiver_mode="step"
	for v:V in actors:
		if v.position.x>0.0: v.position.y=0.2
	contact.sync(shadow_entries(),0.5,Callable(self,"receiver"),true)
	batch.sync(actors,true,contact.suppressed)
	check(not contact.suppressed.has(actors[1].model),"step fallback native")
	check(actors[1].model.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"step restores original cast")
	camera.position=Vector3(5,5,9); camera.look_at(Vector3(0,0.45,0))
	await frames()
	root.get_texture().get_image().save_png(out.path_join("contact_step.png"))
	receiver_mode="cave"
	contact.sync(shadow_entries(),0.5,Callable(self,"receiver"),true)
	batch.sync(actors,true,contact.suppressed)
	check(contact.suppressed.is_empty() and not contact.visible,"cave fallback")
	check(batch.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"cave restores batch caster")
	light.light_energy=0.13; env.environment.ambient_light_energy=0.32
	await frames()
	root.get_texture().get_image().save_png(out.path_join("contact_cave_fallback.png"))
	receiver_mode="flat"
	contact.restore(); batch.sync(actors,false)
	for v:V in actors: check(v.model.visible and v.model.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"contact disabled native restore")
	check(is_equal_approx(Contact.daylight(0.0),Contact.daylight(1.0)) and Contact.shadow_offset(0.0).is_equal_approx(Contact.shadow_offset(1.0)),"midnight wrap")
	print("A2_CONTACT_METRIC ",JSON.stringify({"hours":shadow_metrics,"upload_bytes":contact.upload_bytes,"uploads":contact.uploads,"receiver_checks":contact.receiver_checks,"fallback_step":true,"fallback_cave":true,"failures":failures}))
	contact.queue_free()

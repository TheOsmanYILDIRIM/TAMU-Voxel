extends SceneTree
const V=preload("res://voxel3d/kabuk_sirti.gd")
const B=preload("res://voxel3d/a2_kabuk_batch.gd")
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
	print("A2_BATCH_METRIC ",JSON.stringify({"checked":checked,"failures":failures,"metrics":metrics,"upload_bytes":batch.upload_bytes,"uploads":batch.upload_count,"triangles_per_actor":800,"actor_count":5}))
	stage.free()
	quit(0 if failures==0 else 1)

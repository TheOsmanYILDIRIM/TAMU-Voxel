extends SceneTree
const Scripts: Array[Script]=[preload("res://voxel3d/woodland_deer.gd"),preload("res://voxel3d/fisilti_tavsani.gd"),preload("res://voxel3d/iz_avcisi.gd"),preload("res://voxel3d/kabuk_sirti.gd"),preload("res://voxel3d/taskabuk.gd"),preload("res://voxel3d/yosun_gezgincigi.gd"),preload("res://voxel3d/kirikdis_visual.gd")]
const Names=["woodland_deer","fisilti_tavsani","iz_avcisi","kabuk_sirti","taskabuk","yosun_gezgincigi","kirikdis_visual"]
const R=preload("res://voxel3d/mob_runtime.gd")
const DT=1.0/60.0
var failures:int=0
var checked:int=0
var stage:Node3D
var camera:Camera3D
var actors:Array[Node3D]=[]
var original:Array[Node3D]=[]
var max_error:float=0.0

func _initialize()->void: call_deferred("run")
func check(ok:bool,tag:String)->void:
	checked+=1
	if not ok:
		failures+=1
		if failures<12: push_error("A2_MOB_FAIL "+tag)

func ground(_p:Vector3)->float: return 0.0

func point(i:int,frame:int)->Vector3:
	return Vector3(float(i%7-3)*3.0+float(frame)*DT*0.20,float(0),float(i/7-1)*3.5+float(frame)*DT*(0.3+float(i%3)*0.1))

func drive(nodes:Array[Node3D],frame:int)->void:
	var gait: String="walk" if frame<32 or frame>=64 else "idle"
	for i:int in range(nodes.size()):
		var v:Variant=nodes[i]
		var p:=point(i,frame if frame<32 else (32 if frame<64 else frame-32))
		var yaw:=0.25 if frame<64 else 0.8
		v.position=p
		match i%7:
			0,1,4,5: v.advance(p,DT,gait,Callable(self,"ground"),true)
			2: v.advance(p,yaw,DT,gait,0,Callable(self,"ground"),true)
			3:
				v.heading=yaw
				v.rotation.y=yaw
				v.advance_motion(DT,gait,0.01 if gait=="walk" else 0.0,0.0)
			6: v.seek(gait,float(frame)*DT)

func skeleton_of(v:Node3D)->Skeleton3D:
	for c:Node in v.get_children():
		if c is Skeleton3D: return c
	return null

func compare()->void:
	for i:int in range(actors.size()):
		var a:Variant=actors[i]; var b:Variant=original[i]
		check(a.position==b.position and a.rotation.is_equal_approx(b.rotation),"root "+str(i))
		if i%7==3:
			for key:String in ["frames","frame_mix","previous_frames","previous_mix","transition"]:
				check(a.material.get_shader_parameter(key)==b.material.get_shader_parameter(key),"atlas uniform "+key)
			continue
		var sa:=skeleton_of(a); var sb:=skeleton_of(b)
		check(sa!=null and sb!=null,"rig "+str(i))
		if sa==null or sb==null: continue
		for bone:int in range(sa.get_bone_count()):
			var pa:=sa.get_bone_pose_position(bone)
			var pb:=sb.get_bone_pose_position(bone)
			var qa:=sa.get_bone_pose_rotation(bone)
			var qb:=sb.get_bone_pose_rotation(bone)
			max_error=maxf(max_error,pa.distance_to(pb))
			check(pa==pb and qa==qb,"exact local pose "+str(i)+":"+str(bone))
		if i%7==1: check(a.lid==b.lid,"blink")

func capture(tag:String,offset:Vector3)->void:
	camera.position=offset
	camera.look_at(Vector3.ZERO)
	for n:int in range(3): await process_frame
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	check(not img.is_empty(),"render "+tag)
	if img.is_empty(): return
	var dir:=OS.get_environment("A2_MOB_OUT")
	DirAccess.make_dir_recursive_absolute(dir)
	check(img.save_png(dir.path_join(tag+".png"))==OK,"png "+tag)
	img.resize(640,360,Image.INTERPOLATE_LANCZOS)
	print("A2_MOB_VISUAL "+tag+" "+Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.78)))

func run()->void:
	stage=Node3D.new(); root.add_child(stage)
	var env:=WorldEnvironment.new(); env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(0.22,0.27,0.32)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color.WHITE
	env.environment.ambient_light_energy=0.7
	stage.add_child(env)
	var light:=DirectionalLight3D.new(); stage.add_child(light)
	light.rotation_degrees=Vector3(-50,-30,0)
	light.shadow_enabled=true
	camera=Camera3D.new(); stage.add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL; camera.size=24.0
	camera.position=Vector3(10,17,20); camera.look_at(Vector3.ZERO); camera.current=true
	for i:int in range(21):
		var kind:=i%7
		var a:Node3D=Scripts[kind].new()
		var ref:Script=load("res://voxel3d/tests/a2_reference_"+Names[kind]+".gd")
		var b:Node3D=ref.new()
		stage.add_child(a); stage.add_child(b)
		b.hide()
		actors.append(a); original.append(b)
		a.position=point(i,0); b.position=a.position
		if kind==4: a.set("impostor_mode",0); b.set("impostor_mode",0)
		if kind==2:
			a.call("reset_motion",a.position,0.0); b.call("reset_motion",b.position,0.0)
		elif kind in [0,1,4,5]:
			a.call("reset_motion",a.position,Callable(self,"ground")); b.call("reset_motion",b.position,Callable(self,"ground"))
	var old_us:int=0
	var new_us:int=0
	for frame:int in range(96):
		var start:=Time.get_ticks_usec()
		if frame%2==0:
			drive(original,frame); old_us+=Time.get_ticks_usec()-start
			start=Time.get_ticks_usec(); drive(actors,frame); new_us+=Time.get_ticks_usec()-start
		else:
			drive(actors,frame); new_us+=Time.get_ticks_usec()-start
			start=Time.get_ticks_usec(); drive(original,frame); old_us+=Time.get_ticks_usec()-start
		compare()
		if frame==20:
			await capture("walk_front",Vector3(0,12,20))
			await capture("walk_side",Vector3(22,12,0))
		if frame==48: await capture("idle_back",Vector3(0,12,-20))
		if frame==86: await capture("walk_top",Vector3(0,24,0.01))
	var stats:Array[Dictionary]=[]
	for k:int in [1,2,4,5,6]:
		var cache:Variant=actors[k].get("decoded_frames")
		check(cache.frames.size()<=64,"bounded cache")
		stats.append({"species":Names[k],"hits":cache.hits,"misses":cache.misses,"frames":cache.frames.size()})
	# Same shared render pass, no change to exact per-actor culling.
	var a_runtime:=R.new(); var b_runtime:=R.new()
	var records:Dictionary={}
	for i:int in range(21):
		records[str(i)]={"body":actors[i],"health":100.0,"state":"idle","cell":Vector2i.ZERO,"target":Vector2i.ZERO}
	a_runtime.register_source(records,"herbivore","prey")
	b_runtime.register_source(records,"herbivore","prey")
	a_runtime.begin_step(DT,Vector3.ZERO); b_runtime.begin_step(DT,Vector3.ZERO)
	var budget:Dictionary={"poses":16}
	a_runtime.shared_budget=budget; b_runtime.shared_budget=budget
	a_runtime.begin_render(DT,Vector3.ZERO,camera); b_runtime.begin_render(DT,Vector3.ZERO,camera)
	check(budget.has("_a2_frustum") and is_same(a_runtime.frustum_planes,b_runtime.frustum_planes),"shared camera snapshot")
	check(a_runtime.drawn_flags==b_runtime.drawn_flags,"same culling")
	print("A2_MOB_COST ",JSON.stringify({"actors":21,"frames":96,"baseline_pose_cpu_us":old_us,"candidate_pose_cpu_us":new_us,"cache":stats,"max_position_error":max_error,"checked":checked,"failures":failures}))
	stage.free()
	quit(0 if failures==0 else 1)

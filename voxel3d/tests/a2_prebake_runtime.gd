extends SceneTree
const Runtime=preload("res://voxel3d/tamu3d_runtime.gd")
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const Surface=preload("res://voxel3d/tamu3d_surface_backend.gd")
const SEED=20261205
var failures:int=0
var checked:int=0
var root_dir:String
var stage:Node3D
var camera:Camera3D
var runtime:Runtime

class FactsPage extends Node3D:
	var sector:Vector2i
	var generator:Source
	var heights:Dictionary={}

func check(ok:bool,label:String) -> void:
	checked+=1
	if not ok:
		failures+=1
		push_error("A2_RUNTIME_FAIL "+label)

func _initialize() -> void:
	call_deferred("run")

func screenshot(tag:String,offset:Vector3,target:Vector3) -> void:
	camera.position=target+offset
	camera.look_at(target)
	for i:int in range(5): await process_frame
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	check(not img.is_empty(),"capture "+tag)
	if img.is_empty(): return
	var out:=OS.get_environment("A2_CAPTURE_DIR")
	DirAccess.make_dir_recursive_absolute(out)
	check(img.save_png(out.path_join(tag+".png"))==OK,"png "+tag)
	img.resize(512,288,Image.INTERPOLATE_LANCZOS)
	print("A2_VISUAL "+tag+" "+Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.76)))

func setup_runtime() -> Runtime:
	var node:=Runtime.new()
	node.cache.enable_disk(root_dir)
	stage.add_child(node)
	node.configure(SEED,false,false,Vector2i.ZERO)
	return node

func wait_prebake(node:Runtime) -> bool:
	var deadline:=Time.get_ticks_msec()+240000
	while Time.get_ticks_msec()<deadline:
		if node.prebake_done==node.prebake_total and node.prebake_total>0 and node.worker==null: return true
		await process_frame
	return false

func run() -> void:
	root_dir="user://a2_runtime_"+str(Time.get_ticks_usec())
	stage=Node3D.new()
	root.add_child(stage)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(0.30,0.42,0.55)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color(0.85,0.90,1)
	env.environment.ambient_light_energy=0.55
	stage.add_child(env)
	var sun:=DirectionalLight3D.new()
	stage.add_child(sun)
	sun.rotation_degrees=Vector3(-48,-40,0)
	sun.light_energy=1.1
	camera=Camera3D.new()
	stage.add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=100
	camera.position=Vector3(60,65,70)
	camera.look_at(Vector3(-20,3,0))
	camera.current=true
	runtime=setup_runtime()
	check(runtime.request_prebake(Vector2i.ZERO,2),"explicit selected 25")
	runtime.set_frame(Vector2i.ZERO,Vector3.ZERO,38,20,camera,true)
	var start:=Time.get_ticks_usec()
	check(await wait_prebake(runtime),"selected region completed before world registration")
	print("A2_RUNTIME_COLD ",JSON.stringify({"us":Time.get_ticks_usec()-start,"prebake":runtime.statistics().prebake,"disk":runtime.cache.disk.statistics()}))
	check(runtime.prebake_generated==25,"25 first bakes")
	runtime.free()
	await process_frame
	runtime=setup_runtime()
	check(runtime.request_prebake(Vector2i.ZERO,1),"selected reopened 9")
	runtime.set_frame(Vector2i.ZERO,Vector3.ZERO,38,20,camera,true)
	start=Time.get_ticks_usec()
	check(await wait_prebake(runtime),"reopened region complete")
	check(runtime.prebake_generated==0 and runtime.prebake_done==9,"reopen zero generation")
	print("A2_RUNTIME_REOPEN ",JSON.stringify({"us":Time.get_ticks_usec()-start,"prebake":runtime.statistics().prebake,"disk":runtime.cache.disk.statistics()}))
	# Actual runtime publish with two adjacent live page sources and procedural halos.
	for k:Vector2i in [Vector2i.ZERO,Vector2i.LEFT]:
		var src:=Source.new()
		check(src.configure_cached(SEED,false,{},false,k,runtime.cache,runtime.cache.epoch()) and src.cache_hit,"disk resident facts "+str(k))
		var page:=FactsPage.new()
		page.sector=k
		page.generator=src
		stage.add_child(page)
		runtime.register_page(page)
	runtime.set_frame(Vector2i.ZERO,Vector3(-20,0,0),60,20,camera,true)
	var deadline:=Time.get_ticks_msec()+120000
	var frame_work:Array[int]=[]
	while Time.get_ticks_msec()<deadline:
		var began:=Time.get_ticks_usec()
		runtime.set_frame(Vector2i.ZERO,Vector3(-20,0,0),60,20,camera,true)
		frame_work.append(Time.get_ticks_usec()-began)
		if runtime.surface.active.has(Vector2i.ZERO) and runtime.surface.active.has(Vector2i.LEFT): break
		await process_frame
	check(runtime.surface.active.has(Vector2i.ZERO) and runtime.surface.active.has(Vector2i.LEFT),"two real native terrain pages")
	check(runtime.errors.is_empty(),"runtime publish errors")
	check(runtime.halo_borders.size()<=32,"32 halo cache retained")
	check(runtime.halo_cache_hits>0,"halo reuse")
	for row:Dictionary in runtime.surface_preparation_history:
		for sample:Dictionary in row.halo_samples:
			check(bool(sample.cached),"halo read disk, no generation")
	frame_work.sort()
	print("A2_RUNTIME_PUBLISH ",JSON.stringify({"set_frame_p95_us":frame_work[mini(frame_work.size()-1,floori(frame_work.size()*0.95))] if not frame_work.is_empty() else -1,"stats":runtime.statistics()}))
	if failures==0:
		var old: Dictionary=runtime.surface.pages[Vector2i.LEFT].duplicate(true)
		await screenshot("surface-west",Vector3(-45,65,70),Vector3(-24,4,0))
		await screenshot("surface-east",Vector3(45,60,-70),Vector3(-24,4,0))
		runtime.set_frame(Vector2i.LEFT,Vector3(20,0,0),60,20,camera,false)
		await process_frame
		check(runtime.surface.active.has(Vector2i.LEFT),"negative rebase")
		check(runtime.surface.pages[Vector2i.LEFT].smooth==old.smooth,"rebase exact smooth")
		await screenshot("surface-rebased",Vector3(20,105,0.1),Vector3(20,4,0))
	print("TAMU_A2_RUNTIME_PARITY ",JSON.stringify({"checked":checked,"failures":failures}))
	stage.free()
	quit(0 if failures==0 else 1)

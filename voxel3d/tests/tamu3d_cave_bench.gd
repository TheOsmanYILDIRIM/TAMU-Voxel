extends SceneTree
const S=preload("res://voxel3d/scale.gd")
const Sampler=preload("res://voxel3d/a2_terrain_sampler.gd")
const Backend=preload("res://voxel3d/tamu3d_cave_backend.gd")
var mode: String
var scene: Node3D
var oracle: RefCounted
var samples: Array[int]=[]
var failed: bool=false

func _initialize() -> void:
	call_deferred("run")

func snapshot(label: String,extra: Dictionary={}) -> void:
	var data:=extra.duplicate()
	data["mode"]=mode; data["phase"]=label
	data["static_bytes"]=OS.get_static_memory_usage()
	data["static_peak_bytes"]=OS.get_static_memory_peak_usage()
	# procfs reports length zero, so Godot's regular-file read may return empty.
	var output: Array=[]
	var status_code:=OS.execute("/bin/cat",["/proc/"+str(OS.get_process_id())+"/status"],output)
	if status_code!=0 or output.is_empty():
		assert_ok(false,"procfs RSS unreadable")
		return
	for line: String in String(output[0]).split("\n"):
		if line.begins_with("VmRSS:") or line.begins_with("VmHWM:"):
			var pieces:=line.split(" ",false)
			data[line.get_slice(":",0)+"_KiB"]=int(line.get_slice(":",1).strip_edges().get_slice(" ",0))
	assert_ok(data.has("VmRSS_KiB") and data.has("VmHWM_KiB") and int(data.VmRSS_KiB)>0 and int(data.VmHWM_KiB)>=int(data.VmRSS_KiB),"positive RSS/HWM")
	print("TAMU_A3_MEMORY ",JSON.stringify(data))

func settle() -> void:
	await physics_frame; await physics_frame; await physics_frame
	for i: int in range(8): await process_frame

func ray_ok() -> bool:
	var query:=PhysicsRayQueryParameters3D.create(Vector3(0.1,30,0.1),Vector3(0.1,-1,0.1),1)
	return not scene.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func assert_ok(ok: bool,label: String) -> void:
	if not ok:
		failed=true
		push_error("A3 bench: "+label)

func candidate_cycle(label: String) -> void:
	var sample:=Sampler.new()
	var start:=Time.get_ticks_usec()
	sample.configure(20261205,true)
	var facts_us:=Time.get_ticks_usec()-start
	var variant: String="optimized" if mode=="candidate" else mode
	var data:=Backend.prepare_page(sample,{},"cave",Vector2i.ZERO,1,{},variant)
	var prepared: Dictionary=data.metrics.duplicate()
	prepared["facts_us"]=facts_us
	snapshot(label+"_prepared",prepared)
	var node:=Backend.new(); scene.add_child(node)
	node.set_view(Vector3.ZERO,100,100)
	assert_ok(node.publish_page(data,1),"begin")
	data.clear()
	var intervals: Array[int]=[]
	var count:=0
	while true:
		var began:=Time.get_ticks_usec()
		var done:=node.pump_publish(1,1,2000)
		await process_frame
		intervals.append(Time.get_ticks_usec()-began)
		count+=1
		if count==50: snapshot(label+"_half_staged")
		if done: break
	snapshot(label+"_fully_staged")
	assert_ok(Backend.commit_group([node],1),"commit")
	await settle()
	assert_ok(ray_ok(),"resident ray")
	intervals.sort()
	var stats:=node.statistics()
	stats["wall_interval_max_us"]=intervals.back()
	stats["wall_interval_p95_us"]=intervals[ceili(intervals.size()*0.95)-1]
	snapshot(label+"_resident",stats)
	start=Time.get_ticks_usec()
	assert_ok(node.park(),"park")
	await settle()
	assert_ok(not ray_ok(),"park ray")
	snapshot(label+"_parked",{"wall_us":Time.get_ticks_usec()-start})
	start=Time.get_ticks_usec()
	assert_ok(node.resume(),"resume")
	await settle()
	assert_ok(ray_ok(),"resume ray")
	snapshot(label+"_warm_resident",{"wall_us":Time.get_ticks_usec()-start})
	assert_ok(node.dispose(),"evict")
	sample=null; data={}
	await process_frame; await settle()
	assert_ok(not ray_ok(),"evicted ray")
	snapshot(label+"_evicted")

func native_cycle(label: String) -> void:
	var start:=Time.get_ticks_usec()
	var source: RefCounted=oracle.make_facts(20261205,false,Vector2i.ZERO)
	snapshot(label+"_prepared",{"facts_us":Time.get_ticks_usec()-start})
	var node: Node3D=oracle.make_reference(source)
	scene.add_child(node)
	var deadline:=Time.get_ticks_msec()+90000
	while Time.get_ticks_msec()<deadline and not oracle.ready(node,source): await create_timer(0.1).timeout
	assert_ok(oracle.ready(node,source),"native ready")
	await settle()
	assert_ok(ray_ok(),"native resident ray")
	snapshot(label+"_resident",{"wall_us":Time.get_ticks_usec()-start})
	# Native fixture keeps geometry resident: hide and disable collision layer
	# without deleting viewer, equivalent to candidate resident park.
	var terrain: Node3D=node.get_node("Terrain")
	start=Time.get_ticks_usec()
	node.hide(); terrain.set("collision_layer",0)
	await settle()
	assert_ok(not ray_ok(),"native park ray")
	snapshot(label+"_parked",{"wall_us":Time.get_ticks_usec()-start})
	start=Time.get_ticks_usec()
	node.show(); terrain.set("collision_layer",1)
	await settle()
	assert_ok(ray_ok(),"native resume ray")
	snapshot(label+"_warm_resident",{"wall_us":Time.get_ticks_usec()-start})
	node.free(); source=null
	await settle()
	assert_ok(not ray_ok(),"native evicted ray")
	snapshot(label+"_evicted")

func run() -> void:
	mode=OS.get_environment("A3_BENCH_MODE")
	scene=Node3D.new(); root.add_child(scene)
	var cam:=Camera3D.new(); cam.projection=Camera3D.PROJECTION_ORTHOGONAL; cam.size=24; scene.add_child(cam)
	cam.position=Vector3(48,60,48); cam.look_at(Vector3(0,4,0)); cam.current=true
	if mode=="native":
		var script: GDScript=load("res://voxel3d/tests/tamu3d_cave_oracle.gd")
		oracle=script.new()
	await settle()
	snapshot("baseline")
	for label: String in ["cold","rebuild","rebuild2"]:
		if mode!="native": await candidate_cycle(label)
		else: await native_cycle(label)
	print("TAMU_A3_BENCH mode=",mode," failures=",int(failed))
	quit(1 if failed else 0)

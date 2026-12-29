extends SceneTree
# Same script on pinned main and candidate, no native classes in this fixture.
const S=preload("res://voxel3d/scale.gd")
const Character=preload("res://voxel3d/character.gd")
const Action=preload("res://voxel3d/o01_action_player.gd")
var game: Node3D
var candidate:=false
var output: String
var failures:=0
var report: Dictionary={}
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool,why: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+why)

func ray(a: Vector3,b: Vector3,mask: int=1) -> Dictionary:
	var query:=PhysicsRayQueryParameters3D.create(a,b,mask)
	if candidate: return game.call("terrain_pick",query)
	return game.get_world_3d().direct_space_state.intersect_ray(query)

func loaded() -> bool:
	var world: Node3D=game.get("world")
	var player: Node3D=game.get("player")
	var p:=player.position
	if candidate:
		if not world.call("terrain_ready",AABB(p-Vector3(10,0,10),Vector3(20,2,20)),true): return false
	else:
		var terrain: Node3D=world.get("terrain")
		var v:=p/0.2
		if not terrain.call("is_area_meshed",AABB(v-Vector3(50,8,50),Vector3(100,16,100))): return false
	return bool(game.get("tree_bake_finished"))

func wait_ready() -> bool:
	var deadline:=Time.get_ticks_msec()+210000
	while Time.get_ticks_msec()<deadline:
		if loaded(): return true
		await process_frame
	return false

func capture(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	check(img!=null and img.save_png(output+"/"+tag+".png")==OK,"capture "+tag)

func rss_bytes() -> float:
	var file:=FileAccess.open("/proc/self/status",FileAccess.READ)
	if file==null: return -1.0
	while not file.eof_reached():
		var line:=file.get_line()
		if line.begins_with("VmRSS:"):
			return float(line.trim_prefix("VmRSS:").strip_edges().split(" ",false)[0])*1024.0
	return -1.0

func measure(tag: String) -> void:
	# Warm the same view in both engines; do not benchmark shader compilation.
	for i: int in range(30):
		await process_frame
		await RenderingServer.frame_post_draw
	var samples: Array[float]=[]
	var calls: Array[float]=[]
	var tris: Array[float]=[]
	var cpu: Array[float]=[]
	var rss: Array[float]=[]
	var mem: Array[float]=[]
	var video: Array[float]=[]
	for i: int in range(120):
		var start:=Time.get_ticks_usec()
		await process_frame
		await RenderingServer.frame_post_draw
		samples.append((Time.get_ticks_usec()-start)/1000.0)
		calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		cpu.append(Performance.get_monitor(Performance.TIME_PROCESS)*1000.0)
		rss.append(rss_bytes())
		mem.append(Performance.get_monitor(Performance.MEMORY_STATIC))
		video.append(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	samples.sort()
	cpu.sort()
	calls.sort()
	tris.sort()
	rss.sort()
	mem.sort()
	video.sort()
	check(rss[0]>0.0,"Linux process RSS available")
	report[tag]={"frame_ms_p50":samples[60],"frame_ms_p95":samples[113],"frame_ms_p99":samples[118],"cpu_ms_p50":cpu[60],"cpu_ms_p95":cpu[113],"cpu_ms_p99":cpu[118],"draw_p50":calls[60],"draw_p95":calls[113],"draw_p99":calls[118],"triangle_p50":tris[60],"triangle_p95":tris[113],"triangle_p99":tris[118],"rss_bytes_p50":rss[60],"rss_bytes_p95":rss[113],"rss_bytes_p99":rss[118],"static_bytes_p50":mem[60],"static_bytes_p95":mem[113],"static_bytes_p99":mem[118],"video_bytes_p50":video[60],"video_bytes_p95":video[113],"video_bytes_p99":video[118],"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"render_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)}
	await capture(tag)

# Diagnostic poses use the actual in-world rig and terrain callback, not a separate model.
# The authoritative player root and save data are untouched.
func action_views(layer: String, world: Node3D, player: Node3D, camera: Camera3D) -> void:
	var actor: Character=game.get("player_character")
	check(is_instance_valid(actor),"actual player rig "+layer)
	if not is_instance_valid(actor): return
	var visual: Node3D=actor.get_parent()
	var old_transform:=visual.transform
	var position:=player.global_position
	var floor_at:=Callable(world,"render_support_y" if world.has_method("render_support_y") else "surface_y_at")
	var pose:=position
	pose.y=float(floor_at.call(pose))
	visual.global_position=pose
	game.set_process(false)
	camera.size=3.0
	var samples:=0
	var max_sole_error:=0.0
	for clip: String in ["axe","pick","build"]:
		for phase: float in [0.25,0.5,0.75]:
			actor.reset_motion(pose,floor_at)
			actor.advance(pose,1.0/60.0,floor_at,0.0)
			check(actor.action_player.apply_stationary(clip,Action.duration(clip)*phase,1.0,0.0),"stationary actual rig "+clip)
			actor.rig.force_update_all_bone_transforms()
			for side: int in range(2):
				var bone:=8 if side==0 else 14
				var ankle:=actor.rig.to_global(actor.rig.get_bone_global_pose(bone).origin)
				var target: Vector3=actor.foot[side]+Vector3.UP*0.15
				var error:=ankle.distance_to(target)
				max_sole_error=maxf(max_sole_error,error)
				samples+=1
				check(error<0.08,"actual stationary ankle contact "+layer+" "+clip+" "+str(error))
			for yaw: int in [0,1,2,3]:
				camera.position=pose+Vector3(0,1.8,4).rotated(Vector3.UP,float(yaw)*PI*0.5)
				camera.look_at(pose+Vector3.UP*0.65)
				await process_frame
				await capture(layer+"-action-"+clip+"-"+str(int(phase*100))+"-yaw"+str(yaw))
	actor.reset_motion(pose,floor_at)
	for frame: int in range(36):
		# Controlled visual gait sample at walking speed. It does not assert legal gameplay movement.
		var moving_pose:=pose+Vector3(0,0,float(frame)*0.65/60.0)
		moving_pose.y=float(floor_at.call(moving_pose))
		visual.global_position=moving_pose
		actor.advance(moving_pose,1.0/60.0,floor_at,0.0)
		if frame in [8,17,26,35]:
			for yaw: int in [0,1,2,3]:
				camera.position=moving_pose+Vector3(0,1.8,4).rotated(Vector3.UP,float(yaw)*PI*0.5)
				camera.look_at(moving_pose+Vector3.UP*0.65)
				await process_frame
				await capture(layer+"-gait-"+str(frame)+"-yaw"+str(yaw))
	report[layer+"_action_contact"]={"samples":samples,"max_ankle_error_m":max_sole_error}
	visual.transform=old_transform
	actor.reset_motion(position,floor_at)
	check(player.global_position.is_equal_approx(position),"diagnostic root unchanged")
	game.set_process(true)
	game.call("camera_follow")

func run() -> void:
	output=OS.get_environment("TAMU_INTEGRATION_OUTPUT")
	DirAccess.make_dir_recursive_absolute(output)
	candidate=ClassDB.class_exists("Terrain3D")
	check(candidate!=ClassDB.class_exists("VoxelTerrain"),"exactly one terrain extension")
	var begin:=Time.get_ticks_msec()
	game=load("res://voxel3d/main.tscn").instantiate()
	game.set("paused_game",true)
	root.add_child(game)
	check(bool(game.get("ready_world")),"actual game starts")
	game.get("clock").time_of_day=0.42
	game.call("apply_lighting")
	var camera: Camera3D=game.get("camera")
	var player: Node3D=game.get("player")
	for layer: String in ["surface","cave"]:
		if layer=="cave": game.call("switch_region","cave",Vector2i.ZERO)
		if not await wait_ready():
			check(false,"terrain/tree readiness "+layer)
			break
		var world: Node3D=game.get("world")
		report[layer+"_ready_ms"]=Time.get_ticks_msec()-begin
		var offset: Vector3=game.get("CAVE_CAMERA_OFFSET") if layer=="cave" else game.get("CAMERA_OFFSET")
		# Capture four yaw views and top from the real game camera at fixed zooms.
		for size: float in [14.0,24.0]:
			camera.size=size
			camera.position=player.position+offset
			camera.look_at(player.position+Vector3(0,0.5,0))
			await measure(layer+"-"+str(int(size))+"-normal")
		# Only diagnostic angles freeze the camera-follow callback. Normal timing above uses real game processing.
		game.set_process(false)
		camera.size=14.0
		for i: int in range(4):
			camera.position=player.position+offset.rotated(Vector3.UP,float(i)*PI*0.5)
			camera.look_at(player.position+Vector3(0,0.5,0))
			await process_frame
			check(camera.position.is_equal_approx(player.position+offset.rotated(Vector3.UP,float(i)*PI*0.5)),"diagnostic camera remains fixed")
			await capture(layer+"-yaw"+str(i))
		camera.position=player.position+Vector3.UP*50.0
		camera.look_at(player.position,Vector3.FORWARD)
		await process_frame
		check(camera.position.is_equal_approx(player.position+Vector3.UP*50.0),"top camera remains fixed")
		await capture(layer+"-top")
		game.set_process(true)
		game.call("camera_follow")
		var max_error:=0.0
		for z: int in range(-5,6):
			for x: int in range(-5,6):
				var at:=player.position+Vector3(x*0.2+0.07,0,z*0.2+0.07)
				var expected: float=world.call("surface_y_at",at)
				var hit:=ray(Vector3(at.x,expected+2,at.z),Vector3(at.x,expected-2,at.z))
				check(not hit.is_empty() and not bool(hit.get("unready",false)),"terrain query "+layer)
				if hit.has("position"): max_error=maxf(max_error,absf(float(hit.position.y)-expected))
		check(max_error<0.08,"gameplay terrain support "+layer+" "+str(max_error))
		report[layer+"_support_max_m"]=max_error
		await action_views(layer,world,player,camera)
		if layer=="surface":
			var cell:=Vector2i(999,999)
			for z: int in range(-3,4):
				for x: int in range(-3,4):
					var p:=Vector2i(x,z)
					if cell.x==999 and p!=world.get("player_cell") and world.call("passable",p) and not world.get("reserved").has(p) and not world.get("mob_step_reservations").has(p):
						cell=p
			check(cell.x!=999,"legal edit fixture")
			if cell.x!=999:
				var center: Vector3=world.call("center",cell)
				var old: int=world.call("height_at",cell)
				var revision: int=world.get("nav_revision")
				var edit_start:=Time.get_ticks_usec()
				check(world.call("edit",cell,-1),"actual world dig")
				report["dig_us"]=Time.get_ticks_usec()-edit_start
				check(int(world.call("height_at",cell))==old-1 and int(world.get("nav_revision"))>revision,"edit exact height and nav revision")
				# Native remeshing is asynchronous: retain the 2-frame observation,
				# then measure actual convergence with the same 8cm threshold.
				var sample:=center+Vector3(0.07,0,0.07)
				var expected: float=world.call("surface_y_at",sample)
				await physics_frame
				await physics_frame
				var hit:=ray(sample+Vector3.UP*2,sample-Vector3.UP*2)
				var converged:=hit.has("position") and absf(float(hit.position.y)-expected)<0.08
				report["edit_ready_after_two_frames"]=converged
				var wait_start:=Time.get_ticks_msec()
				while not converged and Time.get_ticks_msec()-wait_start<5000:
					await physics_frame
					hit=ray(sample+Vector3.UP*2,sample-Vector3.UP*2)
					converged=hit.has("position") and absf(float(hit.position.y)-expected)<0.08
				report["edit_convergence_ms"]=Time.get_ticks_msec()-wait_start
				check(converged,"edited terrain query within 5s / 8cm")
				game.set_process(false)
				camera.size=5.0
				camera.position=center+offset
				camera.look_at(center)
				await process_frame
				await capture("surface-dig")
				check(world.call("edit",cell,1),"actual world restore")
				check(int(world.call("height_at",cell))==old and not world.get("heights").has(S.key(cell)),"edit restored")
				await physics_frame
				await physics_frame
				await capture("surface-restored")
				game.set_process(true)
		if candidate:
			report[layer+"_backend"]=game.get("terrain_runtime").statistics()
			if layer=="surface": check(int(report[layer+"_backend"].surface.collision_shapes)==0,"no unused smooth terrain physics shapes")
		camera.size=20.0
		game.call("camera_follow")
	report["candidate"]=candidate
	report["failures"]=failures
	report["physics"]=ProjectSettings.get_setting("physics/3d/physics_engine")
	report["viewport"]=str(root.get_visible_rect().size)
	var f:=FileAccess.open(output+"/report.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"  "))
	print("TAMU_INTEGRATION_REPORT "+JSON.stringify(report))
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

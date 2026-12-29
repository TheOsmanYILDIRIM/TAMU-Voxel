extends SceneTree
# Same script on pinned main and candidate, no native classes in this fixture.
const S=preload("res://voxel3d/scale.gd")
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

func measure(tag: String) -> void:
	var samples: Array[float]=[]
	var calls: Array[float]=[]
	var tris: Array[float]=[]
	var cpu: Array[float]=[]
	for i: int in range(60):
		var start:=Time.get_ticks_usec()
		await process_frame
		await RenderingServer.frame_post_draw
		samples.append((Time.get_ticks_usec()-start)/1000.0)
		calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		cpu.append(Performance.get_monitor(Performance.TIME_PROCESS)*1000.0)
	samples.sort()
	cpu.sort()
	calls.sort()
	tris.sort()
	report[tag]={"frame_ms_p50":samples[30],"frame_ms_p95":samples[56],"frame_ms_p99":samples[59],"cpu_ms_p50":cpu[30],"cpu_ms_p95":cpu[56],"cpu_ms_p99":cpu[59],"draw_p50":calls[30],"triangle_p50":tris[30],"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"render_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)}
	await capture(tag)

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
			camera.look_at(player.position)
			await measure(layer+"-"+str(int(size))+"-normal")
		camera.size=14.0
		for i: int in range(4):
			camera.position=player.position+offset.rotated(Vector3.UP,float(i)*PI*0.5)
			camera.look_at(player.position)
			await capture(layer+"-yaw"+str(i))
		camera.position=player.position+Vector3.UP*50.0
		camera.look_at(player.position,Vector3.FORWARD)
		await capture(layer+"-top")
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
				await physics_frame
				await physics_frame
				var hit:=ray(center+Vector3.UP*2,center-Vector3.UP*2)
				check(hit.has("position") and absf(float(hit.position.y)-(old-1)*0.2)<0.08,"edited terrain query")
				camera.position=center+offset
				camera.look_at(center)
				await capture("surface-dig")
				check(world.call("edit",cell,1),"actual world restore")
				check(int(world.call("height_at",cell))==old and not world.get("heights").has(S.key(cell)),"edit restored")
				await capture("surface-restored")
		if candidate:
			report[layer+"_backend"]=game.get("terrain_runtime").statistics()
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

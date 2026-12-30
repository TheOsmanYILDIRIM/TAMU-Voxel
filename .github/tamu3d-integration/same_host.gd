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
var height_reports: Dictionary={}
var base_output: String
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
	var physics: Array[float]=[]
	var worker_busy_frames:=0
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
		physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
		var stream: Thread=game.get("stream_worker")
		if (stream!=null and stream.is_alive()) or (candidate and game.get("terrain_runtime").worker_busy()): worker_busy_frames+=1
		rss.append(rss_bytes())
		mem.append(Performance.get_monitor(Performance.MEMORY_STATIC))
		video.append(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	samples.sort()
	cpu.sort()
	physics.sort()
	calls.sort()
	tris.sort()
	rss.sort()
	mem.sort()
	video.sort()
	check(rss[0]>0.0,"Linux process RSS available")
	report[tag]={"frame_ms_p50":samples[60],"frame_ms_p95":samples[113],"frame_ms_p99":samples[118],"cpu_ms_p50":cpu[60],"cpu_ms_p95":cpu[113],"cpu_ms_p99":cpu[118],"draw_p50":calls[60],"draw_p95":calls[113],"draw_p99":calls[118],"triangle_p50":tris[60],"triangle_p95":tris[113],"triangle_p99":tris[118],"rss_bytes_p50":rss[60],"rss_bytes_p95":rss[113],"rss_bytes_p99":rss[118],"static_bytes_p50":mem[60],"static_bytes_p95":mem[113],"static_bytes_p99":mem[118],"video_bytes_p50":video[60],"video_bytes_p95":video[113],"video_bytes_p99":video[118],"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"render_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)}
	report[tag]["physics_ms_p50"]=physics[60]
	report[tag]["physics_ms_p95"]=physics[113]
	report[tag]["physics_ms_p99"]=physics[118]
	report[tag]["worker_busy_frames"]=worker_busy_frames
	await capture(tag)

# Diagnostics only: hide non-terrain GeometryInstance3D nodes; retain lights,
# camera, water and native terrain. Restore every visibility and shader setting.
func isolate(node: Node, keep: Array[Node], hidden: Array[GeometryInstance3D]) -> void:
	for target: Node in keep:
		if target==node: return
	if node is GeometryInstance3D and node.visible:
		var ancestor:=false
		for target: Node in keep:
			if node.is_ancestor_of(target): ancestor=true
		if not ancestor:
			node.hide()
			hidden.append(node)
	for child: Node in node.get_children(): isolate(child,keep,hidden)

func run() -> void:
	base_output=OS.get_environment("TAMU_INTEGRATION_OUTPUT")
	var heights: Array[int]=[960,1200]
	if OS.get_environment("TAMU_HEIGHT_ORDER")=="reverse": heights.reverse()
	for height: int in heights: height_reports[height]={}
	candidate=ClassDB.class_exists("Terrain3D")
	check(candidate!=ClassDB.class_exists("VoxelTerrain"),"exactly one terrain extension")
	game=load("res://voxel3d/main.tscn").instantiate()
	game.set("paused_game",true)
	root.add_child(game)
	check(bool(game.get("ready_world")),"actual game starts")
	game.get("clock").time_of_day=0.42
	game.call("apply_lighting")
	var camera: Camera3D=game.get("camera")
	var player: Node3D=game.get("player")
	var sun: DirectionalLight3D=game.get("sun")
	for layer: String in ["surface","cave"]:
		if layer=="cave": game.call("switch_region","cave",Vector2i.ZERO)
		if not await wait_ready():
			check(false,"terrain/tree readiness "+layer)
			break
		for height: int in heights:
			root.size=Vector2i(540,height)
			for settle: int in range(4): await process_frame
			check(root.get_visible_rect().size.is_equal_approx(Vector2(540,height)),"actual diagnostic viewport "+str(height))
			output=base_output+"/"+str(height)
			DirAccess.make_dir_recursive_absolute(output)
			report=height_reports[height]
			# Same world reused across resolutions; independent process per engine/pair.
			var world: Node3D=game.get("world")
			var offset: Vector3=game.get("CAVE_CAMERA_OFFSET") if layer=="cave" else game.get("CAMERA_OFFSET")
			for size: float in [14.0,24.0]:
				camera.size=size
				camera.position=player.position+offset
				camera.look_at(player.position+Vector3(0,0.5,0))
				await measure(layer+"-"+str(int(size))+"-full")
			# A distinct non-gameplay diagnostic. No production quality change.
			game.set_process(false)
			game.set_physics_process(false)
			var keep: Array[Node]=[]
			var mats: Array[ShaderMaterial]=[]
			var native_material: Object=null
			var native_terrain: Node3D=null
			if candidate:
				var runtime: Node3D=game.get("terrain_runtime")
				keep.append(runtime)
				if layer=="surface":
					native_terrain=runtime.surface.terrain
					native_material=native_terrain.get("material")
				else:
					for page in runtime.cave_group:
						for chunk: Dictionary in page.chunks:
							var mesh: MeshInstance3D=chunk.mesh
							var mat:=mesh.material_override as ShaderMaterial
							if mat!=null and not mats.has(mat): mats.append(mat)
			else:
				var pages: Array=[world]
				pages.append_array(game.get("stream_pages").values())
				for page in pages:
					if is_instance_valid(page.get("terrain")): keep.append(page.get("terrain"))
					if is_instance_valid(page.get("water")): keep.append(page.get("water"))
					if page.get("grass_material")!=null: mats.append(page.get("grass_material"))
			check(not keep.is_empty(),"terrain roots retained")
			check(native_material!=null or not mats.is_empty(),"actual published shader material found")
			var hidden: Array[GeometryInstance3D]=[]
			isolate(game,keep,hidden)
			check(not hidden.is_empty(),"non-terrain geometry isolated")
			var old_shadow:=sun.shadow_enabled
			for size: float in [14.0,24.0]:
				camera.size=size
				camera.position=player.position+offset
				camera.look_at(player.position+Vector3(0,0.5,0))
				var tag:=layer+"-"+str(int(size))
				await measure(tag+"-terrain")
				sun.shadow_enabled=false
				await measure(tag+"-terrain-no-shadow")
				if native_material!=null: native_material.call("set_shader_param","diagnostic_simple",true)
				for mat: ShaderMaterial in mats:
					mat.set_shader_parameter("diagnostic_simple",true)
					check(bool(mat.get_shader_parameter("diagnostic_simple")),"diagnostic shader enabled")
				await measure(tag+"-terrain-simple-no-shadow")
				if native_material!=null: native_material.call("set_shader_param","diagnostic_simple",false)
				for mat: ShaderMaterial in mats: mat.set_shader_parameter("diagnostic_simple",false)
				sun.shadow_enabled=old_shadow
				if is_instance_valid(native_terrain):
					var lods:=int(native_terrain.get("mesh_lods"))
					report[tag+"-lod_config"]={"mesh_lods":lods,"mesh_size":native_terrain.get("mesh_size"),"vertex_spacing":native_terrain.get("vertex_spacing")}
					# Diagnostic only: coverage can differ; never used as a quality-approved gain.
					native_terrain.set("mesh_lods",lods-1)
					await measure(tag+"-terrain-lod-minus-one")
					native_terrain.set("mesh_lods",lods)
			for node: GeometryInstance3D in hidden:
				if is_instance_valid(node): node.show()
			game.set_process(true)
			game.set_physics_process(true)
			game.call("camera_follow")
			if candidate: report[layer+"_backend"]=game.get("terrain_runtime").statistics()
	for height: int in heights:
		report=height_reports[height]
		report["candidate"]=candidate
		report["failures"]=failures
		report["viewport"]=str(Vector2(540,height))
		report["height_order"]=heights
		report["shared_world_across_heights"]=true
		var file:=FileAccess.open(base_output+"/"+str(height)+"/report.json",FileAccess.WRITE)
		file.store_string(JSON.stringify(report,"  "))
		print("TAMU_SAME_HOST_REPORT "+JSON.stringify(report))
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

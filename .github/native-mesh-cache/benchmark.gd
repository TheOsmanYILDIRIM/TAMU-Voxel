extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
const Generator=preload("res://voxel3d/terrain.gd")
const S=preload("res://voxel3d/scale.gd")
const DIRS: Array[Vector2i]=[Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
var game: Node3D
var mode: String
var path: Array[Vector2i]=[]
var cursor:=0
var walk_direction:=1
var motion_m:=0.0
var last_position:=Vector3.ZERO
var attempts:=0
var attacks:=0
var combat_frames:=0
var path_requests:=0
var next_control:=0
var hits_received:=0
var last_hp:=0.0
var sampled_modes: Dictionary={}
func _initialize() -> void: call_deferred("run")
func world_position() -> Vector3:
	return game.player.position+Vector3(game.active_sector.x,0,game.active_sector.y)*S.SECTOR_METRES
func legal_path(start: Vector2i) -> Array[Vector2i]:
	# Precompute a reversible real walk through valid terrain before timing.
	var queue: Array[Vector2i]=[start]
	var parent: Dictionary={start:start}
	var far:=start
	var at:=0
	while at<queue.size() and queue.size()<1400:
		var p:=queue[at]; at+=1
		if (p-start).length_squared()>(far-start).length_squared(): far=p
		for d: Vector2i in DIRS:
			var q:=p+d
			if parent.has(q) or not game.world.inside(q) or (q-start).length_squared()>484 or not game.world.can_travel(p,q): continue
			parent[q]=p; queue.append(q)
	var out: Array[Vector2i]=[far]
	while out[-1]!=start: out.append(parent[out[-1]])
	out.reverse()
	return out
func approach_start() -> void:
	# Start within striking reach of a real native mob, before any samples.
	var best: Vector2i=game.world.player_cell
	var best_distance:=INF
	for provider: Node in game.prey_groups:
		if provider.mob_species()!="core:kabuk_sirti": continue
		for a: Dictionary in provider.animals.values():
			var cell: Vector2i=a["cell"]
			for z: int in range(-5,6):
				for x: int in range(-5,6):
					var p:=cell+Vector2i(x,z)
					if not game.world.passable(p) or not game.world.dry(p) or not game.world.flat_patch(p): continue
					var pos: Vector3=game.world.center(p)
					var d: float=pos.distance_to(game.world.interaction_position(a["body"],pos))
					if d<best_distance and d<=2.6 and pos.distance_to(a["body"].position)>1.3:
						best_distance=d; best=p
	game.world.player_cell=best
	game.player.position=game.world.center(best)
	game.motion_previous=game.player.position
	game.world.viewer.position=game.player.position
	game.camera_follow()
func closest_actor() -> String:
	var best:=""
	var dist:=INF
	if game.mob_runtime==null: return best
	for key: Variant in game.mob_runtime.records:
		var a: Dictionary=game.mob_runtime.records[key]
		if float(a.get("health",0.0))<=0.0: continue
		var body: Variant=a.get("body")
		if not is_instance_valid(body) or not game.world.objects.has(key): continue
		var d: float=game.player.position.distance_to(game.world.interaction_position(body,game.player.position))
		if d<dist: dist=d; best=str(key)
	return best
func follow_route() -> void:
	if path.size()<2:
		game.history_input=Vector2i.ZERO
		return
	var p: Vector2i=game.world.player_cell
	if cursor>=path.size()-1: walk_direction=-1
	if cursor<=0: walk_direction=1
	if p==path[cursor]:
		var next:=cursor+walk_direction
		if next>=0 and next<path.size(): cursor=next
	var delta: Vector2i=path[cursor]-p
	if delta==Vector2i.ZERO:
		game.history_input=Vector2i.ZERO
	elif absi(delta.x)+absi(delta.y)==1 and game.world.can_travel(p,path[cursor]):
		game.history_input=delta
	else:
		# Rejoin the existing route with the production path API after combat.
		game.history_input=Vector2i.ZERO
		if game.route.is_empty() and game.player_path_token<0 and mode!="no_mob_sim":
			var targets: Array[Vector2i]=[path[cursor]]
			game.request_player_path(targets); path_requests+=1
		elif mode=="no_mob_sim":
			path=legal_path(p); cursor=0; walk_direction=1
func control(elapsed: float) -> void:
	var phase:=int(elapsed/20.0)%3
	var combat: bool=phase==0 or phase==2
	if combat: combat_frames+=1
	var id:=closest_actor()
	if not id.is_empty():
		game.selected=id
		if game.in_range() and game.attack_cooldown<=0.0:
			attempts+=1
			game.interact()
			if game.attack_cooldown>0.0: attacks+=1
		elif combat and mode!="no_mob_sim" and game.route.is_empty() and game.player_path_token<0:
			var target: Node3D=game.world.objects[id]
			var targets: Array[Vector2i]=game.world.interaction_targets(target)
			if not targets.is_empty():
				game.history_input=Vector2i.ZERO
				game.request_player_path(targets); path_requests+=1
				return
	if combat and (not game.route.is_empty() or game.player_path_token>=0) and mode!="no_mob_sim":
		game.history_input=Vector2i.ZERO
		return
	follow_route()
func quantile(values: Array[float],p: float) -> float:
	return values[clampi(ceili(values.size()*p)-1,0,values.size()-1)] if not values.is_empty() else 0.0
func sample_scene() -> Dictionary:
	var pages: Array=[game.world]
	var previews: Variant=game.get("stream_pages")
	if previews is Dictionary:
		for target: Variant in previews.values():
			if is_instance_valid(target): pages.append(target)
	var trees:=0; var batches:=0; var plants:=0; var mobs:=0; var static_objects:=0; var native: Array=[]
	var nav_calls:=0; var nav_builds:=0; var nav_build_us:=0; var water_pages:=0; var collision_pages:=0; var terrain_pages:=0
	var generators: Array=[]
	for page: Variant in pages:
		trees+=int(page.tree_impostor_total)
		batches+=page.tree_batches.size()
		static_objects+=page.objects.size()
		if is_instance_valid(page.vegetation): plants+=int(page.vegetation.plant_count)
		if page.terrain.has_method("get_statistics"): native.append({"sector":str(page.sector),"stats":page.terrain.call("get_statistics")})
		generators.append({"sector":str(page.sector),"metrics":page.generator.diag_snapshot(),"map_ms":page.generator.generation_ms,"native":page.terrain.get_statistics()})
		nav_calls+=page.diag_nav_pumps
		nav_builds+=page.diag_nav_builds
		nav_build_us+=page.nav_index_build_usec
		if is_instance_valid(page.water) and page.water.visible: water_pages+=1
		if page.terrain.generate_collisions: collision_pages+=1
		if page.terrain.visible: terrain_pages+=1
		var runtime: Variant=game.mob_runtime
		if page!=game.world: runtime=page.ecology.get("runtime")
		if runtime!=null: mobs+=runtime.records.size()
	return {"pages":pages.size(),"trees":trees,"tree_batches":batches,"plants":plants,"actors":mobs,"objects_in_pages":static_objects,"native_terrain":native,"generators":generators,"nav_pumps":nav_calls,"nav_builds":nav_builds,"nav_build_us":nav_build_us,"water_pages":water_pages,"collision_pages":collision_pages,"terrain_pages":terrain_pages,"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"render_objects":Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),"memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"process_ms":1000.0*Performance.get_monitor(Performance.TIME_PROCESS),"physics_ms":1000.0*Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)}
# Explicit residency probe after the moving benchmark, not part of its FPS.
func revisit() -> Dictionary:
	game.set_process(false); game.set_physics_process(false)
	var w: Node3D=game.world
	var viewer: Node3D=w.viewer
	var saved: Vector3=viewer.position
	var voxel: Vector3=saved/S.VOXEL_M
	var block: Vector3i=w.terrain.voxel_to_data_block(Vector3(voxel.x,0,voxel.z))
	var area:=AABB(Vector3(voxel.x-16.0,maxf(0.0,voxel.y-8.0),voxel.z-16.0),Vector3(32,16,32))
	var deadline:=Time.get_ticks_msec()+40000
	while Time.get_ticks_msec()<deadline and (not w.terrain.has_data_block(block) or not w.terrain.is_area_meshed(area)):
		await process_frame
	if not w.terrain.has_data_block(block) or not w.terrain.is_area_meshed(area): return {"valid":false,"reason":"initial area not loaded"}
	var rows: Array=[]
	for cycle: int in range(2):
		viewer.position=Vector3(192,2,192)
		deadline=Time.get_ticks_msec()+40000
		while Time.get_ticks_msec()<deadline and w.terrain.has_data_block(block): await process_frame
		var unloaded: bool=not w.terrain.has_data_block(block)
		# Wait for outstanding stream-save work before return.
		var settle:=Time.get_ticks_msec()+1500
		while Time.get_ticks_msec()<settle: await process_frame
		var before: Dictionary=w.generator.diag_snapshot()
		var start:=Time.get_ticks_usec()
		viewer.position=saved
		deadline=Time.get_ticks_msec()+40000
		while Time.get_ticks_msec()<deadline and (not w.terrain.has_data_block(block) or not w.terrain.is_area_meshed(area)):
			await process_frame
		var ready: bool=w.terrain.has_data_block(block) and w.terrain.is_area_meshed(area)
		var after: Dictionary=w.generator.diag_snapshot()
		rows.append({"cycle":cycle,"unloaded":unloaded,"meshed":ready,"return_us":Time.get_ticks_usec()-start,"generator_calls":int(after.calls)-int(before.calls),"generator_worker_us":int(after.usec)-int(before.usec),"generator_repeats":int(after.repeats)-int(before.repeats)})
		if not unloaded or not ready: return {"valid":false,"rows":rows}
	return {"valid":true,"rows":rows}
func run() -> void:
	mode=OS.get_environment("HISTORY_MODE")
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.hp=1000.0
	game.sun.shadow_enabled=mode!="no_shadows"
	game.clock.time_of_day=0.35
	game.apply_lighting()
	game.paused_game=true
	var deadline:=Time.get_ticks_msec()+210000
	var ready:=false
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if game.tree_bake_finished and game.world.terrain.is_area_meshed(AABB(Vector3(-50,maxf(0.0,game.player.position.y/0.2-8.0),-50),Vector3(100,16,100))):
			ready=true; break
	if not ready:
		push_error("FAIL: historical world not ready"); quit(1); return
	game.player_visual.hide()
	path=legal_path(game.world.player_cell)
	if path.size()<4:
		push_error("FAIL: historical route too short"); quit(1); return
	game.performance_hud.visible=true
	game.history_enabled=true
	var warm:=Time.get_ticks_usec()+5000000
	while Time.get_ticks_usec()<warm: await process_frame
	game.paused_game=false
	var start:=Time.get_ticks_usec()
	var last:=start
	last_position=world_position(); last_hp=game.hp
	var rows: Array=[]
	var snapshots: Array=[]
	var times: Array[float]=[]
	var total:=0.0
	var next_snapshot:=start
	while Time.get_ticks_usec()-start<65000000:
		await process_frame
		var now:=Time.get_ticks_usec()
		var ms:=float(now-last)/1000.0
		times.append(ms); total+=ms; last=now
		var pos:=world_position()
		motion_m+=pos.distance_to(last_position); last_position=pos
		if game.hp<last_hp: hits_received+=1
		last_hp=game.hp
		rows.append({"elapsed_ms":float(now-start)/1000.0,"frame_ms":ms,"cpu_us":game.history_costs.duplicate()})
		game.history_costs.clear()
		if now>=next_snapshot:
			var snap:=sample_scene()
			snap["elapsed_ms"]=float(now-start)/1000.0
			snapshots.append(snap); next_snapshot=now+1000000
		if now>=next_control:
			follow_route(); next_control=now+100000
		if game.death: break
	game.history_enabled=false; game.history_input=Vector2i.ZERO
	var active_generator: Dictionary=game.world.generator.diag_snapshot()
	var revisit_result: Dictionary=await revisit()
	print("TAMU_NATIVE_REVISIT ",JSON.stringify({"mode":mode,"result":revisit_result}))
	times.sort()
	var sums: Dictionary={}; var peaks: Dictionary={}
	for row: Dictionary in rows:
		for key: String in row["cpu_us"]:
			var ms:=float(row["cpu_us"][key])/1000.0
			sums[key]=float(sums.get(key,0.0))+ms
			peaks[key]=maxf(float(peaks.get(key,0.0)),ms)
	for key: String in sums: sums[key]=float(sums[key])/maxi(1,rows.size())
	var counters: Dictionary={}
	for key: String in ["pages","trees","tree_batches","plants","actors","objects_in_pages","nav_pumps","nav_builds","nav_build_us","water_pages","collision_pages","terrain_pages","draw_calls","primitives","render_objects","memory_bytes","process_ms","physics_ms"]:
		var sum:=0.0; var peak:=0.0
		for snap: Dictionary in snapshots:
			var v:=float(snap[key]); sum+=v; peak=maxf(peak,v)
		counters[key]={"mean":sum/maxi(1,snapshots.size()),"peak":peak}
	var summary: Dictionary={"revision":OS.get_environment("HISTORY_REF"),"mode":mode,"seconds":total/1000.0,"fps":1000.0*times.size()/maxf(total,0.001),"p50_ms":quantile(times,0.5),"p95_ms":quantile(times,0.95),"p99_ms":quantile(times,0.99),"max_ms":quantile(times,1.0),"movement_m":motion_m,"attacks":attacks,"damage_received_events":hits_received,"path_requests":path_requests,"route_cells":path.size(),"shadow_enabled":game.sun.shadow_enabled,"shadow_distance":game.sun.directional_shadow_max_distance,"gpu":RenderingServer.get_video_adapter_name(),"cpu":OS.get_processor_name(),"tree_origin":Trees.bake_origin,"window_px":str(DisplayServer.window_get_size()),"viewport_px":str(game.get_viewport().get_visible_rect().size),"runtime_exists":game.mob_runtime!=null,"save_generated":game.world.terrain.stream.save_generator_output,"active_generator":active_generator,"revisit":revisit_result,"cpu_mean_ms":sums,"cpu_peak_ms":peaks,"counters":counters}
	var valid: bool=total>=60000.0 and motion_m>=10.0 and not game.death
	valid=valid and counters["actors"]["peak"]==0 and counters["trees"]["peak"]==0 and counters["objects_in_pages"]["peak"]==0 and counters["plants"]["peak"]==0
	valid=valid and game.sun.shadow_enabled==(mode!="no_shadows")
	valid=valid and game.mob_runtime==null and bool(revisit_result.get("valid",false))
	valid=valid and game.world.terrain.stream.save_generator_output==(mode=="cache_generated")
	if mode=="no_nav_warm": valid=valid and counters["nav_builds"]["peak"]==0
	if mode=="no_collision": valid=valid and counters["collision_pages"]["peak"]==0
	if mode=="no_water": valid=valid and counters["water_pages"]["peak"]==0
	if mode=="no_terrain_draw": valid=valid and counters["terrain_pages"]["peak"]==0
	var out:=FileAccess.open(OS.get_environment("HISTORY_OUTPUT"),FileAccess.WRITE)
	if out!=null:
		out.store_string(JSON.stringify({"summary":summary,"snapshots":snapshots,"frames":rows,"valid":valid})); out.close()
	print("TAMU_NATIVE_MESH ",JSON.stringify(summary))
	print("TAMU_NATIVE_MESH_OK=",int(valid and out!=null))
	game.queue_free()
	await process_frame
	quit(0 if valid and out!=null else 1)

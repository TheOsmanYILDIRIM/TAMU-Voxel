extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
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
	return game.player.position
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
	for page: Variant in pages:
		trees+=int(page.tree_impostor_total)
		batches+=page.tree_batches.size()
		static_objects+=page.objects.size()
		if is_instance_valid(page.vegetation): plants+=int(page.vegetation.plant_count)
		if page.terrain.has_method("get_statistics"): native.append(page.terrain.call("get_statistics"))
		var runtime: Variant=game.mob_runtime
		if page!=game.world: runtime=page.ecology.get("runtime")
		if runtime!=null: mobs+=runtime.records.size()
	return {"pages":pages.size(),"trees":trees,"tree_batches":batches,"plants":plants,"actors":mobs,"objects_in_pages":static_objects,"native_terrain":native,"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"render_objects":Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),"memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"process_ms":1000.0*Performance.get_monitor(Performance.TIME_PROCESS),"physics_ms":1000.0*Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)}
func isolate() -> void:
	# Disposable process: remove the whole game, not just its visible meshes.
	if mode=="empty_engine":
		return
	if mode=="empty_after_load":
		game.queue_free()
		await process_frame
		game=null
		return
	if mode=="hidden_frozen":
		game.hide()
		game.process_mode=Node.PROCESS_MODE_DISABLED
		game.sun.shadow_enabled=false
		for node: Node in game.find_children("*","CanvasLayer",true,false):
			node.visible=false
		for node: Node in game.find_children("*","Camera3D",true,false):
			node.current=false

func empty_sample() -> Dictionary:
	return {"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"render_objects":Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),"memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0}

func measure_empty() -> void:
	var warm:=Time.get_ticks_usec()+5000000
	while Time.get_ticks_usec()<warm: await process_frame
	var capture_path:=OS.get_environment("HISTORY_OUTPUT")
	var capture_ok:=root.get_texture().get_image().save_png(capture_path+".start.png")==OK
	var times: Array[float]=[]
	var snapshots: Array=[]
	var start:=Time.get_ticks_usec()
	var last:=start
	var next_snapshot:=start
	while Time.get_ticks_usec()-start<65000000:
		await process_frame
		var now:=Time.get_ticks_usec()
		times.append(float(now-last)/1000.0)
		last=now
		if now>=next_snapshot:
			snapshots.append(empty_sample())
			next_snapshot=now+1000000
	times.sort()
	var total:=float(last-start)/1000.0
	var counters: Dictionary={}
	for key: String in ["draw_calls","primitives","render_objects","memory_bytes","process_ms","physics_ms"]:
		var sum:=0.0; var peak:=0.0
		for snap: Dictionary in snapshots:
			var v:=float(snap[key]); sum+=v; peak=maxf(peak,v)
		counters[key]={"mean":sum/maxi(1,snapshots.size()),"peak":peak}
	var summary: Dictionary={"mode":mode,"seconds":total/1000.0,"fps":1000.0*times.size()/total,"p95_ms":quantile(times,0.95),"p99_ms":quantile(times,0.99),"max_ms":quantile(times,1.0),"gpu":RenderingServer.get_video_adapter_name(),"cpu":OS.get_processor_name(),"game_exists":is_instance_valid(game),"node_count":get_node_count(),"counters":counters,"resolution":str(root.size),"fps_cap":Engine.max_fps,"vsync":DisplayServer.window_get_vsync_mode()}
	var valid:=capture_ok and total>=65000.0 and float(counters["primitives"]["peak"])==0.0 and float(counters["draw_calls"]["peak"])==0.0
	var out:=FileAccess.open(capture_path,FileAccess.WRITE)
	if out!=null:
		out.store_string(JSON.stringify({"summary":summary,"snapshots":snapshots,"valid":valid})); out.close()
	print("TAMU_EMPTY ",JSON.stringify(summary))
	print("TAMU_EMPTY_OK=",int(valid and out!=null))
	quit(0 if valid and out!=null else 1)

func run() -> void:
	mode=OS.get_environment("HISTORY_MODE")
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if mode=="empty_engine":
		await measure_empty()
		return
	game=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.hp=1000.0
	game.clock.time_of_day=0.35
	game.apply_lighting()
	game.paused_game=true
	var deadline:=Time.get_ticks_msec()+210000
	var ready:=false
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if game.tree_bake_finished and game.tree_bake_ok and game.world.terrain.is_area_meshed(AABB(Vector3(-50,maxf(0.0,game.player.position.y/0.2-8.0),-50),Vector3(100,16,100))):
			ready=true; break
	if not ready:
		push_error("FAIL: historical world not ready"); quit(1); return
	if mode in ["hidden_frozen","empty_after_load"]:
		await isolate()
		await measure_empty()
		return
	approach_start()
	path=legal_path(game.world.player_cell)
	if path.size()<4:
		push_error("FAIL: historical route too short"); quit(1); return
	game.performance_hud.visible=true
	game.history_enabled=true
	var warm:=Time.get_ticks_usec()+5000000
	while Time.get_ticks_usec()<warm: await process_frame
	var capture_path:=OS.get_environment("HISTORY_OUTPUT")
	var capture_start:=root.get_texture().get_image().save_png(capture_path+".start.png")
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
			control(float(now-start)/1000000.0); next_control=now+100000
		if game.death: break
	game.history_enabled=false; game.history_input=Vector2i.ZERO
	var capture_end:=root.get_texture().get_image().save_png(capture_path+".end.png")
	times.sort()
	var sums: Dictionary={}; var peaks: Dictionary={}
	for row: Dictionary in rows:
		for key: String in row["cpu_us"]:
			var ms:=float(row["cpu_us"][key])/1000.0
			sums[key]=float(sums.get(key,0.0))+ms
			peaks[key]=maxf(float(peaks.get(key,0.0)),ms)
	for key: String in sums: sums[key]=float(sums[key])/maxi(1,rows.size())
	var counters: Dictionary={}
	for key: String in ["pages","trees","tree_batches","plants","actors","objects_in_pages","draw_calls","primitives","render_objects","memory_bytes","process_ms","physics_ms"]:
		var sum:=0.0; var peak:=0.0
		for snap: Dictionary in snapshots:
			var v:=float(snap[key]); sum+=v; peak=maxf(peak,v)
		counters[key]={"mean":sum/maxi(1,snapshots.size()),"peak":peak}
	var summary: Dictionary={"revision":OS.get_environment("HISTORY_REF"),"mode":mode,"seconds":total/1000.0,"fps":1000.0*times.size()/maxf(total,0.001),"p50_ms":quantile(times,0.5),"p95_ms":quantile(times,0.95),"p99_ms":quantile(times,0.99),"max_ms":quantile(times,1.0),"movement_m":motion_m,"attacks":attacks,"damage_received_events":hits_received,"path_requests":path_requests,"route_cells":path.size(),"shadow_enabled":game.sun.shadow_enabled,"shadow_distance":game.sun.directional_shadow_max_distance,"gpu":RenderingServer.get_video_adapter_name(),"cpu":OS.get_processor_name(),"tree_origin":Trees.bake_origin,"plant_shader":game.world.vegetation.static_mesh.surface_get_material(0).shader.resource_path,"cpu_mean_ms":sums,"cpu_peak_ms":peaks,"counters":counters}
	var valid: bool=total>=65000.0 and motion_m>=3.0 and attacks>0 and not game.death and game.sun.shadow_enabled
	valid=valid and capture_start==OK and capture_end==OK
	var out:=FileAccess.open(OS.get_environment("HISTORY_OUTPUT"),FileAccess.WRITE)
	if out!=null:
		out.store_string(JSON.stringify({"summary":summary,"snapshots":snapshots,"frames":rows,"valid":valid})); out.close()
	print("TAMU_EMPTY ",JSON.stringify(summary))
	print("TAMU_EMPTY_OK=",int(valid and out!=null))
	game.queue_free()
	await process_frame
	quit(0 if valid and out!=null else 1)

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
const LAYERS: Array[String]=["camera_light","terrain_plain","terrain_textured","terrain_shadows","water","ground_plants","static_props","trees","player","mobs","ui","neighbor_pages"]
var layer_nodes: Dictionary={}
var original_visibility: Dictionary={}
var original_shadow:=true
var fixed_route: Array[Vector3]=[]
var route_length:=0.0
var page_count:=1

func add_layer(name: String,node: Variant) -> void:
	if not is_instance_valid(node): return
	if not layer_nodes.has(name): layer_nodes[name]=[]
	if not original_visibility.has(node): original_visibility[node]=node.visible
	if not layer_nodes[name].has(node): layer_nodes[name].append(node)

func classify_page(page: Node3D) -> void:
	add_layer("terrain_plain",page.terrain)
	add_layer("water",page.water)
	add_layer("ground_plants",page.vegetation)
	add_layer("static_props",page.decor_root)
	add_layer("trees",page.tree_batch_root)
	var runtime: Variant=game.mob_runtime if page==game.world else page.ecology.get("runtime")
	var bodies: Dictionary={}
	if runtime!=null:
		for actor: Dictionary in runtime.records.values():
			var body: Variant=actor.get("body")
			if is_instance_valid(body): bodies[body]=true
	for body: Variant in page.objects_root.get_children():
		if not body is Node3D: continue
		var category: String="static_props"
		if bodies.has(body) or body.has_meta("species_id") or str(body.get_meta("kind",""))=="enemy": category="mobs"
		elif body.has_meta("voxel_tree_v2") or str(body.get_meta("kind",""))=="tree": category="trees"
		add_layer(category,body)
	for body: Variant in bodies: add_layer("mobs",body)
	# Any direct rendering node not assigned above is counted as a static prop.
	for node: Node in page.get_children():
		if node is GeometryInstance3D and not original_visibility.has(node): add_layer("static_props",node)

func configure_layer(index: int) -> void:
	for name: String in layer_nodes:
		var enabled: bool=index>=LAYERS.find(name)
		for node: Variant in layer_nodes[name]:
			if is_instance_valid(node): node.visible=enabled and bool(original_visibility[node])
	game.sun.shadow_enabled=index>=LAYERS.find("terrain_shadows") and original_shadow
	game.world.grass_material.set_shader_parameter("diagnostic_simple",index<LAYERS.find("terrain_textured"))
	game.camera.current=true

func camera_at(elapsed: float) -> void:
	# Same repeatable, terrain-valid camera trajectory for every partial stage.
	var d:=fposmod(elapsed*1.4,route_length*2.0)
	if d>route_length: d=route_length*2.0-d
	var at:=fixed_route[0]
	for i: int in range(1,fixed_route.size()):
		var a:=fixed_route[i-1]; var b:=fixed_route[i]
		var segment:=a.distance_to(b)
		if d<=segment:
			at=a.lerp(b,d/maxf(segment,0.000001)); break
		d-=segment; at=b
	game.player.position=at
	game.camera.position=at+game.region_camera_offset()
	game.camera.look_at(at+Vector3(0,0.5,0),Vector3.UP)
	if game.world.tree_batch_root.visible:
		game.world.update_tree_visibility(game.camera.position,at)

func counters_now() -> Dictionary:
	return {"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),"render_objects":Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),"memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0}

func measure(name: String,moving: bool) -> bool:
	var capture_path:=OS.get_environment("HISTORY_OUTPUT")+"."+name
	var warm:=Time.get_ticks_usec()+3000000
	if moving: camera_at(0.0)
	while Time.get_ticks_usec()<warm: await process_frame
	var capture_ok:=root.get_texture().get_image().save_png(capture_path+".png")==OK
	var times: Array[float]=[]
	var snapshots: Array=[]
	var start:=Time.get_ticks_usec(); var last:=start; var next_snapshot:=start
	while Time.get_ticks_usec()-start<65000000:
		await process_frame
		var now:=Time.get_ticks_usec()
		times.append(float(now-last)/1000.0); last=now
		if moving: camera_at(float(now-start)/1000000.0)
		if now>=next_snapshot:
			snapshots.append(counters_now()); next_snapshot=now+1000000
	times.sort()
	var total:=float(last-start)/1000.0
	var counters: Dictionary={}
	for key: String in ["draw_calls","primitives","render_objects","memory_bytes","process_ms","physics_ms"]:
		var sum:=0.0; var peak:=0.0
		for snap: Dictionary in snapshots:
			var v:=float(snap[key]); sum+=v; peak=maxf(peak,v)
		counters[key]={"mean":sum/maxi(1,snapshots.size()),"peak":peak}
	var layer_counts: Dictionary={}
	for key: String in layer_nodes: layer_counts[key]=layer_nodes[key].size()
	var summary: Dictionary={"mode":name,"seconds":total/1000.0,"fps":1000.0*times.size()/total,"p95_ms":quantile(times,0.95),"p99_ms":quantile(times,0.99),"max_ms":quantile(times,1.0),"gpu":RenderingServer.get_video_adapter_name(),"cpu":OS.get_processor_name(),"counters":counters,"layer_counts":layer_counts,"pages":page_count if moving else 0,"camera_route_m":route_length if moving else 0.0,"shadow_enabled":game.sun.shadow_enabled if moving else false}
	var valid:=capture_ok and total>=65000.0
	if name=="empty_engine": valid=valid and float(counters["primitives"]["peak"])==0.0 and float(counters["draw_calls"]["peak"])==0.0
	var out:=FileAccess.open(capture_path+".json",FileAccess.WRITE)
	if out!=null:
		out.store_string(JSON.stringify({"summary":summary,"snapshots":snapshots,"valid":valid})); out.close()
	print("TAMU_LAYER ",JSON.stringify(summary))
	return valid and out!=null

func run() -> void:
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if not await measure("empty_engine",false): quit(1); return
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
		push_error("FAIL: world not ready"); quit(1); return
	approach_start()
	path=legal_path(game.world.player_cell)
	if path.size()<4: push_error("FAIL: route too short"); quit(1); return
	for cell: Vector2i in path: fixed_route.append(game.world.center(cell))
	for i: int in range(1,fixed_route.size()): route_length+=fixed_route[i-1].distance_to(fixed_route[i])
	game.performance_hud.visible=true
	game.set_process(false); game.set_physics_process(false)
	original_shadow=game.sun.shadow_enabled
	classify_page(game.world)
	add_layer("player",game.player_visual)
	for node: Node in game.find_children("*","CanvasLayer",true,false): add_layer("ui",node)
	print("TAMU_LAYER_SETUP ",JSON.stringify({"counts":layer_nodes.keys(),"route_m":route_length,"initial_objects":game.world.objects.size(),"actors":game.mob_runtime.records.size(),"plants":game.world.vegetation.plant_count,"trees":game.world.tree_impostor_total}))
	# Keep the native viewer at a fixed initial location throughout the single-sector ladder.
	# The renderer sees the same camera trajectory each time; all gameplay logic is frozen.
	for i: int in range(LAYERS.size()-1):
		configure_layer(i)
		if not await measure(LAYERS[i],true): quit(1); return
	# Now build actual additional sectors using the production streaming pump.
	camera_at(0.0)
	game.world.viewer.position=game.player.position
	var until:=Time.get_ticks_msec()+150000
	while Time.get_ticks_msec()<until:
		game.pump_sector_stream()
		await process_frame
		var complete:=0
		for target: Variant in game.stream_pages.values():
			if target.static_ready and not target.ecology.is_empty(): complete+=1
		if complete>=2: break
	page_count=1
	for target: Variant in game.stream_pages.values():
		if target.static_ready: page_count+=1
	# No further streaming calls while measuring the loaded neighboring sectors.
	if page_count<2:
		push_error("FAIL: no additional static sector loaded"); quit(1); return
	print("TAMU_LAYER_NEIGHBORS ",page_count)
	if not await measure("neighbor_pages",true): quit(1); return
	print("TAMU_LAYER_OK=1")
	game.queue_free()
	await process_frame
	quit(0)

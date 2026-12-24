extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
const S=preload("res://voxel3d/scale.gd")
const DIRS: Array[Vector2i]=[Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
var game: Node3D
var mode: String
var probe: Variant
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
var next_isolation:=0
var hits_received:=0
var last_hp:=0.0
var sampled_modes: Dictionary={}
var isolation_nodes: Dictionary={}
var scene_id:=0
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
		if p.distance_squared_to(start)>far.distance_squared_to(start): far=p
		for d: Vector2i in DIRS:
			var q:=p+d
			if parent.has(q) or not game.world.inside(q) or q.distance_squared_to(start)>484 or not game.world.can_travel(p,q): continue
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
		if provider.mob_species()!="core:taskabuk": continue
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
func hide_new(node: Variant) -> void:
	if not is_instance_valid(node) or not node is Node3D: return
	var id: int=node.get_instance_id()
	if isolation_nodes.has(id): return
	isolation_nodes[id]=true
	if node.visible: probe.hide_node(node)
func refresh_isolation() -> void:
	# New pages and new batches during walking must obey the same switch.
	for target: Variant in probe.pages(game):
		if mode=="no_trees":
			hide_new(target.tree_batch_root)
			for canopy: Variant in target.tree_canopies.values():
				if is_instance_valid(canopy): hide_new(canopy.get_parent())
		elif mode=="no_tree_shadows":
			for group: Dictionary in target.tree_batches.values(): hide_new(group.get("shadow"))
			for canopy: Variant in target.tree_canopies.values():
				if is_instance_valid(canopy): hide_new(canopy.get_parent().get_node_or_null("VoxelShadow"))
		elif mode=="no_vegetation": hide_new(target.vegetation)
		elif mode=="simple_terrain" and is_instance_valid(target.grass_material):
			var mat: ShaderMaterial=target.grass_material
			var id:=mat.get_instance_id()
			if not isolation_nodes.has(id):
				isolation_nodes[id]=true
				if mat.get_shader_parameter("diagnostic_simple")!=true:
					probe.saved_materials.append([weakref(mat),false])
					mat.set_shader_parameter("diagnostic_simple",true)
func follow_route() -> void:
	if path.size()<2:
		game.ci_benchmark_input=Vector2i.ZERO
		return
	var p: Vector2i=game.world.player_cell
	if cursor>=path.size()-1: walk_direction=-1
	if cursor<=0: walk_direction=1
	if p==path[cursor]:
		var next:=cursor+walk_direction
		if next>=0 and next<path.size(): cursor=next
	var delta: Vector2i=path[cursor]-p
	if delta==Vector2i.ZERO:
		game.ci_benchmark_input=Vector2i.ZERO
	elif absi(delta.x)+absi(delta.y)==1 and game.world.can_travel(p,path[cursor]):
		game.ci_benchmark_input=delta
	else:
		# Rejoin the existing route with the production path API after combat.
		game.ci_benchmark_input=Vector2i.ZERO
		if game.route.is_empty() and game.player_path_token<0 and mode!="no_mob_sim":
			game.request_player_path([path[cursor]] as Array[Vector2i]); path_requests+=1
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
				game.ci_benchmark_input=Vector2i.ZERO
				game.request_player_path(targets); path_requests+=1
				return
	if combat and (not game.route.is_empty() or game.player_path_token>=0) and mode!="no_mob_sim":
		game.ci_benchmark_input=Vector2i.ZERO
		return
	follow_route()
func run() -> void:
	mode=OS.get_environment("TAMU_BENCH_MODE")
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	# Benchmark fixture only: health buffer prevents premature termination.
	game.hp=1000.0
	game.clock.time_of_day=0.35
	game.apply_lighting()
	approach_start()
	var deadline:=Time.get_ticks_msec()+210000
	var ready:=false
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if game.tree_bake_finished and game.tree_bake_ok and game.world.terrain.is_area_meshed(AABB(Vector3(-50,maxf(0.0,game.player.position.y/0.2-8.0),-50),Vector3(100,16,100))):
			ready=true
			for page: Vector2i in game.desired_stream_pages():
				if not game.stream_pages.has(page) or not game.stream_pages[page].static_ready: ready=false; break
			if ready: break
	if not ready:
		push_error("FAIL: benchmark world not ready")
		quit(1); return
	path=legal_path(game.world.player_cell)
	if path.size()<4:
		push_error("FAIL: benchmark walk path too short")
		quit(1); return
	probe=game.perf_probe
	game.performance_hud.visible=true
	game.ci_benchmark_active=true
	probe.start(game,5.0,65.0)
	probe.set_mode(game,"baseline" if mode=="baseline_repeat" else mode)
	refresh_isolation()
	last_position=world_position(); last_hp=game.hp
	var start:=Time.get_ticks_usec()
	deadline=Time.get_ticks_msec()+180000
	while probe.running and Time.get_ticks_msec()<deadline:
		await process_frame
		if not probe.running: break
		var now:=Time.get_ticks_usec()
		var elapsed:=float(now-start)/1000000.0
		if now>=next_isolation:
			refresh_isolation(); next_isolation=now+200000
		if elapsed>=5.0:
			var pos:=world_position()
			motion_m+=pos.distance_to(last_position)
			if game.hp<last_hp: hits_received+=1
			for id: Variant in game.mob_runtime.records:
				var a: Dictionary=game.mob_runtime.records[id]
				var state:=str(a.get("mode",a.get("state","unknown")))
				sampled_modes[state]=int(sampled_modes.get(state,0))+1
		last_position=world_position(); last_hp=game.hp
		if now>=next_control:
			control(maxf(0.0,elapsed-5.0)); next_control=now+100000
	game.ci_benchmark_active=false; game.ci_benchmark_input=Vector2i.ZERO
	if probe.running: probe.stop(game)
	var valid: bool=probe.report.get("completed",false) and probe.stages.size()==1
	var sampled_seconds:=0.0
	if probe.stages.size()==1:
		for row: Dictionary in probe.stages[0]["frames"]: sampled_seconds+=float(row["frame_ms"])/1000.0
	var gameplay: Dictionary={"mode":mode,"sampled_seconds":sampled_seconds,"movement_m":motion_m,"attack_attempts":attempts,"successful_attacks":attacks,"damage_events_received":hits_received,"combat_control_samples":combat_frames,"player_path_requests":path_requests,"mob_state_samples":sampled_modes,"route_cells":path.size(),"health_fixture":1000}
	valid=valid and sampled_seconds>=60.0 and motion_m>=3.0 and not game.death
	if mode in ["baseline","baseline_repeat"]: valid=valid and attacks>0
	probe.report["gameplay"]=gameplay
	probe.report["valid_workload"]=valid
	probe.report["ci_environment"]="GitHub Xvfb Compatibility, software GPU possible; not Android"
	probe.report["tree_bake_origin"]=Trees.bake_origin
	probe.report["commit"]=OS.get_environment("GITHUB_SHA")
	var ok: bool=probe.write(OS.get_environment("RUNNER_TEMP").path_join("gameplay-performance.log"))
	print("TAMU_GAMEPLAY_PERF ",JSON.stringify(gameplay))
	print("TAMU_GAMEPLAY_BENCH_OK=",int(valid and ok))
	game.queue_free()
	await process_frame
	quit(0 if valid and ok else 1)

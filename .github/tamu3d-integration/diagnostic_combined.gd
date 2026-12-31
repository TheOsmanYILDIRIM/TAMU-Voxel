extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
const MobConfig=preload("res://voxel3d/mob_config.gd")
# Load the scene after autoload initialization, as in the normal GL fixture.
var game: Variant
var out: String
var failures:=0
var evidence: Dictionary={}
func _initialize() -> void: call_deferred("run")
func check(ok: bool,why: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+why)
func capture(tag: String) -> void:
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(out+"/"+tag+".png")==OK,"capture "+tag)
func wait_ready(max_ms: int=180000) -> void:
	var until:=Time.get_ticks_msec()+max_ms
	while Time.get_ticks_msec()<until:
		if game.ready_world and game.first_ready_us>0: return
		await process_frame
	check(false,"initial world ready")
func wait_components(max_ms: int=120000) -> void:
	var until:=Time.get_ticks_msec()+max_ms
	while Time.get_ticks_msec()<until:
		var ok:=true
		for p: Node in game.visible_pages_test():
			if not p.plants_ready or (bool(game.options.mobs) and game.page_distance_sq(p.sector)<=MobConfig.SIM_FAR*MobConfig.SIM_FAR and p.ecology.is_empty()): ok=false
		if ok: return
		await process_frame
	check(false,"requested components ready")
func page_keys() -> Array:
	var keys: Array=game.stream_pages.keys()
	keys.append(game.active_sector)
	keys.sort()
	return keys

func off_checks(tag: String) -> void:
	var c: Dictionary=game.actual_counts()
	check(c.player_visual_nodes==0 and c.old_tree_sources==0 and c.old_hybrid_meshes==0 and c.old_tree_bakes==0 and c.old_wood_bakes==0 and c.old_fallen_meshes==0 and c.old_branch_meshes==0 and c.old_tree_batches==0,"no player or old trees "+tag)
	if not bool(game.options.trees): check(c.native_instances==0 and c.native_groups==0 and Trees.northern_library==null,"tree nodes and library released "+tag)
	if not bool(game.options.plants): check(c.plants==0 and c.plant_batches==0 and c.plant_pools==0 and c.ground_decor==0 and c.plant_shadow_batches_visible==0,"no plant work "+tag)
	if not bool(game.options.mobs): check(c.mob_actors==0 and c.mob_providers==0 and c.mob_bodies==0 and c.nav_jobs==0 and c.nav_pending==0 and c.nav_indices_running==0,"no mob/nav work "+tag)
	if not bool(game.options.shadows): check(not game.sun.shadow_enabled and c.plant_shadow_batches_visible==0,"shadows off "+tag)
	evidence[tag]=c
func measure_short(tag: String) -> void:
	for i: int in range(15): await RenderingServer.frame_post_draw
	var times: Array[float]=[]
	var draws: Array[float]=[]
	var tris: Array[float]=[]
	for i: int in range(24):
		var start:=Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		times.append(float(Time.get_ticks_usec()-start)/1000.0)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	times.sort(); draws.sort(); tris.sort()
	evidence[tag]={"p50":times[12],"p95":times[22],"draw_p50":draws[12],"tri_p50":tris[12],"counts":game.actual_counts()}
func save_state() -> Dictionary:
	var result: Dictionary={}
	for dir: String in DirAccess.get_directories_at("user://saves"):
		for file: String in DirAccess.get_files_at("user://saves/"+dir):
			var path:="user://saves/"+dir+"/"+file
			result[path]=FileAccess.get_sha256(path)
	return result
func settled(fixed: bool,limit_ms: int=180000) -> bool:
	var deadline:=Time.get_ticks_msec()+limit_ms
	while Time.get_ticks_msec()<deadline:
		if game.stage_error!="": break
		var ok: bool=game.ready_world and game.renderer_request<0 and not game.renderer_switching and game.terrain_runtime.worker==null and game.terrain_runtime.pending_surface.is_empty() and game.terrain_runtime.surface.queue.is_empty() and game.terrain_runtime.surface.fixed_trial==fixed and game.terrain_runtime.surface.active.size()==1 and game.terrain_runtime.surface.active.has(game.active_sector)
		if ok:
			for p: Node in game.visible_pages_test():
				if not p.plants_ready or (bool(game.options.mobs) and p.ecology.is_empty()): ok=false
		if ok: return true
		await process_frame
	check(false,"actual one-page renderer/components ready "+str(fixed)+" "+str(game.stage_error))
	return false

func matched(tag: String,anchor: Vector3,sector: Vector2i) -> void:
	check(game.player.position==anchor and game.active_sector==sector and game.stream_pages.is_empty() and game.terrain_runtime.surface.active.size()==1 and game.terrain_runtime.surface.active.has(sector),"same land anchor and page "+tag)
	check(game.terrain_runtime.errors.is_empty(),"runtime error-free "+tag)

func run() -> void:
	out=OS.get_environment("DIAGNOSTIC_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	var sentinel_dir:="user://saves/diagnostic-combined-"+str(Time.get_ticks_usec())
	check(DirAccess.make_dir_recursive_absolute(sentinel_dir)==OK,"save sentinel")
	var sentinel_path:=sentinel_dir+"/state.json"
	check(not FileAccess.file_exists(sentinel_path),"fresh sentinel")
	var sentinel:=FileAccess.open(sentinel_path,FileAccess.WRITE)
	if sentinel!=null:
		sentinel.store_string('{"diagnostic_fixture":true,"unchanged":123}')
		sentinel.close()
	var saves:=save_state()
	check(saves.has(sentinel_path),"real save sentinel")
	game=load("res://voxel3d/diagnostic_explorer.tscn").instantiate()
	game.diagnostic_single_page=true
	root.add_child(game)
	if not await settled(false):
		quit(1)
		return
	var sector: Vector2i=game.active_sector
	var anchor: Vector3=game.player.position
	var land: Node=game.world
	var full: Dictionary={"trees":true,"plants":true,"mobs":true,"shadows":true}
	var off: Dictionary={"trees":false,"plants":false,"mobs":false,"shadows":false}
	var initial: Dictionary=game.actual_counts()
	check(initial.native_instances>0 and initial.plants>0 and initial.mob_actors>0,"actual trees plants and mobs on real land")
	evidence["anchor"]=str(anchor)
	evidence["page"]=str(sector)
	await capture("native-ui")
	game.settings_box.hide()
	for fixed: bool in [false,true]:
		if fixed: game.request_renderer(true)
		if not await settled(fixed):
			quit(1)
			return
		var prefix: String="fixed" if fixed else "native"
		check(game.world==land,"same authoritative world across renderer switch")
		matched(prefix,anchor,sector)
		for zoom: float in [14.0,24.0]:
			game.camera.size=zoom
			for yaw: int in range(4):
				game.heading=yaw
				await process_frame
				await capture(prefix+"-"+str(int(zoom))+"-yaw"+str(yaw))
			game.top_view=true
			await process_frame
			await capture(prefix+"-"+str(int(zoom))+"-top")
			game.top_view=false
		game.camera.size=24.0
		game.heading=0
		await process_frame
		await measure_short(prefix+"-full")
		matched(prefix+"-full",anchor,sector)
		for key: String in ["trees","plants","mobs","shadows","terrain"]:
			var mode: Dictionary=full.duplicate()
			if key=="terrain": mode=off.duplicate()
			else: mode[key]=false
			game.set_options(mode,key=="terrain")
			if not await settled(fixed):
				quit(1)
				return
			matched(prefix+"-off-"+key,anchor,sector)
			off_checks(prefix+"-off-"+key)
			await measure_short(prefix+"-off-"+key)
			await capture(prefix+"-off-"+key)
			matched(prefix+"-after-"+key,anchor,sector)
			game.set_options(full)
			if not await settled(fixed):
				quit(1)
				return
	var single: Dictionary=game.actual_counts()
	game.set_bulk_mode(true)
	if not await settled(true):
		quit(1)
		return
	var bulk: Dictionary=game.actual_counts()
	check(single.plants==bulk.plants and single.plant_batches==bulk.plant_batches,"same vegetation count and batches")
	evidence["plant_single"]=single
	evidence["plant_bulk"]=bulk
	await capture("fixed-bulk")
	game.set_bulk_mode(false)
	if not await settled(true):
		quit(1)
		return
	for i: int in range(16):
		var bits:=i^(i>>1)
		var mode: Dictionary={}
		var names:=["trees","plants","mobs","shadows"]
		for j: int in range(4): mode[names[j]]=bool(bits&(1<<j))
		game.set_options(mode)
		if not await settled(true):
			quit(1)
			return
		off_checks("combo-"+str(bits))
	game.set_options(full)
	if not await settled(true):
		quit(1)
		return
	for i: int in range(3):
		for j: int in range(6): await process_frame
		await capture("fixed-mob-frame-"+str(i))
	game.request_renderer(false)
	if not await settled(false):
		quit(1)
		return
	check(game.world==land,"native rollback same world")
	matched("rollback",anchor,sector)
	await capture("native-return")
	game.set_options(off,true)
	if not await settled(false):
		quit(1)
		return
	var before: Dictionary=game.actual_counts()
	for i: int in range(5): await process_frame
	var after: Dictionary=game.actual_counts()
	check(before.mob_tick_calls==after.mob_tick_calls and before.mob_render_calls==after.mob_render_calls and before.plant_tick_calls==after.plant_tick_calls,"off work counters stay unchanged")
	game.start_measurement()
	while game.sample_active: await process_frame
	var log: Variant=JSON.parse_string(FileAccess.get_file_as_string(game.saved_log_path)) if not game.saved_log_path.is_empty() else null
	check(log is Dictionary and bool(log.get("complete",false)) and float(log.get("sample_seconds",0))>=15.0 and log.get("commit","")!="unavailable" and log.get("renderer","")=="native","actual complete 15s LOG")
	check(save_state()==saves,"normal saves unchanged")
	await capture("log-saved")
	evidence["log"]=log
	evidence["failures"]=failures
	var file:=FileAccess.open(out+"/fixture.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(evidence))
	print("TAMU_DIAGNOSTIC_FAILURES=",failures)
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

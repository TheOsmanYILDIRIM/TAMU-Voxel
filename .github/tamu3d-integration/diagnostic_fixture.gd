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

func settle(max_ms: int=210000) -> void:
	var until:=Time.get_ticks_msec()+max_ms
	var stable:=0
	var next_report:=0
	while Time.get_ticks_msec()<until:
		var wanted: Array=game.desired_stream_pages()
		var ok: bool=game.stream_worker==null and not game.terrain_runtime.worker_busy() and game.stream_pages.size()==wanted.size()
		for key: Vector2i in wanted:
			if not game.stream_pages.has(key): ok=false
		for p: Node in game.visible_pages_test():
			if not p.static_ready or not p.plants_ready or (bool(game.options.mobs) and game.page_distance_sq(p.sector)<=MobConfig.SIM_FAR*MobConfig.SIM_FAR and p.ecology.is_empty()): ok=false
		if Time.get_ticks_msec()>=next_report:
			next_report=Time.get_ticks_msec()+5000
			var per_page: Array=[]
			for p: Node in game.visible_pages_test():
				per_page.append({"page":str(p.sector),"static":p.static_ready,"plants":p.plants_ready,"decor_pending":p.decor_build_pending,"decor_cursor":p.decor_build_cursor,"plant_cursor":p.vegetation.build_cursor if is_instance_valid(p.vegetation) else -1,"ecology":not p.ecology.is_empty(),"distance_sq":game.page_distance_sq(p.sector)})
			print("TAMU_SETTLE_STATE ",JSON.stringify({"wanted":str(wanted),"resident":str(page_keys()),"stream_worker":game.stream_worker!=null,"runtime":game.terrain_runtime.statistics(),"per_page":per_page,"stable":stable}))
		stable=stable+1 if ok else 0
		if stable>=20: return
		await process_frame
	check(false,"settled fixed camera page set")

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
	for i: int in range(50):
		var start:=Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		times.append(float(Time.get_ticks_usec()-start)/1000.0)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	times.sort(); draws.sort(); tris.sort()
	evidence[tag]={"p50":times[25],"p95":times[47],"draw_p50":draws[25],"tri_p50":tris[25],"counts":game.actual_counts()}
func save_state() -> Dictionary:
	var result: Dictionary={}
	for dir: String in DirAccess.get_directories_at("user://saves"):
		for file: String in DirAccess.get_files_at("user://saves/"+dir):
			var path:="user://saves/"+dir+"/"+file
			result[path]=FileAccess.get_sha256(path)
	return result
func run() -> void:
	out=OS.get_environment("DIAGNOSTIC_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	# CI only: prove actual existing slot-like bytes survive, not merely an
	# empty directory comparison. Never overwrite an existing path.
	var sentinel_dir:="user://saves/diagnostic-fixture-"+str(Time.get_ticks_usec())
	check(DirAccess.make_dir_recursive_absolute(sentinel_dir)==OK,"isolated save sentinel directory")
	var sentinel_path:=sentinel_dir+"/state.json"
	check(not FileAccess.file_exists(sentinel_path),"sentinel fresh path")
	var sentinel:=FileAccess.open(sentinel_path,FileAccess.WRITE)
	check(sentinel!=null,"sentinel opened")
	if sentinel!=null:
		sentinel.store_string('{"diagnostic_fixture":true,"unchanged":123}')
		sentinel.close()
	var saves:=save_state()
	check(saves.has(sentinel_path),"nonempty save snapshot")
	game=load("res://voxel3d/diagnostic_explorer.tscn").instantiate()
	root.add_child(game)
	await wait_ready()
	await wait_components()
	off_checks("default")
	check(game.actual_counts().native_instances>0 and game.actual_counts().plants>0 and game.actual_counts().mob_actors>0,"actual native tree plant and mob content")
	await capture("ui-default")
	game.settings_box.hide()
	for zoom: float in [14.0,24.0]:
		game.camera.size=zoom
		for yaw: int in range(4):
			game.heading=yaw
			await process_frame
			await capture("all-"+str(int(zoom))+"-yaw"+str(yaw))
		game.top_view=true
		await process_frame
		await capture("all-"+str(int(zoom))+"-top")
		game.top_view=false
	game.heading=0
	game.camera.size=24.0
	await settle()
	var matched_pages:=page_keys()
	var anchor: Vector3=game.player.position
	evidence["matched_pages"]=str(matched_pages)
	for key: String in ["trees","plants","mobs","shadows"]:
		var mode: Dictionary={"trees":true,"plants":true,"mobs":true,"shadows":true}
		game.set_options(mode)
		await settle()
		check(page_keys()==matched_pages and game.player.position==anchor,"same baseline page set and anchor "+key)
		await measure_short("baseline-"+key)
		mode[key]=false
		game.set_options(mode)
		await settle()
		check(page_keys()==matched_pages and game.player.position==anchor,"same off page set and anchor "+key)
		off_checks("off-"+key)
		await measure_short("measure-off-"+key)
		await capture("off-"+key)
		check(page_keys()==matched_pages and game.player.position==anchor,"same pages after sample "+key)
	# Gray code exercises each of the 16 settings combinations.
	for i: int in range(16):
		var bits:=i^(i>>1)
		var mode: Dictionary={}
		var names:=["trees","plants","mobs","shadows"]
		for j: int in range(4): mode[names[j]]=bool(bits&(1<<j))
		game.set_options(mode)
		await wait_components()
		off_checks("combo-"+str(bits))
	game.set_options({"trees":false,"plants":false,"mobs":false,"shadows":false},true)
	await process_frame
	var before: Dictionary=game.actual_counts()
	for i: int in range(5): await process_frame
	var after: Dictionary=game.actual_counts()
	check(before.mob_tick_calls==after.mob_tick_calls and before.mob_render_calls==after.mob_render_calls and before.plant_tick_calls==after.plant_tick_calls,"off actual work does not advance")
	for zoom: float in [14.0,24.0]:
		game.camera.size=zoom
		for yaw: int in range(4):
			game.heading=yaw
			await process_frame
			await capture("terrain-"+str(int(zoom))+"-yaw"+str(yaw))
		game.top_view=true
		await process_frame
		await capture("terrain-"+str(int(zoom))+"-top")
		game.top_view=false
	game.heading=0
	# Free camera movement across real sector boundary; no character or path.
	var until:=Time.get_ticks_msec()+180000
	while game.active_sector==Vector2i.ZERO and Time.get_ticks_msec()<until:
		game.move_anchor(Vector2(0.8,0))
		await process_frame
	check(game.active_sector==Vector2i(1,0),"east free-camera cross")
	off_checks("new-sector-off")
	await capture("cross-east")
	# Explicit park/resume of an actual loaded neighbor, still under OFF toggles.
	if game.stream_pages.has(Vector2i.ZERO):
		var p: Node=game.stream_pages[Vector2i.ZERO]
		game.stream_pages.erase(Vector2i.ZERO)
		game.park_stream_page(Vector2i.ZERO,p)
		off_checks("parked-off")
		check(game.reuse_stream_page(Vector2i.ZERO),"warm reuse")
		off_checks("resumed-off")
	else: check(false,"origin present to park")
	game.set_options({"trees":true,"plants":true,"mobs":true,"shadows":true})
	await wait_components()
	off_checks("resumed-on")
	await capture("resumed-on")
	game.set_options({"trees":false,"plants":false,"mobs":false,"shadows":false},true)
	# Return through the same real sector boundary; avoid water-only LOG.
	var deadline:=Time.get_ticks_msec()+180000
	while (game.active_sector!=Vector2i.ZERO or absf(game.player.position.x)>0.8) and Time.get_ticks_msec()<deadline:
		game.move_anchor(Vector2(-0.8,0))
		await process_frame
	check(game.active_sector==Vector2i.ZERO and absf(game.player.position.x)<=0.8,"return to origin land")
	await settle()
	await capture("return-land")
	game.start_measurement()
	while game.sample_active: await process_frame
	check(not game.saved_log_path.is_empty(),"verified log file")
	var log: Variant=JSON.parse_string(FileAccess.get_file_as_string(game.saved_log_path)) if not game.saved_log_path.is_empty() else null
	check(log is Dictionary and bool(log.get("complete",false)) and float(log.get("sample_seconds",0))>=15.0 and log.get("commit","")!="unavailable","real 15s report and exact commit")
	check(save_state()==saves,"normal saves unchanged including nonempty sentinel")
	check(DirAccess.remove_absolute(sentinel_path)==OK and DirAccess.remove_absolute(sentinel_dir)==OK,"remove only fixture sentinel")
	await capture("log-saved")
	evidence["failures"]=failures
	evidence["log"]=log
	var f:=FileAccess.open(out+"/fixture.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(evidence))
	print("TAMU_DIAGNOSTIC_FAILURES=",failures)
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

extends SceneTree
const S=preload("res://voxel3d/scale.gd")
var failures:=0
const DEST:=Vector2i.RIGHT
func _initialize() -> void: call_deferred("run")
func check(ok: bool,label: String) -> void:
	if not ok: failures+=1; push_error("FAIL: "+label)
func ready_page(game: Node3D) -> bool:
	var target: Variant=game.stream_pages.get(DEST)
	return is_instance_valid(target) and target.static_ready and not target.ecology.is_empty()
func wait_page(game: Node3D) -> bool:
	var deadline:=Time.get_ticks_msec()+100000
	while Time.get_ticks_msec()<deadline:
		if ready_page(game): return true
		game.pump_sector_stream()
		await process_frame
	return ready_page(game)
func run() -> void:
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false); game.set_physics_process(false); game.paused_game=true
	game.world.player_cell=Vector2i(39,0); game.player.position=game.world.center(game.world.player_cell)
	game.queued_cross=DEST
	var records: Array=[]
	var t:=Time.get_ticks_usec()
	game.request_sector_preview(DEST)
	var cold: bool=await wait_page(game)
	check(cold,"cold page fully ready")
	if not cold:
		quit(1)
		return
	var cold_us:=Time.get_ticks_usec()-t
	var cold_id: int=game.stream_pages[DEST].get_instance_id()
	records.append({"kind":"cold","ready_us":cold_us,"scene_id":cold_id,"builds":game.stream_prepared_count})
	for iteration: int in range(3):
		var previous_id: int=game.stream_pages[DEST].get_instance_id()
		var builds: int=game.stream_prepared_count
		var wanted: Array[Vector2i]=[]
		for key: Vector2i in game.stream_pages:
			if key!=DEST: wanted.append(key)
		var begin:=Time.get_ticks_usec()
		game.prune_stream_pages(wanted)
		var prune_us:=Time.get_ticks_usec()-begin
		check(not game.stream_pages.has(DEST),"target left active window")
		begin=Time.get_ticks_usec()
		game.request_sector_preview(DEST)
		var ready: bool=await wait_page(game)
		var reload_us:=Time.get_ticks_usec()-begin
		check(ready,"returned page fully ready")
		if not ready: break
		var same: bool=game.stream_pages[DEST].get_instance_id()==previous_id
		var added: int=game.stream_prepared_count-builds
		records.append({"kind":"return","iteration":iteration,"prune_us":prune_us,"ready_us":reload_us,"same_instance":same,"new_builds":added})
		if game.get("stream_warm_pages")!=null: check(same and added==0,"warm return no cold build")
	var result: Dictionary={"revision":OS.get_environment("TEST_REVISION"),"records":records,"pump_peak_us":game.stream_peak_pump_usec,"ecology_peak_us":game.stream_peak_ecology_usec,"static_stage_peak_us":game.preview_stage_peaks,"publish_peak_us":game.stream_peak_publish_usec,"prune_peak_us":game.stream_peak_prune_usec,"static_memory_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),"failures":failures}
	if game.get("stream_warm_pages")!=null:
		result["warm_cache"]={"hits":game.stream_cache_hits,"misses":game.stream_cache_misses,"parked":game.stream_cache_parks,"evictions":game.stream_cache_evictions,"reuse_peak_us":game.stream_cache_peak_reuse_usec,"provider_peak_us":game.stream_ecology_provider_peak,"events":game.stream_events}
	var f:=FileAccess.open(OS.get_environment("RUNNER_TEMP").path_join("stream-benchmark.json"),FileAccess.WRITE)
	if f!=null: f.store_string(JSON.stringify(result)); f.close()
	print("TAMU_CI_STREAM ",JSON.stringify(result))
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

extends SceneTree
const Probe = preload("res://voxel3d/performance_probe.gd")
var failures := 0
func check(ok: bool,label: String) -> void:
	if not ok: failures+=1; push_error("FAIL: "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false); game.set_physics_process(false)
	await process_frame
	var probe: Probe=game.perf_probe
	var shadow: bool=game.sun.shadow_enabled
	probe.start(game,0.0,0.001)
	probe.set_mode(game,"no_shadows")
	check(not game.sun.shadow_enabled,"shadow isolation")
	probe.set_mode(game,"simple_terrain")
	check(game.sun.shadow_enabled==shadow and probe.saved_materials.size()>0 and probe.mode=="simple_terrain","restore shadow and register shader isolation")
	if DisplayServer.get_name()!="headless": check(game.world.grass_material.get_shader_parameter("diagnostic_simple")==true,"actual shader uniform enabled")
	probe.set_mode(game,"baseline")
	check(probe.saved_materials.is_empty() and game.world.grass_material.get_shader_parameter("diagnostic_simple")!=true,"shader restored")
	probe.rows.append({"frame_ms":16.0,"physics_ticks":2,"cpu_us":{"fixture":100,"mob_simulation":6000}})
	probe.snapshot(game,16.0)
	probe.finish_stage()
	probe.stop(game,true)
	check(not probe.running and probe.report["stages"].size()==1 and probe.report["stages"][0]["summary"]["p95_ms"]==16.0,"completed stage summary")
	check(probe.report["stages"][0]["summary"]["physics_ticks_total"]==2 and probe.report["stages"][0]["summary"]["catchup_frames"]==1 and is_equal_approx(float(probe.report["stages"][0]["summary"]["mean_cpu_ms_per_physics_tick"]["mob_simulation"]),3.0),"physics catch-up reported separately from per-tick CPU cost")
	check(probe.backup_saved and FileAccess.file_exists(Probe.OUTPUT),"single LOG backup confirmed")
	var shadow_mode: int=game.sun.directional_shadow_mode
	probe.start(game,0.0,65.0,true)
	check(probe.active_modes.size()==3 and probe.mode=="live_baseline" and probe.sample_usec==65000000,"65 second live test configuration")
	probe.set_mode(game,"live_single_shadow")
	check(game.sun.directional_shadow_mode==DirectionalLight3D.SHADOW_ORTHOGONAL,"temporary single shadow projection")
	probe.set_mode(game,"live_baseline_end")
	check(game.sun.directional_shadow_mode==shadow_mode,"live baseline restores original projection")
	probe.rows.append({"frame_ms":65000.0,"cpu_us":{}})
	probe.stage_motion=5.0; probe.stage_attacks=2
	probe.finish_stage()
	check(probe.stages[0]["summary"]["valid_live_sample"]==true,"valid moving combat sample")
	probe.stop(game)
	check(game.sun.directional_shadow_mode==shadow_mode and not probe.running,"live stop restores original projection")
	probe.start(game,0.0,65.0,true)
	probe.rows.append({"frame_ms":30.0,"cpu_us":{"fixture":100}})
	probe.stop(game)
	check(not probe.report["completed"] and probe.report["stages"].size()==1 and not probe.report["stages"][0]["summary"]["complete_sample"],"manual stop retains partial frame data")
	game.queue_free()
	await process_frame
	print("PERF_PROBE_FAILURES=",failures)
	quit(0 if failures==0 else 1)

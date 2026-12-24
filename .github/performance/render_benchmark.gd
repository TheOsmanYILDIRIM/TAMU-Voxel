extends SceneTree
const Trees=preload("res://voxel3d/voxel_trees.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	Engine.max_fps=0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.clock.time_of_day=0.42
	game.apply_lighting()
	var deadline:=Time.get_ticks_msec()+180000
	var ready:=false
	while Time.get_ticks_msec()<deadline:
		await process_frame
		if game.tree_bake_finished and game.tree_bake_ok and game.world.terrain.is_area_meshed(AABB(Vector3(-50,maxf(0.0,game.player.position.y/0.2-8.0),-50),Vector3(100,16,100))):
			ready=true
			for page: Vector2i in game.desired_stream_pages():
				if not game.stream_pages.has(page) or not game.stream_pages[page].static_ready: ready=false; break
			if ready: break
	if not ready:
		push_error("FAIL: real render world not ready")
		quit(1)
		return
	game.performance_hud.visible=true
	var probe: Variant=game.perf_probe
	probe.start(game,2.0,5.0)
	var moved:=false
	deadline=Time.get_ticks_msec()+180000
	while probe.running and Time.get_ticks_msec()<deadline:
		await process_frame
		if probe.mode=="walking_baseline" and not moved:
			moved=true
			for d: Vector2i in [Vector2i.RIGHT,Vector2i.LEFT,Vector2i.DOWN,Vector2i.UP]:
				var q: Vector2i=game.world.player_cell+d*4
				if game.world.passable(q):
					var targets: Array[Vector2i]=[q]
					game.request_player_path(targets)
					break
	if probe.running:
		probe.stop(game)
		push_error("FAIL: probe timeout")
		quit(1)
		return
	var valid: bool=probe.report.get("completed",false) and probe.stages.size()==probe.MODES.size()
	for stage: Dictionary in probe.stages:
		if int(stage["summary"]["frames"])<2: valid=false
	probe.report["ci_environment"]="GitHub Linux Xvfb Compatibility; software GPU possible; not Android"
	probe.report["tree_bake_origin"]=Trees.bake_origin
	probe.report["commit"]=OS.get_environment("GITHUB_SHA")
	var ok: bool=probe.write(OS.get_environment("RUNNER_TEMP").path_join("render-benchmark.log"))
	print("TAMU_CI_RENDER_OK=",int(valid and ok))
	game.queue_free()
	await process_frame
	quit(0 if valid and ok else 1)

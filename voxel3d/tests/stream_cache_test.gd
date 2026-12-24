extends SceneTree
const World = preload("res://voxel3d/world.gd")
const S = preload("res://voxel3d/scale.gd")
var failures := 0
func check(ok: bool,label: String) -> void:
	if not ok: failures+=1; push_error("FAIL: "+label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var game: Node3D=load("res://voxel3d/main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false); game.set_physics_process(false)
	await process_frame
	var target := World.new()
	target.position=Vector3.RIGHT*S.SECTOR_METRES
	game.add_child(target)
	target.setup(20261205,false,{},false,Vector2i.RIGHT,{},true)
	target.static_ready=true
	var marker := Node3D.new()
	target.objects_root.add_child(marker)
	var generator: Variant=target.generator
	game.stream_pages[Vector2i.RIGHT]=target
	var builds: int=game.stream_prepared_count
	var wanted: Array[Vector2i]=[]
	game.prune_stream_pages(wanted)
	check(game.stream_warm_pages.get(Vector2i.RIGHT)==target and not target.visible,"park real native sector")
	check(not game.stream_pages.has(Vector2i.RIGHT) and not game.window_pages().has(target),"parked sector excluded from live window")
	game.request_sector_preview(Vector2i.RIGHT)
	check(game.stream_pages.get(Vector2i.RIGHT)==target and target.visible and target.generator==generator and is_instance_valid(marker),"same native scene and resources reused")
	check(game.stream_prepared_count==builds and game.stream_cache_hits==1,"no second generator build")
	var twin := World.new()
	twin.position=target.position
	game.add_child(twin)
	twin.setup(20261205,false,{},false,Vector2i.RIGHT,{},true)
	twin.static_ready=true
	var record: Dictionary={"removed":{},"edits":{},"placed":[]}
	twin.player_cell=twin.cell_at(twin.to_local(game.player.global_position))
	game.build_page_ecology(twin,record.duplicate(true),Vector2i.ZERO,{},null)
	game.start_stream_ecology(target,record.duplicate(true),1)
	check(game.stream_ecology_target==target and target.ecology.is_empty(),"budgeted setup suspends before publication")
	game.prune_stream_pages(wanted)
	check(game.stream_warm_pages.get(Vector2i.RIGHT)==target and not target.visible,"incomplete ecology parks without publication")
	game.request_sector_preview(Vector2i.RIGHT)
	check(game.stream_pages.get(Vector2i.RIGHT)==target and game.stream_ecology_target==target,"warm return resumes exact pending setup")
	var deadline := Time.get_ticks_msec()+120000
	while game.stream_ecology_target==target and Time.get_ticks_msec()<deadline:
		await process_frame
		game.advance_stream_ecology()
	check(game.stream_ecology_target==null,"cooperative setup reaches publication within deadline")
	check(game.stream_ecology_target==null and not target.ecology.is_empty(),"cooperative build publishes exactly once")
	check(ecology_records(twin)==ecology_records(target),"sliced and synchronous initial records match")
	twin.free()
	game.prune_stream_pages(wanted)
	check(game.stream_warm_pages.size()<=game.MAX_WARM_PAGES,"bounded resident cache")
	game.discard_preview(null,false,Vector2i.ZERO,false)
	check(game.stream_warm_pages.is_empty() and not is_instance_valid(target),"cache invalidated for new save or layer")
	var cancelled := World.new()
	game.add_child(cancelled)
	cancelled.setup(20261205,false,{},false,Vector2i.RIGHT,{},true)
	cancelled.static_ready=true
	game.stream_pages[Vector2i.RIGHT]=cancelled
	game.start_stream_ecology(cancelled,record.duplicate(true),1)
	check(game.stream_ecology_target==cancelled,"cancellation starts a pending setup")
	game.discard_preview(null,false,Vector2i.ZERO,false)
	check(game.stream_ecology_target==null and not is_instance_valid(cancelled),"discard cancels unfinished ecology")
	print("STREAM_CACHE_FAILURES=",failures)
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

func ecology_records(target: World) -> Dictionary:
	var actors: Dictionary=target.ecology["dormant"].duplicate(true)
	for provider: Node in target.ecology["groups"]: actors.merge(provider.save_live_records(),true)
	actors.merge(target.ecology["hunting"].save_live_records(),true)
	return actors

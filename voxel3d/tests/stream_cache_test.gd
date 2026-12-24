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
	game.prune_stream_pages(wanted)
	check(game.stream_warm_pages.size()<=game.MAX_WARM_PAGES,"bounded resident cache")
	game.discard_preview(null,false,Vector2i.ZERO,false)
	check(game.stream_warm_pages.is_empty() and not is_instance_valid(target),"cache invalidated for new save or layer")
	print("STREAM_CACHE_FAILURES=",failures)
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

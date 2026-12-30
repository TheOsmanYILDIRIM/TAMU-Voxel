extends SceneTree
## Offline pre-bake with the exact game seed, mode and region. Run:
## godot --headless --path . -s res://voxel3d/a2_prebake_region.gd -- SEED X Z RADIUS V4_SURFACE
## Modes: V4_SURFACE, V4_CAVE, V3_SURFACE, V3_CAVE. Pass actual layer seed
## (game cave seed includes its existing +71 offset). Writes only disposable cache.
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const S=preload("res://voxel3d/scale.gd")
var worker: Thread
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=5 or not args[0].is_valid_int() or not args[1].is_valid_int() or not args[2].is_valid_int() or not args[3].is_valid_int():
		push_error("Expected SEED X Z RADIUS MODE")
		quit(2)
		return
	var center:=Vector2i(int(args[1]),int(args[2]))
	var radius:=int(args[3])
	if not S.valid_sector(center) or radius<0 or radius>2 or not args[4] in ["V4_SURFACE","V4_CAVE","V3_SURFACE","V3_CAVE"]:
		push_error("Invalid finite sector selection")
		quit(2)
		return
	var cache:=Source.SnapshotCache.new()
	cache.enable_disk()
	worker=Thread.new()
	if worker.start(bake.bind(cache,int(args[0]),center,radius,args[4]),Thread.PRIORITY_LOW)!=OK:
		quit(1)
		return
	while worker.is_alive(): await process_frame
	var status: int=worker.wait_to_finish()
	worker=null
	quit(status)

func bake(cache: Source.SnapshotCache,seed_number: int,center: Vector2i,radius: int,mode: String) -> int:
	var legacy:=mode.begins_with("V3")
	var cave:=mode.ends_with("CAVE")
	var sectors: Array[Vector2i]=[]
	if legacy: sectors.append(Vector2i.ZERO)
	else:
		for z: int in range(-radius,radius+1):
			for x: int in range(-radius,radius+1):
				var k:=center+Vector2i(x,z)
				if S.valid_sector(k): sectors.append(k)
	sectors.sort_custom(func(a: Vector2i,b: Vector2i)->bool: return (a-center).length_squared()<(b-center).length_squared())
	var token:=cache.epoch()
	for i: int in range(sectors.size()):
		var src:=Source.new()
		if not src.configure_cached(seed_number,cave,{},legacy,sectors[i],cache,token): return 1
		print("A2_BAKE_PROGRESS ",JSON.stringify({"done":i+1,"total":sectors.size(),"sector":str(sectors[i]),"hit":src.cache_hit}))
	print("A2_BAKE_DONE ",JSON.stringify(cache.stats()))
	return 0 if int(cache.disk.statistics()["failures"])==0 else 1

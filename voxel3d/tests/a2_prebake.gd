extends SceneTree
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const Disk=preload("res://voxel3d/a2_sector_disk_cache.gd")
const S=preload("res://voxel3d/scale.gd")
const ROOT="user://a2_prebake_fixture"
const SEED=20261205
var failures: int=0
var checked: int=0
var ticks: Array[int]=[]
var worker: Thread

func check(ok: bool,label: String) -> void:
	checked+=1
	if not ok:
		failures+=1
		push_error("A2_PREBAKE_FAIL "+label)

func _initialize() -> void:
	call_deferred("run")

func compare(a: Source,b: Source) -> void:
	check(a.base_levels==b.base_levels and a.land_types==b.land_types and a.rock_types==b.rock_types and a.roof_levels==b.roof_levels and a.fluid_levels==b.fluid_levels and a.raw_levels_m==b.raw_levels_m and a.raw_fluids_m==b.raw_fluids_m and a.river_centers==b.river_centers and a.river_widths==b.river_widths,"packed exact")
	check(a.voxel_origin==b.voxel_origin and a.edits==b.edits and a.legacy==b.legacy and a.cave==b.cave,"identity/overlay")
	for y: int in [-160,-159,-1,0,1,158,159]:
		for x: int in [-160,-159,-1,0,1,158,159]:
			var p:=Vector2i(x,y)
			var h:=a.height_at(p)
			check(h==b.height_at(p) and a.surface_type(p,h)==b.surface_type(p,h) and a.fluid_at(p,h)==b.fluid_at(p,h) and a.cave_clearance(p)==b.cave_clearance(p),"column")
			check(a.smooth_height_m(p)==b.smooth_height_m(p),"smooth")
			for depth: int in [0,h-1,h,35,64]:
				check(a.type_at(p,depth,h)==b.type_at(p,depth,h),"strata")
				if a.cave: check(a.full_cave_type(p,depth)==b.full_cave_type(p,depth),"cave")

func batch(cache: Source.SnapshotCache,keys: Array[Vector2i],token: int,hot: bool) -> Dictionary:
	var start:=Time.get_ticks_usec()
	var generated: int=0
	var hits: int=0
	for k: Vector2i in keys:
		var src:=Source.new()
		if not src.configure_cached(SEED,false,{},false,k,cache,token): return {}
		generated+=int(not src.cache_hit)
		hits+=int(src.cache_hit)
		if hot and not src.cache_hit: return {}
	return {"us":Time.get_ticks_usec()-start,"generated":generated,"hits":hits,"stats":cache.stats()}

func rss() -> Dictionary:
	var output: Array=[]
	var result: Dictionary={"rss_kib":-1,"hwm_kib":-1}
	if OS.execute("cat",["/proc/%d/status"%OS.get_process_id()],output,true)==0 and not output.is_empty():
		for line: String in str(output[0]).split("\n"):
			if line.begins_with("VmRSS:") or line.begins_with("VmHWM:"):
				var fields:=line.replace("\t"," ").split(" ",false)
				if fields.size()>=2: result["rss_kib" if line.begins_with("VmRSS:") else "hwm_kib"]=int(fields[1])
	return result

func timed_batch(cache: Source.SnapshotCache,keys: Array[Vector2i],hot: bool) -> Dictionary:
	worker=Thread.new()
	var rc:=worker.start(batch.bind(cache,keys,cache.epoch(),hot),Thread.PRIORITY_LOW)
	if rc!=OK: return {}
	ticks.clear()
	while worker.is_alive():
		var began:=Time.get_ticks_usec()
		await process_frame
		ticks.append(Time.get_ticks_usec()-began)
	var result: Dictionary=worker.wait_to_finish()
	worker=null
	ticks.sort()
	if not result.is_empty():
		result["frame_interval_p95_us"]=ticks[mini(ticks.size()-1,floori(ticks.size()*0.95))] if not ticks.is_empty() else 0
		result["frames"]=ticks.size()
		result["static_bytes"]=int(Performance.get_monitor(Performance.MEMORY_STATIC))
		result["process_memory"]=rss()
	return result

func run() -> void:
	var dir:=ROOT+"_"+str(OS.get_process_id())+"_"+str(Time.get_ticks_usec())
	var keys: Array[Vector2i]=[]
	for z: int in range(-2,3):
		for x: int in range(-2,3): keys.append(Vector2i(x,z))
	keys.sort_custom(func(a: Vector2i,b: Vector2i)->bool: return a.length_squared()<b.length_squared())
	var nine: Array[Vector2i]=[]
	for z: int in range(-1,2):
		for x: int in range(-1,2): nine.append(Vector2i(x,z))
	var cache:=Source.SnapshotCache.new()
	cache.enable_disk(dir)
	var cold9: Dictionary=await timed_batch(cache,nine,false)
	var cold25: Dictionary=await timed_batch(cache,keys,false)
	var reopened:=Source.SnapshotCache.new()
	reopened.enable_disk(dir)
	var warm9: Dictionary=await timed_batch(reopened,nine,true)
	reopened.advance_epoch(true)
	var warm25: Dictionary=await timed_batch(reopened,keys,true)
	print("TAMU_A2_PREBAKE_METRIC ",JSON.stringify({"cold9":cold9,"expand25":cold25,"reopen9":warm9,"reopen25":warm25}))
	check(cold9.get("generated",-1)==9 and cold25.get("generated",-1)==16,"finite cold generation")
	check(warm9.get("generated",-1)==0 and warm25.get("generated",-1)==0,"disk warm zero generation")
	check(int(reopened.disk.statistics()["files"])==25 and int(reopened.disk.statistics()["bytes"])==int(cache.disk.statistics()["bytes"]),"reopen inventory exact")
	for sample: Dictionary in [cold9,cold25,warm9,warm25]:
		check(not sample.is_empty() and int(sample.get("process_memory",{}).get("rss_kib",-1))>0,"valid process RSS")
	check(int(cache.disk.statistics()["files"])<=64 and int(cache.disk.statistics()["bytes"])<=64*1024*1024,"disk bounds")
	for k: Vector2i in [Vector2i(-1,-1),Vector2i.ZERO,Vector2i(1,0)]:
		var delta: Dictionary={S.key(Vector2i.ZERO):2}
		var old:=Source.new()
		old.configure(SEED,false,delta,false,k)
		var src:=Source.new()
		check(src.configure_cached(SEED,false,delta,false,k,reopened,reopened.epoch()) and src.cache_hit,"reopen edited")
		compare(old,src)
	for legacy: bool in [false,true]:
		for cave: bool in [false,true]:
			if not legacy and not cave: continue
			var old:=Source.new()
			old.configure(SEED,cave,{},legacy,Vector2i(-1,0))
			var src:=Source.new()
			check(src.configure_cached(SEED,cave,{},legacy,Vector2i(-1,0),cache,cache.epoch()),"mode bake")
			reopened.advance_epoch(true)
			check(src.configure_cached(SEED,cave,{},legacy,Vector2i(-1,0),reopened,reopened.epoch()) and src.cache_hit,"mode reopen")
			compare(old,src)
	# Corrupt one exact file and prove regeneration. Seed isolation + stale token.
	reopened.advance_epoch(true)
	var key: String=Source._cache_key(SEED,false,Vector2i.ZERO)
	var file:=FileAccess.open(reopened.disk.path_for(key),FileAccess.WRITE)
	check(file!=null,"corrupt fixture file")
	if file!=null:
		file.store_string("bad")
		file.close()
	var regenerated:=Source.new()
	check(regenerated.configure_cached(SEED,false,{},false,Vector2i.ZERO,reopened,reopened.epoch()) and not regenerated.cache_hit,"corruption fallback")
	check(int(reopened.disk.statistics()["corrupt"])==1,"corruption detected")
	var original:=Source.new()
	original.configure(SEED,false)
	compare(original,regenerated)
	var other:=Source.new()
	check(other.configure_cached(SEED+1,false,{},false,Vector2i.ZERO,reopened,reopened.epoch()) and not other.cache_hit,"seed isolation")
	var stale:=reopened.epoch()
	reopened.advance_epoch(true)
	check(not other.configure_cached(SEED,false,{},false,Vector2i.ZERO,reopened,stale),"epoch rejection")
	# Fill with valid small snapshots under a second namespace; total cap must
	# hold across versions, without touching an unrelated file.
	var extra:=Disk.new(dir)
	extra.version_key="old-version-fixture"
	var marker:=FileAccess.open(dir.path_join("do-not-delete.txt"),FileAccess.WRITE)
	marker.store_string("unrelated")
	marker.close()
	var encoded:=var_to_bytes([1,2,3]).compress(FileAccess.COMPRESSION_FASTLZ)
	for i: int in range(70): extra.write("fixture:"+str(i),encoded,var_to_bytes([1,2,3]).size(),[])
	check(int(extra.statistics()["files"])==64 and int(extra.statistics()["bytes"])<=64*1024*1024,"cross-version budget")
	check(FileAccess.file_exists(dir.path_join("do-not-delete.txt")),"unrelated file retained")
	print("TAMU_A2_PREBAKE_PARITY ",JSON.stringify({"checked":checked,"failures":failures,"disk":reopened.disk.statistics()}))
	quit(0 if failures==0 else 1)

extends SceneTree
const S = preload("res://voxel3d/scale.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
const Baseline = preload("res://voxel3d/a2_terrain_sampler_pinned.gd")
const Sampler = preload("res://voxel3d/a2_terrain_sampler.gd")
const SEED: int = 20261205
var failures: int = 0
var checked: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checked+=1
	if not ok:
		failures+=1
		if failures<=30: push_error("A2 MOBILE FAIL: "+label)

# Linux runner CPU ticks, not a device result. Portable fallback -1.
func proc_text(name: String) -> String:
	var output: Array = []
	if OS.execute("cat",["/proc/%d/%s"%[OS.get_process_id(),name]],output,true)!=0 or output.is_empty():
		return ""
	return str(output[0])

func cpu_ticks() -> int:
	var f := proc_text("stat")
	if f.is_empty() or f.rfind(")")<0: return -1
	var fields := f.substr(f.rfind(")")+2).split(" ",false)
	if fields.size()<15 or not fields[11].is_valid_int() or not fields[12].is_valid_int(): return -1
	return int(fields[11])+int(fields[12])

func proc_memory() -> Dictionary:
	var values := {"rss_kib":-1,"hwm_kib":-1}
	for line: String in proc_text("status").split("\n"):
		if line.begins_with("VmRSS:") or line.begins_with("VmHWM:"):
			var fields := line.replace("\t"," ").split(" ",false)
			if fields.size()>=2:
				values["rss_kib" if line.begins_with("VmRSS:") else "hwm_kib"]=int(fields[1])
	return values

func mem_bytes() -> int:
	return int(Performance.get_monitor(Performance.MEMORY_STATIC))

func payload(p: RefCounted) -> int:
	return p.base_levels.size()+p.land_types.size()+p.roof_levels.size()+p.rock_types.size()+4*(p.fluid_levels.size()+p.raw_levels_m.size()+p.raw_fluids_m.size()+p.river_centers.size()+p.river_widths.size())

func compare(old: RefCounted, candidate: RefCounted, label: String) -> void:
	check(old.base_levels==candidate.base_levels,label+" base")
	check(old.land_types==candidate.land_types,label+" land")
	check(old.roof_levels==candidate.roof_levels,label+" roof")
	check(old.rock_types==candidate.rock_types,label+" rock")
	check(old.fluid_levels==candidate.fluid_levels,label+" fluid")
	check(old.raw_levels_m==candidate.raw_levels_m,label+" raw height")
	check(old.raw_fluids_m==candidate.raw_fluids_m,label+" raw water")
	check(old.river_centers==candidate.river_centers,label+" river centers")
	check(old.river_widths==candidate.river_widths,label+" river widths")
	check(old.voxel_origin==candidate.voxel_origin,label+" origin")
	check(old.edits==candidate.edits,label+" edit overlay")
	check(old.height_limit()==candidate.height_limit(),label+" limit")
	for z: int in [-160,-159,-121,-40,-1,0,1,39,158,159]:
		for x: int in [-160,-159,-121,-40,-1,0,1,39,158,159]:
			var p := Vector2i(x,z)
			var h: int = old.height_at(p)
			check(h==candidate.height_at(p),label+" height")
			check(old.surface_type(p,h)==candidate.surface_type(p,h),label+" material")
			check(old.fluid_at(p,h)==candidate.fluid_at(p,h),label+" fluid_at")
			check(old.cave_clearance(p)==candidate.cave_clearance(p),label+" clearance")
			check(old.smooth_height_m(p)==candidate.smooth_height_m(p),label+" smooth")
			for y: int in [0,maxi(0,h-4),h-1,h,35,64]:
				check(old.type_at(p,y,h)==candidate.type_at(p,y,h),label+" type")
				if old.cave: check(old.full_cave_type(p,y)==candidate.full_cave_type(p,y),label+" cave volume")

func metrics(name: String, started: int, cpu: int, memory: int, pages: Array, cache: Sampler.SnapshotCache = null) -> void:
	var bytes: int = 0
	var reused: int = 0
	var hits: int = 0
	for p: RefCounted in pages:
		bytes+=payload(p)
		if p.get_script()==Sampler:
			reused+=p.lattice_reused
			hits+=int(p.cache_hit)
	var stats: Dictionary = cache.stats() if cache!=null else {"pages":0,"payload_bytes":0}
	var wall := Time.get_ticks_usec()-started
	var current_cpu := cpu_ticks()
	var process := proc_memory()
	var used_ticks := current_cpu-cpu if current_cpu>=0 and cpu>=0 else -1
	if name.contains("cold") or name.begins_with("baseline_revisit"):
		check(used_ticks>0,"nonzero CPU measurement "+name)
	check(int(process["rss_kib"])>0 and int(process["hwm_kib"])>0,"process memory measurement "+name)
	print("TAMU_A2_MOBILE_METRIC ",JSON.stringify({"name":name,"wall_us":wall,"cpu_ticks":used_ticks,"process_rss_kib":process["rss_kib"],"process_hwm_kib":process["hwm_kib"],"static_delta_bytes":mem_bytes()-memory,"active_payload_bytes":bytes,"cache_payload_bytes":stats["payload_bytes"],"cache_pages":stats["pages"],"hits":hits,"reused_lattice_samples":reused}))

func run() -> void:
	var sectors: Array[Vector2i] = []
	for z: int in range(-1,2):
		for x: int in range(-1,2):
			sectors.append(Vector2i(x,z))
	var reference_pages: Array = []
	var started := Time.get_ticks_usec()
	var cpu := cpu_ticks()
	var memory := mem_bytes()
	var first := Baseline.new()
	first.configure(SEED,false,{},false,sectors[0])
	metrics("baseline_cold_1",started,cpu,memory,[first])
	reference_pages.append(first)
	# Include first page again for independent full 9-page timing.
	reference_pages.clear()
	first=null
	started=Time.get_ticks_usec()
	cpu=cpu_ticks()
	memory=mem_bytes()
	for sector: Vector2i in sectors:
		var p := Baseline.new()
		p.configure(SEED,false,{},false,sector)
		reference_pages.append(p)
	metrics("baseline_cold_9",started,cpu,memory,reference_pages)
	started=Time.get_ticks_usec()
	cpu=cpu_ticks()
	memory=mem_bytes()
	# Pinned baseline has no cache; a revisit still regenerates.
	var repeat := Baseline.new()
	repeat.configure(SEED,false,{},false,sectors[0])
	metrics("baseline_revisit_1",started,cpu,memory,[repeat])
	repeat=null
	started=Time.get_ticks_usec()
	cpu=cpu_ticks()
	memory=mem_bytes()
	var baseline_revisit: Array = []
	for sector: Vector2i in sectors:
		var p := Baseline.new()
		p.configure(SEED,false,{},false,sector)
		baseline_revisit.append(p)
	metrics("baseline_revisit_9",started,cpu,memory,baseline_revisit)
	for i: int in range(sectors.size()):
		compare(reference_pages[i],baseline_revisit[i],"baseline repeat "+str(i))
	baseline_revisit.clear()

	var cache := Sampler.SnapshotCache.new()
	var token := cache.epoch()
	var candidate := Sampler.new()
	started=Time.get_ticks_usec()
	cpu=cpu_ticks()
	memory=mem_bytes()
	check(candidate.configure_cached(SEED,false,{},false,sectors[0],cache,token),"cold one")
	metrics("candidate_cold_1",started,cpu,memory,[candidate],cache)
	compare(reference_pages[0],candidate,"cold one")
	started=Time.get_ticks_usec()
	cpu=cpu_ticks()
	memory=mem_bytes()
	var warm := Sampler.new()
	check(warm.configure_cached(SEED,false,{},false,sectors[0],cache,token),"warm one")
	metrics("candidate_warm_1",started,cpu,memory,[warm],cache)
	check(warm.cache_hit,"warm one hit")
	compare(reference_pages[0],warm,"warm one")
	# Mutate a returned packed array; cached and other instance data must not change.
	var original: int = candidate.base_levels[0]
	warm.base_levels[0]=0
	check(candidate.base_levels[0]==original,"caller array isolation")
	check(warm.configure_cached(SEED,false,{"0:0":1},false,sectors[0],cache,token),"edit cache hit")
	check(warm.cache_hit and warm.base_levels[0]==original,"cache snapshot isolated")
	var edited := Baseline.new()
	edited.configure(SEED,false,{"0:0":1},false,sectors[0])
	compare(edited,warm,"cached edits")
	edited=null
	# Adjacent cold page reuses 3 exact overlapping columns of raw lattice.
	var neighbor := Sampler.new()
	check(neighbor.configure_cached(SEED,false,{},false,sectors[1],cache,token),"neighbor")
	check(neighbor.lattice_reused==3*163,"exact neighbor overlap")
	compare(reference_pages[1],neighbor,"neighbor")
	candidate=null
	warm=null
	neighbor=null
	token=cache.advance_epoch(true)
	started=Time.get_ticks_usec()
	cpu=cpu_ticks()
	memory=mem_bytes()
	var coordinator := Sampler.new()
	var cold := coordinator.prepare_batch(SEED,sectors,cache,token,3)
	metrics("candidate_cold_9_batch",started,cpu,memory,cold,cache)
	check(cold.size()==9,"cold batch count")
	if cold.size()!=9:
		quit(1)
		return
	for i: int in range(9):
		compare(reference_pages[i],cold[i],"cold batch "+str(i))
	cold.clear()
	started=Time.get_ticks_usec()
	cpu=cpu_ticks()
	memory=mem_bytes()
	var hot := coordinator.prepare_batch(SEED,sectors,cache,token,3)
	metrics("candidate_warm_9_batch",started,cpu,memory,hot,cache)
	check(hot.size()==9,"warm batch count")
	if hot.size()!=9:
		quit(1)
		return
	for i: int in range(9):
		compare(reference_pages[i],hot[i],"warm batch "+str(i))
		check(hot[i].cache_hit,"warm batch hit "+str(i))
	var stats := cache.stats()
	check(int(stats["pages"])<=Sampler.SnapshotCache.MAX_PAGES and int(stats["payload_bytes"])<=Sampler.SnapshotCache.MAX_PAYLOAD_BYTES,"bounded cache")
	hot.clear()
	# Measure lower concurrency without changing the sampler or existing checks.
	# All cases start with an empty cache; retain the same reference pages.
	for workers: int in [1,2]:
		token=cache.advance_epoch(true)
		started=Time.get_ticks_usec()
		cpu=cpu_ticks()
		memory=mem_bytes()
		var low := coordinator.prepare_batch(SEED,sectors,cache,token,workers)
		metrics("candidate_cold_9_workers_"+str(workers),started,cpu,memory,low,cache)
		check(low.size()==9,"lower concurrency batch")
		if low.size()!=9:
			quit(1)
			return
		for i: int in range(9):
			compare(reference_pages[i],low[i],"lower concurrency "+str(workers)+":"+str(i))
		low.clear()
		started=Time.get_ticks_usec()
		cpu=cpu_ticks()
		memory=mem_bytes()
		var low_hot := coordinator.prepare_batch(SEED,sectors,cache,token,workers)
		metrics("candidate_warm_9_workers_"+str(workers),started,cpu,memory,low_hot,cache)
		check(low_hot.size()==9,"lower concurrency warm batch")
		if low_hot.size()!=9:
			quit(1)
			return
		for i: int in range(9):
			compare(reference_pages[i],low_hot[i],"lower concurrency warm "+str(workers)+":"+str(i))
			check(low_hot[i].cache_hit,"lower concurrency hit")
		low_hot.clear()
	# Same sector, alternate seed; no stale hit and no neighboring seed reuse.
	var different := Sampler.new()
	check(different.configure_cached(SEED+1,false,{},false,sectors[0],cache,token),"different seed")
	check(not different.cache_hit and different.lattice_reused==0,"seed cache isolation")
	var other_ref := Baseline.new()
	other_ref.configure(SEED+1,false,{},false,sectors[0])
	compare(other_ref,different,"alternate seed")
	# Cave and legacy are separate paths; identical packed and query results.
	for legacy: bool in [false,true]:
		for cave: bool in [false,true]:
			if not legacy and not cave: continue
			var p := Sampler.new()
			var old := Baseline.new()
			var delta := {"0:0":-1}
			check(p.configure_cached(SEED,cave,delta,legacy,Vector2i(0,-1),cache,token),"mode configure")
			old.configure(SEED,cave,delta,legacy,Vector2i(0,-1))
			compare(old,p,"mode "+str(legacy)+":"+str(cave))
			check(p.configure_cached(SEED,cave,delta,legacy,Vector2i(0,-1),cache,token),"mode revisit")
			compare(old,p,"mode revisit")
			check(p.cache_hit==not legacy,"mode cache separation")
	# Eviction and epoch cancellation during a genuine worker request.
	token=cache.advance_epoch(true)
	var worker := Thread.new()
	var entered := Semaphore.new()
	var worker_page := Sampler.new()
	check(worker.start(cancel_worker.bind(worker_page,cache,token,entered))==OK,"cancel worker start")
	entered.wait()
	var next_token := cache.advance_epoch(true)
	var finished: bool = worker.wait_to_finish()
	check(not finished,"inflight old epoch discarded")
	check(int(cache.stats()["pages"])==0,"cancelled work cannot publish")
	check(not worker_page.configure_cached(SEED,false,{},false,Vector2i.ZERO,cache,token),"stale token reject")
	check(next_token!=token,"epoch monotonic")
	check(coordinator.prepare_batch(SEED,sectors,cache,token,3).is_empty(),"stale batch reject")
	print("TAMU_A2_MOBILE_PARITY ",JSON.stringify({"checked":checked,"failures":failures,"cpu_count":OS.get_processor_count(),"cache":cache.stats()}))
	quit(0 if failures==0 and checked>=40000 else 1)

func cancel_worker(page: RefCounted, cache: Sampler.SnapshotCache, token: int, entered: Semaphore) -> bool:
	entered.post()
	return page.configure_cached(SEED+2,false,{},false,Vector2i(9,9),cache,token)

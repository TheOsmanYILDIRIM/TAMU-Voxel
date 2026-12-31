extends Node3D
## One renderer coordinator for the active game window; no second save/nav store.
const S=preload("res://voxel3d/scale.gd")
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const Surface=preload("res://voxel3d/tamu3d_surface_backend.gd")
const Cave=preload("res://voxel3d/tamu3d_cave_backend.gd")
var surface: Surface
var fixed_surface_trial:=false
var fixed_saved_edits: Callable
var wanted_cache: Array[Vector2i]=[]
var wanted_anchor:=Vector2(INF,INF)
var wanted_origin:=Vector2i(2147483647,2147483647)
var wanted_radius:=-1.0
var wanted_dirty:=true
var cave_root: Node3D
var cave_group: Array=[]
var staged_root: Node3D
var staged_group: Array=[]
var staged_index:=0
var records: Dictionary={}
var visible_pages: Dictionary={}
var cave_signature: String=""
var job_signature: String=""
var worker: Thread
var worker_key:=Vector2i.ZERO
var worker_key_center:=Vector2i.ZERO
var worker_epoch: int=-1
var epoch: int=0
var revision: int=0
var seed: int
var is_cave:=false
var legacy:=false
var configured:=false
var origin:=Vector2i.ZERO
var anchor:=Vector3.ZERO
var visual_radius:=38.0
var collision_radius:=40.0
var headless:=false
var permit_worker:=false
var cache:=Source.SnapshotCache.new()
var last_frame: int=-1
var errors: Array[String]=[]
var metrics: Dictionary={"prepare_us":0,"publish_us":0,"stale":0,"cave_pump_peak_us":0,"cave_commit_peak_us":0}
var pending_surface: Dictionary={}
# Bounded per-page timing history: no additional terrain payload retention.
var surface_preparation_history: Array[Dictionary]=[]
# Renderer-only immutable borders from unedited procedural halo sources.
# Live world snapshots always override these. The authoritative A2 cache stays pinned.
const HALO_LIMIT: int=32
const HALO_BYTES: int=1280*11
var halo_borders: Dictionary={}
var halo_cache_hits: int=0
var halo_cache_misses: int=0
# Bounded low-priority pre-bake; shares the existing worker slot with rendering.
const PREBAKE_RADIUS: int=2
var prebake_center:=Vector2i(2147483647,2147483647)
var prebake_queue: Array[Vector2i]=[]
var prebake_done: int=0
var prebake_total: int=0
var prebake_generated: int=0
var prebake_radius: int=PREBAKE_RADIUS
var prebake_selected: bool=false
var prebake_worker: bool=false
var prebake_hold_until: int=0

class HaloBorder extends RefCounted:
	var raw:=PackedFloat32Array()
	var base:=PackedByteArray()
	var height:=PackedByteArray()
	var material:=PackedByteArray()
	var fluid:=PackedInt32Array()

	var depth:=1
	func _init(src: Source,width: int=1) -> void:
		depth=width
		raw.resize(1280*depth)
		base.resize(1280*depth)
		height.resize(1280*depth)
		material.resize(1280*depth)
		fluid.resize(1280*depth)
		for side: int in range(4):
			for inset: int in range(depth):
				for along: int in range(320):
					var p:=Vector2i(-160+inset if side==0 else (159-inset if side==1 else along-160),along-160 if side<2 else (-160+inset if side==2 else 159-inset))
					var i:=(side*depth+inset)*320+along
					var h:=src.height_at(p)
					raw[i]=src.raw_height_m(p)
					base[i]=src.base_height(p)
					height[i]=h
					material[i]=src.surface_type(p,base[i])
					fluid[i]=src.fluid_at(p,h)

	func index(p: Vector2i) -> int:
		if p.x< -160 or p.x>159 or p.y< -160 or p.y>159: return -1
		if p.x+160<depth: return (p.x+160)*320+p.y+160
		if 159-p.x<depth: return (depth+159-p.x)*320+p.y+160
		if p.y+160<depth: return (2*depth+p.y+160)*320+p.x+160
		if 159-p.y<depth: return (3*depth+159-p.y)*320+p.x+160
		return -1

	func raw_height_m(p: Vector2i) -> float:
		var i:=index(p)
		assert(i>=0,"halo read must stay on exact source border")
		return raw[i] if i>=0 else NAN

	func base_height(p: Vector2i) -> int:
		var i:=index(p)
		assert(i>=0,"halo base must stay on border")
		return int(base[i]) if i>=0 else 0

	func height_at(p: Vector2i) -> int:
		var i:=index(p)
		assert(i>=0,"halo height must stay on border")
		return int(height[i]) if i>=0 else 0

	func surface_type(p: Vector2i,_h: int) -> int:
		var i:=index(p)
		assert(i>=0,"halo material must stay on border")
		return int(material[i]) if i>=0 else 0

	func fluid_at(p: Vector2i,h: int) -> int:
		var i:=index(p)
		assert(i>=0 and h==int(height[i]),"halo fluid uses original height")
		return int(fluid[i]) if i>=0 else 0

func _remember_halo(key: Vector2i,border: HaloBorder) -> void:
	halo_borders.erase(key)
	halo_borders[key]=border
	while halo_borders.size()>HALO_LIMIT: halo_borders.erase(halo_borders.keys()[0])


func _ready() -> void:
	headless=DisplayServer.get_name()=="headless"
	fixed_surface_trial=bool(ProjectSettings.get_setting("tamu/fixed_surface_trial",false)) or OS.get_cmdline_user_args().has("--fixed-surface")

func configure(seed_number: int,cave_value: bool,legacy_value: bool,sector: Vector2i,reset: bool=false) -> void:
	if not headless: cache.enable_disk()
	if not reset and configured and seed==seed_number and is_cave==cave_value and legacy==legacy_value:
		origin=sector
		return
	epoch+=1
	cache.advance_epoch(true)
	prebake_center=Vector2i(2147483647,2147483647)
	prebake_selected=false
	prebake_radius=PREBAKE_RADIUS
	prebake_queue.clear()
	prebake_done=0
	prebake_total=0
	prebake_generated=0
	records.clear()
	visible_pages.clear()
	wanted_dirty=true
	pending_surface.clear()
	surface_preparation_history.clear()
	halo_borders.clear()
	halo_cache_hits=0
	halo_cache_misses=0
	cave_signature=""
	job_signature=""
	_clear_cave()
	if is_instance_valid(surface):
		surface.dispose()
		remove_child(surface)
		surface.queue_free()
		surface=null
	seed=seed_number
	is_cave=cave_value
	legacy=legacy_value
	origin=sector
	configured=true
	if not is_cave and not headless:
		surface=Surface.new()
		surface.origin_sector=origin
		surface.integration_origin_locked=true
		surface.legacy_palette=legacy
		surface.restrict_pages=true
		surface.native_collision_enabled=false
		surface.fixed_trial=fixed_surface_trial and not legacy
		if surface.fixed_trial: surface.fixed_border_edits=Callable(self,"_fixed_border_edits")
		add_child(surface)
		if not surface.fixed_trial: surface.terrain.get("collision").set("layer",0)

func _fixed_border_edits(k: Vector2i) -> Dictionary:
	var ref: WeakRef=records.get(k)
	if ref!=null:
		var world: Node3D=ref.get_ref()
		if is_instance_valid(world): return world.get("heights")
	if fixed_saved_edits.is_valid(): return fixed_saved_edits.call(k)
	return {}

func register_page(world: Node3D) -> void:
	var k: Vector2i=world.get("sector")
	records[k]=weakref(world)
	visible_pages[k]=true
	wanted_dirty=true
	if is_instance_valid(surface):
		surface.allowed_pages[k]=true
		surface._sync_view()

func unregister_page(world: Node3D) -> void:
	var k: Vector2i=world.get("sector")
	if records.has(k) and records[k].get_ref()==world:
		records.erase(k)
		visible_pages.erase(k)
		wanted_dirty=true
		pending_surface.erase(k)
		if is_instance_valid(surface):
			surface.allowed_pages.erase(k)
			surface._sync_view()
			surface.pages.erase(k)
			surface.warm.erase(k)
			if surface.fixed_trial: surface._fixed_changed(k)

func set_page_visible(k: Vector2i,on: bool) -> void:
	if visible_pages.has(k)==on: return
	wanted_dirty=true
	if on: visible_pages[k]=true
	else: visible_pages.erase(k)
	if is_instance_valid(surface):
		if on: surface.allowed_pages[k]=true
		else: surface.allowed_pages.erase(k)
		surface._sync_view()
	if not on:
		for node: Cave in cave_group:
			if node.page==k:
				node.parked=true
				node.set_view(node.anchor,node.visual_radius,node.collision_radius)

func worker_busy() -> bool:
	# Existing gameplay stream requests take precedence over speculative bake.
	# Only this worker owns the cache epoch at this point; never cancel live
	# surface/cave workers. Keep the interrupted sector queued for a later idle.
	if worker!=null and prebake_worker:
		if worker.is_alive() and Time.get_ticks_msec()>=prebake_hold_until:
			cache.advance_epoch(false)
		prebake_hold_until=Time.get_ticks_msec()+500
	return worker!=null

func _snapshot(k: Vector2i) -> Source:
	var ref: WeakRef=records.get(k)
	if ref==null: return null
	var world: Node3D=ref.get_ref()
	if not is_instance_valid(world): return null
	var src: Source=world.get("generator")
	var out:=Source.new()
	out.cave=src.cave
	out.legacy=src.legacy
	out.voxel_origin=src.voxel_origin
	out.edits=world.get("heights").duplicate(true)
	out.base_levels=src.base_levels
	out.land_types=src.land_types
	out.rock_types=src.rock_types
	out.roof_levels=src.roof_levels
	out.fluid_levels=src.fluid_levels
	out.raw_levels_m=src.raw_levels_m
	out.raw_fluids_m=src.raw_fluids_m
	return out

func set_frame(sector: Vector2i,local_anchor: Vector3,visual_m: float,collision_m: float,camera: Camera3D,can_start: bool) -> void:
	origin=sector
	anchor=local_anchor+Vector3(sector.x*64.0,0,sector.y*64.0)
	visual_radius=visual_m
	collision_radius=collision_m
	permit_worker=can_start
	if headless or not configured: return
	if visual_radius>Surface.MAX_VISUAL_RADIUS and not is_cave:
		if not errors.has("surface radius exceeds 120m"): errors.append("surface radius exceeds 120m")
	if is_instance_valid(surface):
		if is_instance_valid(camera) and surface.assigned_camera!=camera: surface.set_camera(camera)
		if surface.origin_sector!=origin: surface.set_game_origin(origin)
		surface.set_view(anchor,visual_radius,collision_radius)
	var offset:=Vector3(origin.x*64.0,0,origin.y*64.0)
	if is_instance_valid(cave_root): cave_root.position=-offset
	if is_instance_valid(staged_root): staged_root.position=-offset
	for node: Cave in cave_group:
		node.parked=not visible_pages.has(node.page)
		node.set_view(anchor-Vector3(node.page.x*64.0,0,node.page.y*64.0),visual_radius,collision_radius)

func _surface_job(facts: Dictionary,k: Vector2i,seed_number: int,is_legacy: bool,token: int,cache_token: int,borders: Dictionary,with_fixed: bool=false) -> Dictionary:
	var began:=Time.get_ticks_usec()
	var halo_samples: Array[Dictionary]=[]
	var new_borders: Dictionary={}
	var hits: Array[Vector2i]=[]
	if not is_legacy:
		var needed: Array[Vector2i]=[]
		var dirs: Array[Vector2i]=[Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(-1,-1)]
		if with_fixed: dirs.append_array([Vector2i.ONE,Vector2i(-1,1),Vector2i(1,-1)])
		for d: Vector2i in dirs:
			if facts.has(k+d): continue
			if d!=Vector2i.ZERO and borders.has(k+d):
				facts[k+d]=borders[k+d]
				hits.append(k+d)
			else: needed.append(k+d)
		if not needed.is_empty():
			var coordinator:=Source.new()
			var batch:=coordinator.prepare_batch(seed_number,needed,cache,cache_token,1)
			if batch.size()!=needed.size(): return {}
			for i: int in range(needed.size()):
				var src: Source=batch[i]
				facts[needed[i]]=src
				new_borders[needed[i]]=HaloBorder.new(src,4 if with_fixed else 1)
				halo_samples.append({"key":str(needed[i]),"cached":src.cache_hit,"generation_ms":src.generation_ms,"lattice_reused":src.lattice_reused})
	var built_at:=Time.get_ticks_usec()
	var page:=Surface.prepare_page(facts,facts[k].edits,"surface",k,token,with_fixed)
	var finished:=Time.get_ticks_usec()
	return {"page":page,"us":finished-began,"token":token,"key":k,"new_borders":new_borders,"halo_hits":hits,"timing":{"key":str(k),"halo_us":built_at-began,"build_us":finished-built_at,"halo_samples":halo_samples}}

func _cave_job(facts: Dictionary,signature: String,token: int) -> Dictionary:
	var began:=Time.get_ticks_usec()
	var data: Array=[]
	for k: Vector2i in facts:
		var neighbors: Dictionary={}
		if not facts[k].legacy:
			for d: Vector2i in Cave.DIRECTIONS:
				if facts.has(k+d): neighbors[k+d]=facts[k+d]
		var page:=Cave.prepare_page(facts[k],facts[k].edits,"cave",k,token,neighbors)
		if page.is_empty(): return {}
		data.append(page)
	return {"cave":data,"signature":signature,"token":token,"us":Time.get_ticks_usec()-began}

func _wanted() -> Array[Vector2i]:
	var xz:=Vector2(anchor.x,anchor.z)
	if not wanted_dirty and xz==wanted_anchor and origin==wanted_origin and visual_radius==wanted_radius: return wanted_cache
	wanted_dirty=false
	wanted_anchor=xz
	wanted_origin=origin
	wanted_radius=visual_radius
	var out: Array[Vector2i]=[]
	for k: Vector2i in visible_pages:
		if not records.has(k): continue
		var d: Vector2=(Vector2(k)*64.0-Vector2(anchor.x,anchor.z)).abs()-Vector2.ONE*32.0
		if k==origin or maxf(d.x,d.y)<=visual_radius: out.append(k)
	out.sort_custom(func(a: Vector2i,b: Vector2i)->bool:
		return Vector2(a-origin).length_squared()<Vector2(b-origin).length_squared())
	wanted_cache=out
	return out

func _signature(wanted: Array[Vector2i]) -> String:
	var keys:=wanted.duplicate()
	keys.sort()
	return str(keys)

func _process(_delta: float) -> void:
	if headless or not configured: return
	var frame:=Engine.get_process_frames()
	if frame==last_frame: return
	last_frame=frame
	var wanted:=_wanted()
	if worker!=null and not worker.is_alive():
		var result: Variant=worker.wait_to_finish()
		worker=null
		var was_prebake:=prebake_worker
		prebake_worker=false
		if not result is Dictionary or result.is_empty() or int(result.token)!=epoch:
			metrics.stale+=1
			if was_prebake and prebake_center==worker_key_center and not prebake_queue.has(worker_key): prebake_queue.push_front(worker_key)
		elif result.has("prebake"):
			if result.center==prebake_center:
				prebake_done+=1
				prebake_generated+=int(result.generated)
		elif result.has("page") and not is_cave and visible_pages.has(result.key):
			metrics.prepare_us=int(result.us)
			for k: Vector2i in result.halo_hits:
				if halo_borders.has(k): _remember_halo(k,halo_borders[k])
				halo_cache_hits+=1
			for k: Vector2i in result.new_borders:
				_remember_halo(k,result.new_borders[k])
				halo_cache_misses+=1
			surface_preparation_history.append(result.timing)
			if surface_preparation_history.size()>25: surface_preparation_history.pop_front()
			var page: Dictionary=result.page
			if not page.is_empty():
				page.epoch=surface.epoch
				pending_surface[result.key]=page
			else: errors.append("surface prepare empty "+str(result.key))
		elif result.has("cave") and is_cave and result.signature==_signature(wanted):
			metrics.prepare_us=int(result.us)
			_begin_cave(result.cave,result.signature)
		else: metrics.stale+=1
	if is_instance_valid(surface):
		for k: Vector2i in pending_surface.keys():
			if not wanted.has(k):
				pending_surface.erase(k)
				continue
			if surface.publish_page(pending_surface[k]): pending_surface.erase(k)
			break
	if is_cave and is_instance_valid(staged_root):
		if staged_index<staged_group.size():
			var node: Cave=staged_group[staged_index]
			var start:=Time.get_ticks_usec()
			if node.pump_publish(epoch,1,2000): staged_index+=1
			metrics.cave_pump_peak_us=maxi(int(metrics.cave_pump_peak_us),Time.get_ticks_usec()-start)
		if staged_index==staged_group.size():
			if job_signature==_signature(wanted): _commit_cave()
			else: _discard_staged()
		return
	if worker!=null or not permit_worker: return
	if wanted.is_empty():
		if prebake_selected: _pump_prebake()
		return
	if is_cave:
		var signature:=_signature(wanted)
		if signature==cave_signature:
			_pump_prebake()
			return
		var facts: Dictionary={}
		for k: Vector2i in wanted:
			var snapshot:=_snapshot(k)
			if snapshot==null: return
			facts[k]=snapshot
		worker=Thread.new()
		if worker.start(_cave_job.bind(facts,signature,epoch),Thread.PRIORITY_LOW)!=OK: worker=null
	else:
		if not is_instance_valid(surface): return
		for k: Vector2i in wanted:
			if surface.pages.has(k) or pending_surface.has(k) or surface.queue.any(func(p: Dictionary)->bool: return p.sector==k): continue
			var facts: Dictionary={}
			var dirs: Array[Vector2i]=[Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(-1,-1)]
			if surface.fixed_trial: dirs.append_array([Vector2i.ONE,Vector2i(-1,1),Vector2i(1,-1)])
			for d: Vector2i in dirs:
				var snapshot:=_snapshot(k+d)
				if snapshot!=null: facts[k+d]=snapshot
			if not facts.has(k): continue
			worker=Thread.new()
			if worker.start(_surface_job.bind(facts,k,seed,legacy,epoch,cache.epoch(),halo_borders.duplicate(),surface.fixed_trial),Thread.PRIORITY_LOW)!=OK: worker=null
			return
		_pump_prebake()

# Explicit finite selection around the current sector; no global world bake.
# A moving camera reprioritizes the region. Already written immutable facts
# remain reusable; stale results never attach to gameplay.
# Optional explicit finite region selection before spawning. The caller owns
# loading UI and may poll statistics().prebake; never wait_to_finish in a frame.
# Set permit_worker via set_frame (or loading coordinator) to start work.
func request_prebake(center: Vector2i,radius: int=2) -> bool:
	if not configured or cache.disk==null or not S.valid_sector(center) or radius<0 or radius>PREBAKE_RADIUS: return false
	prebake_selected=true
	_reset_prebake(center,radius)
	return true

func _reset_prebake(center: Vector2i,radius: int) -> void:
	prebake_center=center
	prebake_radius=radius
	prebake_queue.clear()
	prebake_done=0
	prebake_generated=0
	for z: int in range(-radius,radius+1):
		for x: int in range(-radius,radius+1):
			var k:=center+Vector2i(x,z)
			if S.valid_sector(k) and (not legacy or k==Vector2i.ZERO): prebake_queue.append(k)
	prebake_queue.sort_custom(func(a: Vector2i,b: Vector2i)->bool: return (a-center).length_squared()<(b-center).length_squared())
	prebake_total=prebake_queue.size()

func _pump_prebake() -> void:
	if cache.disk==null or worker!=null or not permit_worker or Time.get_ticks_msec()<prebake_hold_until: return
	if prebake_selected and prebake_done==prebake_total and prebake_total>0 and not records.is_empty() and prebake_center!=origin:
		prebake_selected=false
	if not prebake_selected and prebake_center!=origin:
		_reset_prebake(origin,PREBAKE_RADIUS)
	if prebake_queue.is_empty(): return
	var k: Vector2i=prebake_queue.pop_front()
	worker=Thread.new()
	worker_key=k
	worker_key_center=prebake_center
	prebake_worker=true
	if worker.start(_prebake_job.bind(seed,is_cave,legacy,k,prebake_center,epoch,cache.epoch()),Thread.PRIORITY_LOW)!=OK:
		worker=null
		prebake_worker=false
		prebake_queue.push_front(k)

func _prebake_job(seed_number: int,cave_value: bool,legacy_value: bool,k: Vector2i,center: Vector2i,token: int,cache_token: int) -> Dictionary:
	var src:=Source.new()
	if not src.configure_cached(seed_number,cave_value,{},legacy_value,k,cache,cache_token): return {}
	return {"prebake":true,"token":token,"center":center,"generated":not src.cache_hit}

func _begin_cave(data: Array,signature: String) -> void:
	_discard_staged()
	staged_root=Node3D.new()
	staged_root.position=-Vector3(origin.x*64.0,0,origin.y*64.0)
	add_child(staged_root)
	staged_index=0
	job_signature=signature
	for row: Dictionary in data:
		var node:=Cave.new()
		node.position=Vector3(row.page.x*64.0,0,row.page.y*64.0)
		staged_root.add_child(node)
		if not node.publish_page(row,epoch):
			errors.append("cave stage rejected")
			_discard_staged()
			return
		node.set_view(anchor-node.position,visual_radius,collision_radius)
		staged_group.append(node)

func _commit_cave() -> void:
	var start:=Time.get_ticks_usec()
	if not Cave.valid_group(staged_group,epoch,true):
		errors.append("cave group rejected")
		_discard_staged()
		return
	if not cave_group.is_empty():
		var old: Cave=cave_group[0]
		if not Cave.park_group(cave_group,old.epoch,true):
			errors.append("cave old group park rejected")
			_discard_staged()
			return
	if not Cave.commit_group(staged_group,epoch):
		errors.append("cave commit rejected")
		if not cave_group.is_empty(): Cave.park_group(cave_group,cave_group[0].epoch,false)
		_discard_staged()
		return
	if is_instance_valid(cave_root): cave_root.queue_free()
	cave_root=staged_root
	cave_group=staged_group
	cave_signature=job_signature
	staged_root=null
	staged_group=[]
	staged_index=0
	metrics.cave_commit_peak_us=maxi(int(metrics.cave_commit_peak_us),Time.get_ticks_usec()-start)

func _discard_staged() -> void:
	if is_instance_valid(staged_root):
		for node: Cave in staged_group: node.cancel_publish(epoch+1)
		staged_root.queue_free()
	staged_root=null
	staged_group=[]
	staged_index=0

func _clear_cave() -> void:
	_discard_staged()
	if is_instance_valid(cave_root):
		if not cave_group.is_empty(): Cave.park_group(cave_group,cave_group[0].epoch,true)
		cave_root.queue_free()
	cave_root=null
	cave_group=[]

func page_ready(k: Vector2i,bounds: AABB,needs_collision: bool) -> bool:
	if not visible_pages.has(k) or not records.has(k): return false
	if headless: return records[k].get_ref()!=null # facts-only mode, no renderer/collider claim
	if is_cave:
		for node: Cave in cave_group:
			if node.page==k: return node.is_ready(bounds,needs_collision)
		return false
	if not is_instance_valid(surface) or visual_radius>Surface.MAX_VISUAL_RADIUS: return false
	# Exact gameplay queries use the same facts, no need to wait for smooth physics.
	var global_bounds:=AABB(bounds.position+Vector3(k.x*64.0,0,k.y*64.0),bounds.size)
	if legacy:
		var p:=Vector2(bounds.position.x,bounds.position.z)
		return surface.active.has(k) and Rect2(-Vector2.ONE*32.0,Vector2.ONE*64.0).encloses(Rect2(p,Vector2(bounds.size.x,bounds.size.z))) and Engine.get_physics_frames()>=surface.ready_after_frame
	return surface.is_ready(global_bounds,false)

func render_height(global_m: Vector3) -> float:
	return surface.visual_height(global_m) if is_instance_valid(surface) else NAN

func apply_patch(nav: Vector2i,delta: int) -> bool:
	if is_cave: return false
	if headless: return true
	if not is_instance_valid(surface): return false
	revision+=1
	return surface.apply_patch(nav,delta,revision)

func _gameplay_height_voxel(v: Vector2i) -> float:
	var k:=Vector2i(floori(float(v.x+160)/320.0),floori(float(v.y+160)/320.0))
	if not visible_pages.has(k) or not records.has(k): return NAN
	if is_instance_valid(surface) and not surface.active.has(k): return NAN
	var page: Node3D=records[k].get_ref()
	if not is_instance_valid(page): return NAN
	return float(page.call("voxel_height",v-k*320))*0.2

func pick(query: PhysicsRayQueryParameters3D,terrain_handle: Node3D) -> Dictionary:
	var state:=get_world_3d().direct_space_state
	if is_cave or not is_instance_valid(surface): return state.intersect_ray(query)
	if (query.collision_mask&1)==0: return state.intersect_ray(query)
	var mask:=query.collision_mask
	query.collision_mask=mask&~1
	var object_hit:=state.intersect_ray(query) if query.collision_mask!=0 else {}
	query.collision_mask=mask
	var offset:=Vector3(origin.x*64.0,0,origin.y*64.0)
	var a:=query.from+offset
	var b:=query.to+offset
	# Clip a camera ray to loaded domain? The DDA fails closed if absent facts.
	var exact:=surface.gameplay_ray(a,b,_gameplay_height_voxel)
	if exact.status=="hit":
		var position: Vector3=exact.position-offset
		if not object_hit.is_empty() and query.from.distance_squared_to(object_hit.position)<query.from.distance_squared_to(position): return object_hit
		return {"position":position,"normal":exact.normal,"collider":terrain_handle}
	if exact.status=="clear": return object_hit
	# Object hit only if it precedes the first unknown interval.
	if not object_hit.is_empty() and exact.has("t") and query.from.distance_to(object_hit.position)<query.from.distance_to(query.to)*float(exact.t): return object_hit
	return {"unready":true,"collider":terrain_handle}

func water_stats(k: Vector2i) -> Dictionary:
	if is_instance_valid(surface) and surface.pages.has(k):
		var data: Dictionary=surface.pages[k].water
		return {"wet":data.wet,"quads":data.quads}
	return {}

func statistics() -> Dictionary:
	var result:=metrics.duplicate()
	result["epoch"]=epoch
	result["registered"]=records.size()
	result["visible"]=visible_pages.size()
	result["errors"]=errors.duplicate()
	result["surface"]=surface.statistics() if is_instance_valid(surface) else {}
	result["cave_pages"]=cave_group.size()
	result["cache"]=cache.stats()
	result["surface_preparation_history"]=surface_preparation_history.duplicate(true)
	result["worker_busy"]=worker!=null
	result["halo_cache"]={"pages":halo_borders.size(),"payload_bytes":halo_borders.size()*HALO_BYTES*(4 if is_instance_valid(surface) and surface.fixed_trial else 1),"hits":halo_cache_hits,"misses":halo_cache_misses}
	result["prebake"]={"center":str(prebake_center),"done":prebake_done,"total":prebake_total,"generated":prebake_generated,"remaining":prebake_queue.size(),"selected":prebake_selected,"worker":prebake_worker}
	result["headless"]=headless
	return result

func _exit_tree() -> void:
	cache.advance_epoch(true)
	if worker!=null:
		worker.wait_to_finish()
		worker=null

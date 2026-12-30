extends Node3D
const Generator = preload("res://voxel3d/a2_terrain_sampler.gd")
const TerrainRuntime = preload("res://voxel3d/tamu3d_runtime.gd")
const TerrainPage = preload("res://voxel3d/tamu3d_page.gd")
const NavSearch = preload("res://voxel3d/nav_search.gd")
const Rules = preload("res://voxel3d/world_rules.gd")
const S = preload("res://voxel3d/scale.gd")
const Models = preload("res://voxel3d/models.gd")
const Foliage = preload("res://voxel3d/foliage_cards.gd")
const VoxelTrees = preload("res://voxel3d/voxel_trees.gd")
const VoxelRocks = preload("res://voxel3d/voxel_rocks.gd")
const Vegetation = preload("res://voxel3d/vegetation.gd")
const LIMIT := S.NAV_HALF
var generator: Generator
var terrain: TerrainPage
var terrain_runtime: TerrainRuntime
var viewer: Node3D
var collision_viewer: Node3D
var owns_terrain_runtime:=false
var nav_snapshot: Dictionary = {}
var nav_index: Dictionary = {}
var nav_index_job: NavSearch
var nav_index_attempted := -1
var nav_index_build_usec := 0
var nav_last_abstract := 0
var nav_last_first_usec := 0
var nav_last_mode := "cold"
var nav_jobs: Dictionary = {}
var nav_pending: Dictionary = {}
var nav_results: Dictionary = {}
var nav_serial := 0
var nav_last_usec := 0
var nav_last_expanded := 0
var nav_peak_submit_usec := 0
var nav_revision: int = 0
var height_cache: Dictionary = {}
var occupied: Dictionary = {}
var reserved: Dictionary = {}
# Transient mob terrain traversals; does not affect player nav snapshots.
var mob_step_reservations: Dictionary = {}
var heights: Dictionary = {}
var objects: Dictionary = {}
# Static world-object membership revision, not a second occupancy map.
var object_revision := 0
const MobConfig = preload("res://voxel3d/mob_config.gd")
var nav_peak_mob_workers := 0
var roofs: Dictionary = {}
var tree_canopies: Dictionary = {}
var pine_bark_uv_scale: float = 0.5
var objects_root: Node3D
var player_cell := Vector2i.ZERO
var cave := false
var seed_value := 20261205
var sector := Vector2i.ZERO
var sector_seed := 20261205
var neighbor: Node3D
var neighbors: Dictionary={}
var neighbor_direction := Vector2i.ZERO
var static_ready := false
# Page-local storage, simulation membership decided by the player window.
var ecology: Dictionary={}
var ecology_setup_active := false
var ecology_flat_cache: Dictionary={}
var ecology_dry_cache: Dictionary={}
var ecology_flat_facts:=PackedByteArray()
var ecology_dry_facts:=PackedByteArray()

signal ecology_slice_resume
var ecology_slice_deadline: int=0
var ecology_slice_cancelled := false

func ecology_slice_due() -> bool:
	return ecology_slice_deadline>0 and Time.get_ticks_usec()>=ecology_slice_deadline

func ecology_slice_pause() -> void:
	# Newly constructed bodies must not become pickable on an inactive page.
	set_pick_enabled(false)
	await ecology_slice_resume

func begin_ecology_setup() -> void:
	ecology_flat_cache.clear()
	ecology_dry_cache.clear()
	ecology_setup_active=true

func end_ecology_setup() -> void:
	ecology_setup_active=false
	ecology_flat_cache.clear()
	ecology_dry_cache.clear()

func ecology_fact_index(p: Vector2i) -> int:
	return (p.y+S.NAV_HALF)*S.SECTOR_WIDTH+p.x+S.NAV_HALF

func ecology_facts_valid(p: Vector2i) -> bool:
	return ecology_flat_facts.size()==S.SECTOR_WIDTH*S.SECTOR_WIDTH and ecology_dry_facts.size()==ecology_flat_facts.size() and generator!=null and not cave and not generator.legacy and heights.is_empty() and S.valid_nav(p)
var nav_peers: Array[Node]=[]
var prepared_branches: Array=[]
var pick_enabled := true
var batch_static := false
var decoration_base_count := 0
var decor_build_pending := false
var decor_build_cursor := 0
var decor_build_rng := RandomNumberGenerator.new()
var decor_build_batches: Dictionary={}
var decor_build_keys: Array=[]
var decor_publish_cursor := 0
var decor_build_changed := Vector2i(999,999)
var decor_build_extent := 0
var water: MeshInstance3D
var grass_material: ShaderMaterial
static var terrain_noise_trial := false
static var terrain_noise_texture: Texture2D
static var terrain_noise_shader: Shader
var tree_batch_root: Node3D
var tree_batches: Dictionary = {}
var tree_batch_membership: Dictionary = {}
var tree_batch_transform_writes := 0
var tree_batch_custom_writes := 0
var tree_batch_group_creates := 0
var tree_batch_group_syncs := 0
# Candidate remains off outside explicit A/B tests until rendered parity is accepted.
var tree_gpu_shadow := false
var tree_impostor_count := 0
var tree_impostor_total := 0
var tree_light_basis := Basis.IDENTITY
var tree_light_initialized := false
const TREE_BATCH_METRES := 16.0
var decor_root: Node3D
var vegetation: Vegetation
var decoration_count: int = 0

func setup(seed_number: int, is_cave: bool, delta: Dictionary, legacy: bool = false, page: Vector2i=Vector2i.ZERO, prepared: Dictionary={}, preview_only: bool=false, shared_runtime: TerrainRuntime=null) -> void:
	seed_value = seed_number
	sector=page
	pick_enabled=not preview_only
	sector_seed=S.sector_seed(seed_number,page)
	cave = is_cave
	heights = delta.duplicate(true)
	if prepared.has("ecology_facts"):
		ecology_flat_facts=prepared["ecology_facts"]["flat"]
		ecology_dry_facts=prepared["ecology_facts"]["dry"]
	if prepared.has("generator"): generator=prepared["generator"]
	else:
		generator = Generator.new()
		var source_cache: Generator.SnapshotCache=shared_runtime.cache if shared_runtime!=null else Generator.SnapshotCache.new()
		if not generator.configure_cached(seed_number,cave,heights,legacy,page,source_cache,source_cache.epoch()):
			push_error("TAMU3D initial facts cancelled")
			return
	# Build the same immutable facts for the initial local page as for workers.
	if not cave and not generator.legacy and heights.is_empty() and ecology_flat_facts.is_empty():
		var facts:=prepare_ecology_facts(generator)
		ecology_flat_facts=facts["flat"]
		ecology_dry_facts=facts["dry"]
	# All terrain blocks are opaque cubes. Store the stable material ID in COLOR,
	# so the native C++ mesher can merge equal coplanar faces and build colliders.
	grass_material = ShaderMaterial.new()
	grass_material.shader = preload("res://voxel3d/terrain.gdshader")
	grass_material.set_shader_parameter("grass_detail",preload("res://voxel3d/grass_detail.png"))
	grass_material.set_shader_parameter("grass_detail_strength",1.0)
	grass_material.set_shader_parameter("grass_tile_metres",2.0)
	grass_material.set_shader_parameter("rock_detail",preload("res://voxel3d/rock_detail.png"))
	grass_material.set_shader_parameter("soil_detail",preload("res://voxel3d/soil_detail.png"))
	grass_material.set_shader_parameter("sand_detail",preload("res://voxel3d/sand_detail.png"))
	grass_material.set_shader_parameter("mud_detail",preload("res://voxel3d/mud_detail.png"))
	grass_material.set_shader_parameter("gravel_detail",preload("res://voxel3d/gravel_detail.png"))
	grass_material.set_shader_parameter("moss_detail",preload("res://voxel3d/moss_detail.png"))
	grass_material.set_shader_parameter("ore_mask",preload("res://voxel3d/ore_mask.png"))
	grass_material.set_shader_parameter("snow_detail",preload("res://voxel3d/snow_detail.png"))
	grass_material.set_shader_parameter("ice_detail",preload("res://voxel3d/ice_detail.png"))
	grass_material.set_shader_parameter("terrain_v4",not legacy)
	grass_material.set_shader_parameter("diagnostic_simple",false)
	apply_terrain_noise_trial()
	terrain_runtime=shared_runtime
	if terrain_runtime==null:
		terrain_runtime=TerrainRuntime.new()
		owns_terrain_runtime=true
		add_child(terrain_runtime)
		terrain_runtime.configure(seed_value,cave,generator.legacy,sector)
	terrain=TerrainPage.new()
	terrain.runtime=terrain_runtime
	terrain.page=sector
	add_child(terrain)
	terrain_runtime.register_page(self)
	if not preview_only: enable_viewer()
	objects_root = Node3D.new()
	add_child(objects_root)
	# Water is owned exclusively by the surface/cave backend.
	if prepared.has("water"):
		wet_columns=int(prepared.water.wet)
		water_quads=int(prepared.water.quads)
	elif not cave or not legacy:
		var water_facts:=water_data(generator,heights)
		wet_columns=int(water_facts.wet)
		water_quads=int(water_facts.quads)

func enable_viewer() -> void:
	if is_instance_valid(viewer): return
	viewer=Node3D.new()
	add_child(viewer)
	viewer.position=Vector3(0,2,0)

func disable_viewer() -> void:
	if is_instance_valid(viewer): viewer.free()
	viewer=null
	collision_viewer=null

func set_terrain_anchor(at: Vector3) -> void:
	if is_instance_valid(viewer): viewer.position=at
	if owns_terrain_runtime: terrain_runtime.set_frame(sector,at,38.0,40.0,null,true)

func terrain_ready(bounds_m: AABB,needs_collision: bool=true) -> bool:
	return is_instance_valid(terrain_runtime) and terrain_runtime.page_ready(sector,bounds_m,needs_collision)

func terrain_visibility(enabled: bool) -> void:
	if is_instance_valid(terrain_runtime): terrain_runtime.set_page_visible(sector,enabled)

func render_support_y(p: Vector3) -> float:
	if is_instance_valid(terrain_runtime) and not cave:
		var h:=terrain_runtime.render_height(p+Vector3(sector.x*64.0,0,sector.y*64.0))
		if is_finite(h): return h
	return surface_y_at(p)

func _process(_dt: float) -> void:
	if owns_terrain_runtime and is_instance_valid(viewer):
		terrain_runtime.set_frame(sector,viewer.position,38.0,40.0,get_viewport().get_camera_3d(),true)

func set_pick_enabled(enabled: bool) -> void:
	pick_enabled=enabled
	for body: Variant in objects.values():
		if is_instance_valid(body) and body is CollisionObject3D: body.collision_layer=2 if enabled else 0

# Worker prepares immutable generator arrays and water mesh inputs, no Nodes.
static func prepare_sector(seed_number: int,is_cave: bool,delta: Dictionary,page: Vector2i,source_cache: Generator.SnapshotCache=null,token: int=-1) -> Dictionary:
	var gen := Generator.new()
	if source_cache==null:
		source_cache=Generator.SnapshotCache.new()
		token=source_cache.epoch()
	if not gen.configure_cached(seed_number,is_cave,delta,false,page,source_cache,token): return {}
	var result: Dictionary={"generator":gen,"water":water_data(gen,delta)}
	if not is_cave and delta.is_empty():
		result["ecology_facts"]=prepare_ecology_facts(gen)
	return result

# Pure worker data: no scene objects or player state. Each aligned nav cell
# consists of 4x4 local voxel columns. Edits use the live predicate instead.
static func prepare_ecology_facts(gen: Generator) -> Dictionary:
	var flat:=PackedByteArray(); var dry_flags:=PackedByteArray()
	flat.resize(S.SECTOR_WIDTH*S.SECTOR_WIDTH); dry_flags.resize(flat.size())
	var limit:=gen.height_limit()
	var base:=gen.base_levels
	for z: int in range(S.SECTOR_WIDTH):
		for x: int in range(S.SECTOR_WIDTH):
			var i:=z*S.SECTOR_WIDTH+x
			var v:=Vector2i(x*S.NAV_VOXELS,z*S.NAV_VOXELS)
			var sample:=v+Vector2i(S.NAV_VOXELS/2,S.NAV_VOXELS/2)
			var h:=clampi(int(base[sample.y*S.SECTOR_VOXELS+sample.x]),1,limit)
			var ok:=true
			for dz: int in range(S.NAV_VOXELS):
				for dx: int in range(S.NAV_VOXELS):
					if clampi(int(base[(v.y+dz)*S.SECTOR_VOXELS+v.x+dx]),1,limit)!=h:
						ok=false; break
				if not ok: break
			flat[i]=int(ok)
			dry_flags[i]=int(gen.fluid_at(sample-Vector2i(S.VOXEL_HALF,S.VOXEL_HALF),h)==Rules.NO_FLUID)
	return {"flat":flat,"dry":dry_flags}

var wet_columns: int = 0
var water_quads: int = 0

func fluid_level(p: Vector2i) -> int:
	if not S.valid_voxel(p):
		var direction := Vector2i(floori(float(p.x+S.VOXEL_HALF)/S.SECTOR_VOXELS),floori(float(p.y+S.VOXEL_HALF)/S.SECTOR_VOXELS))
		var target: Node3D=neighbors.get(direction)
		if is_instance_valid(target): return int(target.fluid_level(p-direction*S.SECTOR_VOXELS))
	return generator.fluid_at(p,voxel_height(p))

# Actual rendered water plane; lava/dry columns never qualify.
# Conservative whole-body footprint for the approved swimming poses.
func swim_profile(pos: Vector3) -> Vector2:
	var center_level := fluid_level(S.voxel_at(pos))
	if center_level==Rules.NO_FLUID or center_level<0: return Vector2(-INF,0.0)
	var surface := float(center_level)*S.VOXEL_M+0.025
	var depth := surface-surface_y_at(pos)
	if depth<0.63: return Vector2(surface,0.0)
	for dx: float in [-1.0,-0.5,0.0,0.5,1.0]:
		for dz: float in [-1.0,-0.5,0.0,0.5,1.0]:
			if dx*dx+dz*dz>1.01 or (dx==0.0 and dz==0.0): continue
			var sample := pos+Vector3(dx,0,dz)
			if fluid_level(S.voxel_at(sample))!=center_level: return Vector2(surface,0.0)
			depth=minf(depth,surface-surface_y_at(sample))
	return Vector2(surface,maxf(0.0,depth))

func wet_voxel(p: Vector2i) -> bool:
	return fluid_level(p)!=Rules.NO_FLUID

func lava_voxel(p: Vector2i) -> bool:
	var level := fluid_level(p)
	return level!=Rules.NO_FLUID and level<0

func river_style(p: Vector2i) -> Color:
	var level := fluid_level(p)
	var depth := clampf(float(absi(level)-voxel_height(p)+1)/4.0,0.0,1.0)
	var edge := false
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if fluid_level(p+d)!=level: edge=true
	return Color(depth,1.0 if edge else 0.0,1.0 if level<0 else 0.0)

static func sample_height(gen: Generator,delta: Dictionary,p: Vector2i) -> int:
	return clampi(gen.base_height(p)+int(delta.get(S.key(S.nav_from_voxel(p)),0)),1,gen.height_limit())

static func sample_fluid(gen: Generator,delta: Dictionary,p: Vector2i) -> int:
	return gen.fluid_at(p,sample_height(gen,delta,p))

static func sample_river_style(gen: Generator,delta: Dictionary,p: Vector2i) -> Color:
	var level := sample_fluid(gen,delta,p)
	var depth := clampf(float(absi(level)-sample_height(gen,delta,p)+1)/4.0,0.0,1.0)
	var edge := false
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if sample_fluid(gen,delta,p+d)!=level: edge=true
	return Color(depth,1.0 if edge else 0.0,1.0 if level<0 else 0.0)

# Immutable native columns are already generated; compute fluid and exact
# shoreline color once per column. Edited and legacy pages retain the oracle.
static func water_data(gen: Generator,delta: Dictionary) -> Dictionary:
	if gen.legacy or not delta.is_empty(): return water_data_reference(gen,delta)
	var side := S.SECTOR_VOXELS
	var stride := side+2
	var levels := PackedInt32Array()
	levels.resize(stride*stride); levels.fill(Rules.NO_FLUID)
	var depths := PackedByteArray()
	depths.resize(side*side)
	var base := gen.base_levels
	var fluid := gen.fluid_levels
	var land := gen.land_types
	var limit := gen.height_limit()
	var surface := not gen.cave
	for z: int in range(side):
		var row := z*side
		var padded := (z+1)*stride+1
		for x: int in range(side):
			var i := row+x
			var h := clampi(int(base[i]),1,limit)
			var level := int(fluid[i])
			if surface and level==Rules.NO_FLUID and h<Rules.SEA and int(land[i])!=23: level=Rules.SEA
			if level==Rules.NO_FLUID or absi(level)<=h: continue
			levels[padded+x]=level
			depths[i]=clampi(absi(level)-h+1,0,4)
	var styles := PackedByteArray()
	styles.resize(side*side)
	for z: int in range(side):
		var row := z*side
		var padded := (z+1)*stride+1
		for x: int in range(side):
			var i := padded+x
			var level := levels[i]
			if level==Rules.NO_FLUID: continue
			var edge := levels[i-1]!=level or levels[i+1]!=level or levels[i-stride]!=level or levels[i+stride]!=level
			styles[row+x]=depths[row+x]+(8 if edge else 0)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var wet := 0
	var quads := 0
	for z: int in range(side):
		var row := z*side
		var padded := (z+1)*stride+1
		var x := 0
		while x<side:
			var level := levels[padded+x]
			if level==Rules.NO_FLUID:
				x+=1
				continue
			var first := x
			var code := int(styles[row+x])
			x+=1
			while x<side and levels[padded+x]==level and int(styles[row+x])==code: x+=1
			var style := Color(float(code&7)/4.0,1.0 if (code&8)!=0 else 0.0,1.0 if level<0 else 0.0)
			var y := float(absi(level))*S.VOXEL_M+0.025
			var z0 := z-S.VOXEL_HALF
			var x0 := first-S.VOXEL_HALF
			var x1 := x-S.VOXEL_HALF
			var a := Vector3(x0*S.VOXEL_M,y,z0*S.VOXEL_M)
			var b := Vector3(x1*S.VOXEL_M,y,z0*S.VOXEL_M)
			var c := Vector3(x1*S.VOXEL_M,y,(z0+1)*S.VOXEL_M)
			var d := Vector3(x0*S.VOXEL_M,y,(z0+1)*S.VOXEL_M)
			for point: Vector3 in [a,b,c,a,c,d]:
				vertices.append(point); colors.append(style); normals.append(Vector3.UP)
			wet+=x-first
			quads+=1
	return {"vertices":vertices,"colors":colors,"normals":normals,"wet":wet,"quads":quads}

static func water_data_reference(gen: Generator,delta: Dictionary) -> Dictionary:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var wet := 0
	var quads := 0
	for z: int in range(-S.VOXEL_HALF,S.VOXEL_HALF):
		var x := -S.VOXEL_HALF
		while x<S.VOXEL_HALF:
			var p := Vector2i(x,z)
			var level := sample_fluid(gen,delta,p)
			if level==Rules.NO_FLUID:
				x+=1
				continue
			var first := x
			var style := sample_river_style(gen,delta,p)
			x+=1
			while x<S.VOXEL_HALF and sample_fluid(gen,delta,Vector2i(x,z))==level and sample_river_style(gen,delta,Vector2i(x,z))==style: x+=1
			var y := float(absi(level))*S.VOXEL_M+0.025
			var a := Vector3(first*S.VOXEL_M,y,z*S.VOXEL_M)
			var b := Vector3(x*S.VOXEL_M,y,z*S.VOXEL_M)
			var c := Vector3(x*S.VOXEL_M,y,(z+1)*S.VOXEL_M)
			var d := Vector3(first*S.VOXEL_M,y,(z+1)*S.VOXEL_M)
			for point: Vector3 in [a,b,c,a,c,d]:
				vertices.append(point); colors.append(style); normals.append(Vector3.UP)
			wet+=x-first
			quads+=1
	return {"vertices":vertices,"colors":colors,"normals":normals,"wet":wet,"quads":quads}

func apply_water_data(data: Dictionary) -> void:
	wet_columns=int(data["wet"]); water_quads=int(data["quads"])
	if not is_instance_valid(water): return
	if water_quads==0:
		water.mesh=null
		return
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=data["vertices"]
	arrays[Mesh.ARRAY_COLOR]=data["colors"]
	arrays[Mesh.ARRAY_NORMAL]=data["normals"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	water.mesh=mesh

func rebuild_water() -> void:
	if is_instance_valid(water): apply_water_data(water_data(generator,heights))

func base_height_at(p: Vector2i) -> int:
	return generator.base_height(S.nav_sample(p))

func voxel_height(p: Vector2i) -> int:
	if not S.valid_voxel(p) and not generator.legacy:
		var direction := Vector2i(floori(float(p.x+S.VOXEL_HALF)/S.SECTOR_VOXELS),floori(float(p.y+S.VOXEL_HALF)/S.SECTOR_VOXELS))
		var target: Node3D=neighbors.get(direction)
		if is_instance_valid(target): return int(target.voxel_height(p-direction*S.SECTOR_VOXELS))
		p=Vector2i(clampi(p.x,-S.VOXEL_HALF,S.VOXEL_HALF-1),clampi(p.y,-S.VOXEL_HALF,S.VOXEL_HALF-1))
	if not generator.legacy and heights.is_empty() and S.valid_voxel(p):
		return clampi(int(generator.base_levels[generator.index_of(p)]),1,generator.height_limit())
	return sample_height(generator,heights,p)

func height_at(p: Vector2i) -> int:
	if not height_cache.has(p):
		height_cache[p] = voxel_height(S.nav_sample(p))
	return int(height_cache[p])

func inside(p: Vector2i) -> bool:
	if not S.valid_nav(p): return false
	if not cave: return true
	if generator.legacy: return absi(p.x)<35 and absi(p.y)<35
	return generator.cave_clearance(S.nav_sample(p))>=8

func center(p: Vector2i) -> Vector3:
	var xz := S.nav_center(p)
	return Vector3(xz.x,height_at(p)*S.VOXEL_M,xz.y)

func cell_at(p: Vector3) -> Vector2i:
	return S.nav_at(p)

func surface_y_at(p: Vector3) -> float:
	return voxel_height(S.voxel_at(p))*S.VOXEL_M

# Continuous render support, independent of the authoritative stepped collider.
func visual_surface_y(p: Vector3) -> float:
	if is_instance_valid(terrain_runtime) and not cave:
		var h:=terrain_runtime.render_height(p+Vector3(sector.x*64.0,0,sector.y*64.0))
		if is_finite(h): return h
	var sample := Vector2(p.x,p.z)/S.VOXEL_M-Vector2(0.5,0.5)
	var v := Vector2i(floori(sample.x),floori(sample.y))
	var f := sample-Vector2(v)
	var a := float(voxel_height(v))
	var b := float(voxel_height(v+Vector2i.RIGHT))
	var c := float(voxel_height(v+Vector2i.DOWN))
	var d := float(voxel_height(v+Vector2i.ONE))
	return lerpf(lerpf(a,b,f.x),lerpf(c,d,f.x),f.y)*S.VOXEL_M

func move_on_surface(from: Vector3,to: Vector3,distance: float) -> Vector3:
	var xz := Vector2(from.x,from.z).move_toward(Vector2(to.x,to.z),distance)
	var result := Vector3(xz.x,from.y,xz.y)
	result.y = surface_y_at(result)
	return result

func id_at(p: Vector2i) -> int:
	return (p.y+LIMIT)*(LIMIT*2)+p.x+LIMIT

func dry(p: Vector2i) -> bool:
	if ecology_facts_valid(p): return bool(ecology_dry_facts[ecology_fact_index(p)])
	if not ecology_setup_active: return uncached_dry(p)
	if ecology_dry_cache.has(p): return bool(ecology_dry_cache[p])
	var ok:=uncached_dry(p)
	ecology_dry_cache[p]=ok
	return ok

func uncached_dry(p: Vector2i) -> bool:
	return not wet_voxel(S.nav_sample(p))

func passable(p: Vector2i) -> bool:
	return inside(p) and not occupied.has(p) and not lava_voxel(S.nav_sample(p))

func can_step(p: Vector2i,q: Vector2i) -> bool:
	if not passable(p) or not passable(q) or absi(p.x-q.x)+absi(p.y-q.y)!=1:
		return false
	if absi(height_at(p)-height_at(q))>S.MAX_STEP:
		return false
	# A fine ridge or ditch between two walkable navigation centres can still block travel.
	var direction := q-p
	var v := S.nav_sample(p)
	var previous := height_at(p)
	for i: int in range(1,S.NAV_VOXELS+1):
		var sample := v+direction*i
		var h := voxel_height(sample)
		if (cave and not generator.legacy and generator.cave_clearance(sample)<8) or lava_voxel(sample) or absi(h-previous)>S.MAX_STEP:
			return false
		previous=h
	return true

# Diagonals require both orthogonal corridors and a safe fine-column profile.
func can_travel(p: Vector2i,q: Vector2i) -> bool:
	var d := q-p
	if absi(d.x)+absi(d.y)==1:
		return can_step(p,q)
	if absi(d.x)!=1 or absi(d.y)!=1:
		return false
	var a := p+Vector2i(d.x,0)
	var b := p+Vector2i(0,d.y)
	if not (can_step(p,a) and can_step(p,b) and can_step(a,q) and can_step(b,q)):
		return false
	var v := S.nav_sample(p)
	var previous := height_at(p)
	for i: int in range(1,S.NAV_VOXELS+1):
		var sample := v+d*i
		var h := voxel_height(sample)
		if (cave and not generator.legacy and generator.cave_clearance(sample)<8) or lava_voxel(sample) or absi(h-previous)>S.MAX_STEP:
			return false
		previous=h
	return true

# Capture immutable packed data only. Sparse occupancy/edits are copied on the
# main thread; all fine-column expansion happens in an isolated worker.
func navigation_snapshot() -> Dictionary:
	if not nav_snapshot.is_empty(): return nav_snapshot
	var blocked := PackedByteArray()
	var delta := PackedInt32Array()
	blocked.resize(NavSearch.COUNT)
	delta.resize(NavSearch.COUNT)
	for p: Vector2i in occupied:
		if S.valid_nav(p): blocked[id_at(p)]=1
	for key: String in heights:
		var parts := key.split(":")
		var p := Vector2i(int(parts[0]),int(parts[1]))
		if S.valid_nav(p): delta[id_at(p)]=int(heights[key])
	nav_snapshot={"base":generator.base_levels,"roofs":generator.roof_levels,"fluids":generator.fluid_levels,"edits":delta,"blocked":blocked,"cave":cave,"legacy":generator.legacy,"limit":generator.height_limit(),"revision":nav_revision}
	return nav_snapshot

func rebuild_navigation() -> void:
	nav_snapshot={}
	nav_index={}
	nav_revision+=1
	if nav_index_job!=null: nav_index_job.cancel()
	# A topology revision cannot publish a stale route.
	for record: Dictionary in nav_jobs.values(): record.job.cancel()
	nav_pending.clear()
	nav_results.clear()

func cancel_path(channel: String) -> void:
	nav_pending.erase(channel)
	nav_results.erase(channel)
	if nav_jobs.has(channel): nav_jobs[channel].job.cancel()

func request_path(channel: String, from: Vector2i, targets: Array[Vector2i]) -> int:
	var start := Time.get_ticks_usec()
	cancel_path(channel)
	nav_serial+=1
	var token := nav_serial
	nav_pending[channel]={"token":token,"from":from,"targets":targets.duplicate(),"snapshot":navigation_snapshot()}
	pump_navigation()
	nav_peak_submit_usec=maxi(nav_peak_submit_usec,Time.get_ticks_usec()-start)
	return token

func pump_navigation(dispatch: bool=true) -> void:
	# Index is published only after its worker has finished, then immutable.
	if nav_index_job!=null and not nav_index_job.thread.is_alive():
		nav_index_job.thread.wait_to_finish()
		if nav_index_job.revision==nav_revision and not nav_index_job.is_cancelled():
			nav_index=nav_index_job.hierarchy
			nav_index_build_usec=nav_index_job.build_usec
			print("TAMU_HPA_INDEX revision=",nav_revision," build_usec=",nav_index_build_usec," components=",nav_index.get("reps",PackedInt32Array()).size())
		nav_index_job=null
	# Never join an active thread during gameplay.
	for channel: String in nav_jobs.keys():
		var record: Dictionary=nav_jobs[channel]
		var job: NavSearch=record.job
		if job.thread.is_alive(): continue
		job.thread.wait_to_finish()
		nav_jobs.erase(channel)
		if job.revision==nav_revision and not job.is_cancelled() and not nav_pending.has(channel):
			nav_last_usec=job.elapsed_usec
			nav_last_expanded=job.expanded
			nav_last_abstract=job.abstract_expanded
			nav_last_first_usec=job.first_usec if job.first_usec>0 else job.elapsed_usec
			nav_last_mode=job.mode
			nav_results[channel]={"token":record.token,"path":job.result,"revision":job.revision,"from":record.from}
	if not dispatch: return
	# No new jobs or hierarchy to start: completed workers were already reaped.
	# Skip peer worker scans and channel list allocation during idle ticks.
	if nav_pending.is_empty() and (nav_index_job!=null or nav_index_attempted==nav_revision): return
	# Keep player dispatch independent of the shared mob worker cap. At
	# most two non-player search threads are alive, including cancelled ones.
	var running_mobs := nav_jobs.size()-(1 if nav_jobs.has("player") else 0)
	for peer: Node in nav_peers:
		if is_instance_valid(peer) and peer!=self: running_mobs+=peer.nav_jobs.size()-int(peer.nav_jobs.has("player"))
	var channels := nav_pending.keys()
	if nav_pending.has("player"):
		channels.erase("player"); channels.push_front("player")
	for channel: String in channels:
		if nav_jobs.has(channel): continue
		if channel!="player" and running_mobs>=MobConfig.MAX_MOB_NAV_WORKERS: continue
		var request: Dictionary=nav_pending[channel]
		nav_pending.erase(channel)
		var job := NavSearch.new(request.snapshot,nav_index)
		var error := job.thread.start(job.solve.bind(request.from,request.targets,channel=="player"),Thread.PRIORITY_LOW)
		if error==OK:
			nav_jobs[channel]={"job":job,"token":request.token,"from":request.from}
			if channel!="player":
				running_mobs+=1; nav_peak_mob_workers=maxi(nav_peak_mob_workers,running_mobs)
		else:
			# Do not fall back to a blocking solve if the platform rejects a thread.
			push_warning("Navigation worker start failed: "+error_string(error))
			nav_results[channel]={"token":request.token,"path":PackedVector2Array(),"revision":nav_revision,"from":request.from}
	# Start warming after dispatching interactive work. On cold queries the old
	# lazy solver stays available off-thread, never blocking the game loop.
	var index_available := true
	for peer: Node in nav_peers:
		if is_instance_valid(peer) and peer!=self and peer.nav_index_job!=null: index_available=false; break
	if index_available and nav_index_job==null and nav_index_attempted!=nav_revision:
		nav_index_attempted=nav_revision
		var job := NavSearch.new(navigation_snapshot())
		if job.thread.start(job.build_hierarchy,Thread.PRIORITY_LOW)==OK:
			nav_index_job=job
		else: push_warning("HPA index worker start failed")

func take_path_prefix(channel: String, token: int) -> PackedVector2Array:
	if not nav_jobs.has(channel) or nav_pending.has(channel): return PackedVector2Array()
	var record: Dictionary=nav_jobs[channel]
	var job: NavSearch=record.job
	if record.token!=token or job.revision!=nav_revision or job.is_cancelled(): return PackedVector2Array()
	return job.take_prefix()

func take_path(channel: String, token: int) -> Dictionary:
	if not nav_results.has(channel): return {}
	var record: Dictionary=nav_results[channel]
	nav_results.erase(channel)
	return record if record.token==token and record.revision==nav_revision else {}

func _exit_tree() -> void:
	if is_instance_valid(terrain_runtime): terrain_runtime.unregister_page(self)
	if nav_index_job!=null:
		nav_index_job.cancel()
		nav_index_job.thread.wait_to_finish()
		nav_index_job=null
	# Cancellation is checked every 32 expansions; the worker owns only data.
	for record: Dictionary in nav_jobs.values(): record.job.cancel()
	for record: Dictionary in nav_jobs.values(): record.job.thread.wait_to_finish()
	nav_jobs.clear()
	nav_pending.clear()
	nav_results.clear()

func adjacent_targets(to: Vector2i) -> Array[Vector2i]:
	return [to+Vector2i.LEFT,to+Vector2i.RIGHT,to+Vector2i.UP,to+Vector2i.DOWN]

# Synchronous entry point for headless correctness/benchmark tests only.
# Runtime input and AI use request_path / take_path.
func path(from: Vector2i,to: Vector2i) -> PackedVector2Array:
	var job := NavSearch.new(navigation_snapshot(),nav_index)
	var result := job.solve(from,[to])
	nav_last_expanded=job.expanded
	nav_last_usec=job.elapsed_usec
	return result

func adjacent_path(from: Vector2i,to: Vector2i) -> PackedVector2Array:
	var job := NavSearch.new(navigation_snapshot(),nav_index)
	return job.solve(from,adjacent_targets(to))

## One edit covers one 0.8m interaction patch, one 0.2m layer only.
## Native coordinates are never confused with navigation/world coordinates.
func edit(p: Vector2i,amount: int) -> bool:
	if not passable(p) or reserved.has(p) or mob_step_reservations.has(p) or p==player_cell or cave or absi(amount)!=1:
		return false
	var previous := int(heights.get(S.key(p),0))
	var after := previous+amount
	if absi(after)>S.EDIT_DEPTH:
		return false
	var start := p*S.NAV_VOXELS
	var low := generator.height_limit()
	var high := 0
	for z: int in range(start.y,start.y+S.NAV_VOXELS):
		for x: int in range(start.x,start.x+S.NAV_VOXELS):
			var h := voxel_height(Vector2i(x,z))
			low=mini(low,mini(h,h+amount)-1)
			high=maxi(high,maxi(h,h+amount))
	var area := AABB(Vector3(start.x,maxi(0,low),start.y),Vector3(S.NAV_VOXELS,high-maxi(0,low),S.NAV_VOXELS))
	if not terrain_ready(AABB(area.position*S.VOXEL_M,area.size*S.VOXEL_M),true):
		return false
	for z: int in range(start.y,start.y+S.NAV_VOXELS):
		for x: int in range(start.x,start.x+S.NAV_VOXELS):
			var v := Vector2i(x,z)
			var base := generator.base_height(v)
			if base+after<1 or base+after>generator.height_limit():
				return false
	# Backend updates derived geometry first; gameplay facts are committed once.
	if not terrain_runtime.apply_patch(S.global_nav(sector,p),amount): return false
	if after==0:
		heights.erase(S.key(p))
	else:
		heights[S.key(p)]=after
	height_cache.erase(p)
	# Rebuild the single water mesh only when an edit crosses the water line.
	var water_changed := false
	for z: int in range(start.y,start.y+S.NAV_VOXELS):
		for x: int in range(start.x,start.x+S.NAV_VOXELS):
			var h := voxel_height(Vector2i(x,z))
			if generator.fluid_at(Vector2i(x,z),h)!=Rules.NO_FLUID or generator.fluid_at(Vector2i(x,z),h-amount)!=Rules.NO_FLUID:
				water_changed=true
	if water_changed:
		var current:=terrain_runtime.water_stats(sector)
		if current.is_empty(): current=water_data(generator,heights)
		wet_columns=int(current.wet)
		water_quads=int(current.quads)
	rebuild_decor(p)
	rebuild_navigation()
	return true

func solid_box(parent: Node3D, size: Vector3, offset: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	node.material_override = mat
	node.position = offset
	parent.add_child(node)
	return node

func spawn_object(id: String, kind: String, p: Vector2i, block: bool = true, family_override: String = "") -> StaticBody3D:
	var root := StaticBody3D.new()
	root.collision_layer = 2 if pick_enabled else 0
	root.collision_mask = 0
	root.set_meta("id", id)
	root.set_meta("kind", kind)
	root.set_meta("cell", p)
	objects_root.add_child(root)
	root.position = center(p)
	var pick := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(S.NAV_M*0.9, 3.1 if kind == "tree" else (1.45 if kind=="portal" else 1.0), S.NAV_M*0.9)
	pick.shape = shape
	pick.position.y = shape.size.y * 0.5
	root.add_child(pick)
	match kind:
		"tree":
			# Preserve resource positions, save IDs and occupancy; select four species deterministically.
			var former: String = ["oak","pine","autumn","young","old"][posmod(p.x*17+p.y*11,5)]
			if p==Vector2i(2,0): former="oak"
			if family_override in VoxelTrees.FAMILIES: former=family_override
			var family: String = {"pine":"pine","young":"pine","oak":"oak","autumn":"birch","old":"willow","willow":"willow","birch":"birch"}[former]
			var visual_family := VoxelTrees.Hybrid.variant(p,family)
			tree_canopies[id]=VoxelTrees.spawn(root,visual_family)
			var source_mesh: Mesh = VoxelTrees.source(visual_family)["full"]
			shape.size.y=source_mesh.get_aabb().end.y
			pick.position.y=shape.size.y*0.5
			root.set_meta("tree_family",family)
		"stone":
			var rock_kind: String = "rock_v2_small" if cave else (["rock_v2_small","rock_moss","rock_large","rock_v2_medium"][posmod(p.x*17+p.y*11,4)])
			if not cave and p==Vector2i(0,3): rock_kind="rock_v2_medium"
			# Geological formations now belong to terrain. Only small collectible loose stones remain in V4.
			if not generator.legacy: rock_kind="rock_v2_small"
			if family_override in VoxelRocks.FAMILIES and generator.legacy: rock_kind=family_override
			if rock_kind in VoxelRocks.FAMILIES:
				VoxelRocks.spawn(root,rock_kind)
			else:
				Models.instance(root,rock_kind)
			root.set_meta("rock_family",rock_kind)
			root.rotation.y=posmod(p.x+p.y*3,4)*PI*0.5
		"enemy":
			var visual := Node3D.new()
			visual.name = "EnemyVisual"
			root.add_child(visual)
			Models.instance(visual,kind)
		"berry", "chest", "portal", "bench":
			Models.instance(root,kind)
		_:
			solid_box(root, Vector3(0.7, 1.1, 0.7), Vector3(0, 0.55, 0), Color("#b04b48"))
	objects[id] = root
	object_revision+=1
	if block:
		occupied[p] = id
	return root

# Resolve all wood columns against actual 20cm terrain, then build a shared
# 80cm navigation/pick footprint. Reject steep, wet, occupied and path sites.
func fallen_layout(p: Vector2i, columns: Dictionary, protected: Vector2i) -> Dictionary:
	if cave or columns.is_empty() or not inside(p): return {}
	var offset := p*S.NAV_VOXELS+Vector2i(2,2)
	var anchor := center(p)
	var footprint: Dictionary = {}
	var lift := -INF
	var low := INF
	var high := -INF
	for key: Vector2i in columns:
		var v := offset+key
		var q := S.nav_from_voxel(v)
		if not S.valid_voxel(v) or not inside(q) or q.length()<5.0 or q==protected or occupied.has(q) or reserved.has(q):
			return {}
		var h := voxel_height(v)
		if wet_voxel(v) or generator.surface_type(v,h)==7: return {}
		var ground := h*S.VOXEL_M-anchor.y
		low=minf(low,ground)
		high=maxf(high,ground)
		if high-low>0.41: return {}
		var span: Vector2 = columns[key]
		lift=maxf(lift,ground-span.x)
		if footprint.has(q):
			var prev: Vector2 = footprint[q]
			span=Vector2(minf(prev.x,span.x),maxf(prev.y,span.y))
		footprint[q]=span
	return {"lift":lift,"footprint":footprint}

func spawn_fallen(id: String, p: Vector2i, family: String, turn: int, layout: Dictionary) -> StaticBody3D:
	if layout.is_empty() or objects.has(id): return null
	var root := StaticBody3D.new()
	root.collision_layer=2 if pick_enabled else 0
	root.collision_mask=0
	root.set_meta("id",id)
	root.set_meta("kind","fallen_tree")
	root.set_meta("cell",p)
	var footprint: Dictionary = layout["footprint"]
	root.set_meta("fallen_cells",footprint.keys())
	objects_root.add_child(root)
	root.position=center(p)
	VoxelTrees.spawn_fallen(root,family,turn,float(layout["lift"]))
	for q: Vector2i in footprint:
		var span: Vector2 = footprint[q]
		var shape := BoxShape3D.new()
		shape.size=Vector3(S.NAV_M,maxf(0.10,span.y-span.x),S.NAV_M)
		var pick := CollisionShape3D.new()
		pick.shape=shape
		var xz := center(q)-root.position
		pick.position=Vector3(xz.x,float(layout["lift"])+(span.x+span.y)*0.5,xz.z)
		root.add_child(pick)
		occupied[q]=id
	objects[id]=root
	object_revision+=1
	return root

# Loose branches are pickable but do not block navigation. Reserve only their
# construction/terrain patch, so later editing cannot bury a collectible.
func branch_site(p: Vector2i) -> bool:
	if cave or not passable(p) or reserved.has(p) or not dry(p) or not flat_patch(p): return false
	if generator.surface_type(S.nav_sample(p),height_at(p))==7: return false
	for node: Node3D in objects.values():
		if node.get_meta("cell")==p: return false
	for z: int in range(S.NAV_VOXELS):
		for x: int in range(S.NAV_VOXELS):
			if wet_voxel(p*S.NAV_VOXELS+Vector2i(x,z)): return false
	return true

func spawn_branch(record: Dictionary) -> StaticBody3D:
	var id := str(record["id"])
	var p := Vector2i(int(record["x"]),int(record["z"]))
	if objects.has(id) or not branch_site(p): return null
	var family := str(record["family"])
	var data := VoxelTrees.branch_data(family,int(record["style"]))
	if data.is_empty(): return null
	var mesh: Mesh = data["mesh"]
	var pose := VoxelTrees.branch_pose(data,int(record["turn"]))
	var bounds := pose*mesh.get_aabb()
	if bounds.size.x>S.NAV_M-0.04 or bounds.size.z>S.NAV_M-0.04: return null
	var root := StaticBody3D.new()
	root.collision_layer=2 if pick_enabled else 0
	root.collision_mask=0
	root.set_meta("id",id)
	root.set_meta("kind","branch")
	root.set_meta("cell",p)
	root.set_meta("branch_source",family)
	root.set_meta("branch_parent",str(record["parent"]))
	root.set_meta("branch_style",int(record["style"]))
	root.set_meta("branch_turn",int(record["turn"]))
	objects_root.add_child(root)
	root.position=center(p)
	var visual := MeshInstance3D.new()
	visual.name="LooseBranch"
	visual.mesh=mesh
	visual.transform=pose
	root.add_child(visual)
	var shape := BoxShape3D.new()
	shape.size=Vector3(maxf(bounds.size.x,0.24),maxf(bounds.size.y,0.16),maxf(bounds.size.z,0.24))
	var pick := CollisionShape3D.new()
	pick.shape=shape
	pick.position=bounds.get_center()
	root.add_child(pick)
	reserved[p]=id
	objects[id]=root
	object_revision+=1
	return root

func interaction_position(body: Node3D, actor: Vector3) -> Vector3:
	if not body.has_meta("fallen_cells"): return body.position
	var best := body.position
	var distance := INF
	for q: Vector2i in body.get_meta("fallen_cells"):
		var point := center(q)
		var d := actor.distance_squared_to(point)
		if d<distance:
			best=point
			distance=d
	return best

func interaction_targets(body: Node3D) -> Array[Vector2i]:
	if body.has_meta("branch_source"):
		var p: Vector2i = body.get_meta("cell")
		var targets := adjacent_targets(p)
		targets.append(p)
		return targets
	if not body.has_meta("fallen_cells"): return adjacent_targets(body.get_meta("cell"))
	var result: Array[Vector2i] = []
	for q: Vector2i in body.get_meta("fallen_cells"):
		for target: Vector2i in adjacent_targets(q):
			if passable(target) and not result.has(target): result.append(target)
	return result

func remove_object(id: String) -> void:
	var body: Node3D = objects.get(id)
	if body == null:
		return
	var p: Vector2i = body.get_meta("cell")
	if occupied.get(p) == id:
		occupied.erase(p)
	for q: Vector2i in body.get_meta("fallen_cells",[]):
		if occupied.get(q)==id: occupied.erase(q)
	if reserved.get(p)==id and body.has_meta("branch_source"): reserved.erase(p)
	objects.erase(id)
	object_revision+=1
	tree_canopies.erase(id)
	if body.has_meta("voxel_batched") or body.has_node("NorthernPilot"):
		rebuild_tree_batches()
	var blocks_navigation := not body.has_meta("branch_source")
	body.queue_free()
	if blocks_navigation: rebuild_navigation()

func flat_patch(p: Vector2i) -> bool:
	if ecology_facts_valid(p): return bool(ecology_flat_facts[ecology_fact_index(p)])
	if not ecology_setup_active: return uncached_flat_patch(p)
	if ecology_flat_cache.has(p): return bool(ecology_flat_cache[p])
	var ok:=uncached_flat_patch(p)
	ecology_flat_cache[p]=ok
	return ok

func uncached_flat_patch(p: Vector2i) -> bool:
	var h := height_at(p)
	var v := p*S.NAV_VOXELS
	for z: int in range(v.y,v.y+S.NAV_VOXELS):
		for x: int in range(v.x,v.x+S.NAV_VOXELS):
			if voxel_height(Vector2i(x,z))!=h:
				return false
	return true

func placement_ok(p: Vector2i, kind: String) -> bool:
	var extent := 1 if kind == "cabin" else 0
	for z: int in range(-extent, extent + 1):
		for x: int in range(-extent, extent + 1):
			var q := p + Vector2i(x, z)
			if not passable(q) or reserved.has(q) or mob_step_reservations.has(q) or q == player_cell or not dry(q) or height_at(q) != height_at(p) or not flat_patch(q):
				return false
			for value: Variant in objects.values():
				if value.get_meta("cell") == q:
					return false
	return true

func add_structure(id: String, kind: String, p: Vector2i, rotation_steps: int) -> void:
	if kind == "bench":
		reserved[p] = id
		var bench := spawn_object(id, "bench", p)
		bench.rotation.y = rotation_steps * PI * 0.5
	else:
		var root := Node3D.new()
		for a: int in range(-1,2):
			for b: int in range(-1,2):
				reserved[p+Vector2i(a,b)] = id
		objects_root.add_child(root)
		root.position = center(p)
		root.rotation.y = rotation_steps * PI * 0.5
		var roof := solid_box(root, Vector3(2.56, 0.25, 2.56), Vector3(0, 2.2, 0), Color("#594636"))
		roofs[id] = {"node":roof, "center":p}
		solid_box(root, Vector3(2.4, 0.08, 2.4), Vector3(0, 0.04, 0), Color("#b18a5d"))
		for x: int in range(-1, 2):
			for z: int in range(-1, 2):
				if (x == 0 and z == 0) or (x == 0 and z == 1):
					continue
				var local := Vector2i(x, z)
				for i: int in range(rotation_steps):
					local = Vector2i(local.y, -local.x)
				occupied[p + local] = id
				solid_box(root, Vector3(S.NAV_M*0.9, 2.0, S.NAV_M*0.9), Vector3(x*S.NAV_M, 1.0, z*S.NAV_M), Color("#a57a4e"))
	if not batch_static:
		rebuild_decor(p,1 if kind=="cabin" else 0)
		rebuild_navigation()

## Noninteractive ground detail is grouped into spatial batches. No physics or per-frame nodes.
func rebuild_decor(changed: Vector2i = Vector2i(999,999), extent: int = 0, incremental: bool=false) -> void:
	if cave: return
	if is_instance_valid(decor_root): decor_root.free()
	decor_root=Node3D.new()
	decor_root.name="GroundDetail"
	add_child(decor_root)
	decoration_count=0
	decor_build_batches={}
	decor_build_keys=[]
	decor_build_cursor=0; decor_publish_cursor=0
	decor_build_rng.seed=sector_seed+501
	decor_build_changed=changed; decor_build_extent=extent
	decor_build_pending=true
	if not incremental:
		while not advance_base_decor(1000000000,1900,1000): pass
		if is_instance_valid(vegetation):
			while not vegetation.advance_build(100,1000000000): pass
		decoration_count=decoration_base_count+(vegetation.plant_count if is_instance_valid(vegetation) else 0)

func sample_base_decor(attempt: int) -> void:
	var p:=Vector2i(decor_build_rng.randi_range(-39,39),decor_build_rng.randi_range(-39,39))
	if p.length()<2.5 or not passable(p) or reserved.has(p) or not dry(p): return
	var position_xz:=S.nav_center(p)+Vector2(decor_build_rng.randf_range(-0.27,0.27),decor_build_rng.randf_range(-0.27,0.27))
	var voxel:=S.voxel_at(Vector3(position_xz.x,0,position_xz.y))
	var h:=voxel_height(voxel)
	if not generator.surface_type(voxel,h) in [1,6,8]: return
	var kind: String="flowers" if attempt%11==0 else ("mushrooms" if attempt%31==0 else "grass")
	var tile:=Vector2i(floori(position_xz.x/12.8),floori(position_xz.y/12.8))
	var key: String=kind+":"+str(tile)
	var scale_value:=decor_build_rng.randf_range(0.7,1.15)
	var basis:=Basis(Vector3.UP,decor_build_rng.randf_range(0,TAU)).scaled(Vector3.ONE*scale_value)
	if kind=="grass" and not generator.legacy: return
	if not decor_build_batches.has(key): decor_build_batches[key]={"kind":kind,"transforms":[]}
	decor_build_batches[key].transforms.append(Transform3D(basis,Vector3(position_xz.x,h*S.VOXEL_M,position_xz.y)))
	decoration_count+=1

func publish_base_decor(data: Dictionary) -> void:
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.mesh=Models.get_mesh(data.kind)
	mm.instance_count=data.transforms.size()
	for i: int in range(mm.instance_count): mm.set_instance_transform(i,data.transforms[i])
	var node:=MultiMeshInstance3D.new()
	node.multimesh=mm
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	decor_root.add_child(node)

func advance_base_decor(budget_usec: int=2000,max_samples: int=128,max_batches: int=4) -> bool:
	if not decor_build_pending: return true
	var began := Time.get_ticks_usec()
	var count := 0
	while decor_build_cursor<1900 and count<max_samples and (count==0 or Time.get_ticks_usec()-began<budget_usec):
		sample_base_decor(decor_build_cursor)
		decor_build_cursor+=1; count+=1
	if decor_build_cursor<1900: return false
	if decor_build_keys.is_empty(): decor_build_keys=decor_build_batches.keys()
	count=0
	while decor_publish_cursor<decor_build_keys.size() and count<max_batches and (count==0 or Time.get_ticks_usec()-began<budget_usec):
		publish_base_decor(decor_build_batches[decor_build_keys[decor_publish_cursor]])
		decor_publish_cursor+=1; count+=1
	if decor_publish_cursor<decor_build_keys.size(): return false
	decoration_base_count=decoration_count
	decor_build_batches.clear(); decor_build_keys.clear()
	decor_build_pending=false
	if not generator.legacy:
		if decor_build_changed==Vector2i(999,999) or not is_instance_valid(vegetation):
			if is_instance_valid(vegetation): vegetation.free()
			vegetation=Vegetation.new()
			vegetation.name="VegetationB01B02B03"
			add_child(vegetation)
			vegetation.build(self,true)
		else:
			vegetation.rebuild_near(decor_build_changed,decor_build_extent)
	return true

func advance_decor_build() -> bool:
	if decor_build_pending:
		advance_base_decor()
		return false
	if not is_instance_valid(vegetation): return true
	var done := vegetation.advance_build(1,2000)
	decoration_count=decoration_base_count+vegetation.plant_count
	return done

func update_roofs(p: Vector2i) -> void:
	for value: Variant in roofs.values():
		var q: Vector2i = value["center"]
		value["node"].visible = absi(p.x-q.x) > 1 or absi(p.y-q.y) > 1

## Only hide a canopy intersecting the camera-to-character sight line.
## The trunk, interaction collision and world state stay intact.
func update_tree_visibility(camera_pos: Vector3, actor_pos: Vector3) -> void:
	var dirty: Dictionary = {}
	var northern_dirty:=false
	var focus := actor_pos+Vector3(0,0.8,0)
	for value: Variant in tree_canopies.values():
		var canopy := value as MeshInstance3D
		if not is_instance_valid(canopy):
			continue
		var body := canopy.get_parent() as Node3D
		if body.has_meta("voxel_tree_v2"):
			var hidden := false
			if canopy.global_position.distance_squared_to(focus) <= 25.0:
				var pilot:=body.get_node_or_null("NorthernPilot") as MeshInstance3D
				if pilot!=null:
					var bounds: AABB=pilot.mesh.get_meta("northern_crown_bounds")
					hidden=bounds.grow(0.25).intersects_segment(pilot.to_local(focus),pilot.to_local(camera_pos))!=null
				else:
					hidden = canopy.get_aabb().grow(0.25).intersects_segment(canopy.to_local(focus),canopy.to_local(camera_pos)) != null
			if bool(body.get_meta("voxel_canopy_hidden",false)) != hidden:
				VoxelTrees.set_occluded(body,hidden)
				if body.has_node("NorthernPilot"): northern_dirty=true
				var key: String=tree_batch_membership.get(body.get_instance_id(),"")
				if not key.is_empty(): dirty[key]=true
			continue
		var offset := canopy.global_position-focus
		if offset.length_squared()>25.0:
			canopy.visible=true
			continue
		if canopy.has_meta("foliage_cards"):
			canopy.visible = not Foliage.occludes(canopy,focus,camera_pos)
			continue
		# Test the actual canopy bounds, expanded for the projected radius of the Core.
		var bounds := canopy.get_aabb().grow(0.25)
		canopy.visible = bounds.intersects_segment(canopy.to_local(focus),canopy.to_local(camera_pos)) == null
	if not dirty.is_empty():
		sync_tree_batches(false,dirty)
	if northern_dirty: rebuild_northern_batches()

func refresh_tree_impostors() -> void:
	for value: Variant in objects.values():
		var body := value as Node3D
		if is_instance_valid(body) and body.has_meta("voxel_tree_v2"):
			VoxelTrees.install(body)
	rebuild_tree_batches()

# Keep existing per-tree nodes as transforms and occlusion fallback, not draw calls.
# Only baked static trees are grouped; interaction bodies and approved voxel source
# geometry are unchanged. Separate regions keep the culling bounds small.
func rebuild_tree_batches() -> void:
	if not is_instance_valid(tree_batch_root):
		tree_batch_root = Node3D.new()
		tree_batch_root.name = "TreeImpostorBatches"
		add_child(tree_batch_root)
	var old := tree_batches
	tree_batches = {}
	tree_batch_membership.clear()
	tree_impostor_total = 0
	for value: Variant in objects.values():
		var body := value as Node3D
		if not is_instance_valid(body) or not body.has_node("VoxelImpostor") or body.has_node("NorthernPilot"):
			continue
		var sector := Vector2i(floori(body.position.x/TREE_BATCH_METRES),floori(body.position.z/TREE_BATCH_METRES))
		var family:=str(body.get_meta("voxel_tree_v2"))
		var key:=VoxelTrees.batch_key(family,sector)
		if not tree_batches.has(key):
			tree_batches[key]={"members":[],"color_mesh":VoxelTrees.batch_mesh(family,"color"),"shadow_mesh":VoxelTrees.batch_mesh(family,"shadow"),"array":VoxelTrees.has_array_pair(family)}
		tree_batches[key]["members"].append(body)
		tree_batch_membership[body.get_instance_id()]=key
		tree_impostor_total += 1
		if not bool(body.get_meta("voxel_batched",false)):
			body.set_meta("voxel_batched",true)
			VoxelTrees.set_occluded(body,bool(body.get_meta("voxel_canopy_hidden",false)))
	var dirty: Dictionary={}
	for key: String in tree_batches.keys():
		var group: Dictionary=tree_batches[key]
		var previous: Dictionary=old.get(key,{})
		if not previous.is_empty() and previous["members"]==group["members"] and previous["color_mesh"]==group["color_mesh"] and previous["shadow_mesh"]==group["shadow_mesh"] and previous["array"]==group["array"]:
			tree_batches[key]=previous
			old.erase(key)
			continue
		for kind: String in ["color","shadow"]:
			var node := MultiMeshInstance3D.new()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data=bool(group["array"])
			mm.mesh = group[kind+"_mesh"]
			mm.instance_count = group["members"].size()
			mm.visible_instance_count = 0
			node.multimesh = mm
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kind=="color" else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			tree_batch_root.add_child(node)
			group[kind] = node
			group[kind+"_transforms"]=[]
			group[kind+"_layers"]=[]
		group["shadow_sizes"]=[]
		group["active_count"]=0
		dirty[key]=true
		tree_batch_group_creates+=1
	# Never destroy/reallocate groups unaffected by publish or a harvested tree.
	for group: Dictionary in old.values():
		for kind: String in ["color","shadow"]:
			var node: MultiMeshInstance3D=group[kind]
			if is_instance_valid(node): node.free()
	if not dirty.is_empty(): sync_tree_batches(false,dirty)
	else: refresh_tree_batch_count()
	rebuild_northern_batches()

# Separate native-geometry batches. No billboard/LOD substitution: identical
# source triangles and native shadow casting at both 14m and 24m.
var northern_batches: Dictionary={}
func rebuild_northern_batches() -> void:
	var old:=northern_batches
	northern_batches={}
	var groups: Dictionary={}
	for body: Node3D in objects.values():
		if not is_instance_valid(body): continue
		var pilot:=body.get_node_or_null("NorthernPilot") as MeshInstance3D
		if pilot==null: continue
		var hidden:=bool(body.get_meta("voxel_canopy_hidden",false))
		var batched:=VoxelTrees.northern_batch_enabled and not hidden
		body.set_meta("northern_batched",batched)
		VoxelTrees.set_occluded(body,hidden)
		if not batched: continue
		var sector_key:=Vector2i(floori(body.position.x/TREE_BATCH_METRES),floori(body.position.z/TREE_BATCH_METRES))
		var key:=str(body.get_meta("voxel_tree_v2"))+":"+str(sector_key)
		if not groups.has(key): groups[key]=[]
		groups[key].append(body)
	for key: String in groups:
		var members: Array=groups[key]
		var previous: Dictionary=old.get(key,{})
		if not previous.is_empty() and previous.members==members:
			northern_batches[key]=previous
			old.erase(key)
			continue
		var first: MeshInstance3D=members[0].get_node("NorthernPilot")
		var mm:=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.mesh=first.mesh
		mm.instance_count=members.size()
		var node:=MultiMeshInstance3D.new()
		node.name="NorthernNativeBatch"
		node.multimesh=mm
		add_child(node)
		for i: int in range(members.size()):
			var pilot: MeshInstance3D=members[i].get_node("NorthernPilot")
			mm.set_instance_transform(i,node.global_transform.affine_inverse()*pilot.global_transform)
		northern_batches[key]={"members":members,"node":node}
	for group: Dictionary in old.values():
		if is_instance_valid(group.node): group.node.free()

func refresh_tree_batch_count() -> void:
	var total:=0
	for group: Dictionary in tree_batches.values(): total+=int(group["active_count"])
	tree_impostor_count=total

# Compare against the last requested values, not a GPU readback. Hidden slots
# keep their bytes, so a reappearing tree need not upload unchanged data.
func write_tree_batch_slot(group: Dictionary,kind: String,slot: int,tr: Transform3D,layer: Color) -> void:
	var node: MultiMeshInstance3D=group[kind]
	var transforms: Array=group[kind+"_transforms"]
	if slot>=transforms.size():
		transforms.append(tr)
		node.multimesh.set_instance_transform(slot,tr)
		tree_batch_transform_writes+=1
	elif transforms[slot]!=tr:
		transforms[slot]=tr
		node.multimesh.set_instance_transform(slot,tr)
		tree_batch_transform_writes+=1
	if not bool(group["array"]): return
	var layers: Array=group[kind+"_layers"]
	if slot>=layers.size():
		layers.append(layer)
		node.multimesh.set_instance_custom_data(slot,layer)
		tree_batch_custom_writes+=1
	elif layers[slot]!=layer:
		layers[slot]=layer
		node.multimesh.set_instance_custom_data(slot,layer)
		tree_batch_custom_writes+=1

func sync_tree_batches(shadow_only: bool = false,dirty: Dictionary = {}) -> void:
	if not is_instance_valid(tree_batch_root): return
	var inverse := tree_batch_root.global_transform.affine_inverse()
	var local_light:=inverse.basis*tree_light_basis
	# Lighting never changes membership or the texture layer. The packed
	# origins/scales were collected at the last topology/occlusion update.
	for key: String in tree_batches:
		if not dirty.is_empty() and not dirty.has(key): continue
		var group: Dictionary=tree_batches[key]
		var shadow_node: MultiMeshInstance3D=group["shadow"]
		if shadow_only:
			if tree_gpu_shadow and bool(group["array"]): continue
			var transforms: Array=group["shadow_transforms"]
			var sizes: Array=group["shadow_sizes"]
			for slot: int in range(int(group["active_count"])):
				var tr: Transform3D=transforms[slot]
				var size: Vector2=sizes[slot]
				tr.basis=Basis(local_light.x*size.x,local_light.y*size.y,local_light.z)
				if transforms[slot]!=tr:
					transforms[slot]=tr
					shadow_node.multimesh.set_instance_transform(slot,tr)
					tree_batch_transform_writes+=1
			continue
		tree_batch_group_syncs+=1
		var color_node: MultiMeshInstance3D=group["color"]
		var count:=0
		var sizes: Array=group["shadow_sizes"]
		sizes.clear()
		var array: bool=group["array"]
		var gpu:=tree_gpu_shadow and array
		shadow_node.material_override=VoxelTrees.gpu_shadow_material(shadow_node.multimesh.mesh) if gpu else null
		var margin:=0.0
		for body: Node3D in group["members"]:
			if not is_instance_valid(body) or bool(body.get_meta("voxel_canopy_hidden",false)): continue
			var shadow := body.get_node("VoxelShadow") as MeshInstance3D
			var card := body.get_node("VoxelImpostor") as MeshInstance3D
			var shadow_transform:=shadow.global_transform
			if gpu: shadow_transform.basis=Basis.IDENTITY
			elif tree_light_initialized: shadow_transform.basis=tree_light_basis
			var shadow_tr:=inverse*shadow_transform
			var color_tr:=inverse*card.global_transform
			var shadow_size:=Vector2.ONE
			var shadow_layer:=Color(0,0,0,1)
			var color_layer:=Color(0,0,0,1)
			if array:
				var shadow_quad: QuadMesh=shadow.mesh
				var color_quad: QuadMesh=card.mesh
				shadow_size=shadow_quad.size
				if gpu: margin=maxf(margin,shadow_size.length())
				shadow_tr.basis=Basis(shadow_tr.basis.x*shadow_size.x,shadow_tr.basis.y*shadow_size.y,shadow_tr.basis.z)
				color_tr.basis=Basis(color_tr.basis.x*color_quad.size.x,color_tr.basis.y*color_quad.size.y,color_tr.basis.z)
				var family:=str(body.get_meta("voxel_tree_v2"))
				shadow_layer.r=float(VoxelTrees.baked[family]["shadow"]["array_layer"])/255.0
				color_layer.r=float(VoxelTrees.baked[family]["color"]["array_layer"])/255.0
			sizes.append(shadow_size)
			write_tree_batch_slot(group,"shadow",count,shadow_tr,shadow_layer)
			write_tree_batch_slot(group,"color",count,color_tr,color_layer)
			count+=1
		# A shader can rotate a card outside its CPU-computed AABB. A full
		# diagonal margin conservatively preserves every possible orientation.
		shadow_node.extra_cull_margin=margin
		if shadow_node.multimesh.visible_instance_count!=count: shadow_node.multimesh.visible_instance_count=count
		if color_node.multimesh.visible_instance_count!=count: color_node.multimesh.visible_instance_count=count
		group["active_count"]=count
	if not shadow_only: refresh_tree_batch_count()

# The candidate was slower on desktop software GL. It is shipped only as an
# explicit A/B diagnostic, and the original shader stays the default.
static func prepare_terrain_noise_lattice() -> bool:
	if terrain_noise_shader!=null and terrain_noise_texture!=null: return true
	var shader_path:="res://voxel3d/terrain_noise_candidate.gdshader"
	var data_path:="res://voxel3d/data/terrain_noise_lattice.bin"
	if not ResourceLoader.exists(shader_path) or not FileAccess.file_exists(data_path): return false
	var bytes:=FileAccess.get_file_as_bytes(data_path)
	if bytes.size()!=2048*2048: return false
	terrain_noise_shader=load(shader_path) as Shader
	if terrain_noise_shader==null: return false
	var image:=Image.create_from_data(2048,2048,false,Image.FORMAT_R8,bytes)
	terrain_noise_texture=ImageTexture.create_from_image(image)
	return terrain_noise_texture!=null

func apply_terrain_noise_trial() -> void:
	if grass_material==null: return
	var enabled:=terrain_noise_trial and prepare_terrain_noise_lattice()
	var selected: Shader=terrain_noise_shader if enabled else preload("res://voxel3d/terrain.gdshader")
	if grass_material.shader==selected: return
	var values: Dictionary={}
	for parameter: String in ["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail","terrain_v4","diagnostic_simple","grass_detail_strength","grass_tile_metres"]:
		values[parameter]=grass_material.get_shader_parameter(parameter)
	grass_material.shader=selected
	for parameter: String in values:
		if values[parameter]!=null: grass_material.set_shader_parameter(parameter,values[parameter])
	if enabled: grass_material.set_shader_parameter("noise_lattice",terrain_noise_texture)

func update_tree_light(daylight: float, sun_basis: Basis) -> void:
	VoxelTrees.set_lighting(daylight)
	var next_basis:=Basis.looking_at(-sun_basis.z,Vector3.UP)
	VoxelTrees.set_wood_shadow_basis(next_basis)
	if tree_light_initialized and tree_light_basis==next_basis: return
	tree_light_basis=next_basis
	tree_light_initialized=true
	if tree_gpu_shadow: VoxelTrees.set_gpu_shadow_basis(next_basis)
	sync_tree_batches(true)

func set_tree_gpu_shadow(enabled: bool) -> void:
	if tree_gpu_shadow==enabled: return
	tree_gpu_shadow=enabled
	if enabled:
		var basis:=tree_light_basis if tree_light_initialized else Basis.looking_at(-Basis.from_euler(VoxelTrees.BAKE_LIGHT*PI/180.0).z,Vector3.UP)
		VoxelTrees.set_gpu_shadow_basis(basis)
	sync_tree_batches()

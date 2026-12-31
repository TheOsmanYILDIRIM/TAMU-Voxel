extends RefCounted
## Approved sources at their authored 5cm scale. Cache by species, not instance.
const Hybrid = preload("res://voxel3d/hybrid_oak.gd")
# Former IDs are kept only for stable generation mapping; no historical model is loaded.
const FAMILIES := ["pine","oak","autumn","young","old","willow","birch"]
const ACTIVE_FAMILIES := ["pine","oak","willow","birch"]
const BAKE_FAMILIES := Hybrid.ALL_VARIANTS
const VIEW_DIR := Vector3(17, 16.9, 17)
# Match the surface game's full daylight instead of a brighter studio bake.
const BAKE_LIGHT := Vector3(-66, -40, 0)
const BAKE_SUN_ENERGY := 0.82
const BAKE_AMBIENT_ENERGY := 0.62
const SIZE := 512
const AGE_SIZE := 256

# Preserve the new high-resolution willow/birch foliage in visible impostors.
# Keep shadow maps at the previous budget; other tree species are unchanged.
static func bake_size(family: String, kind: String = "color") -> int:
	if kind=="color" and (family.begins_with("willow_") or family.begins_with("birch_")):
		return 1024 if family.ends_with("_age2") or family.ends_with("_age3") else 512
	return AGE_SIZE if family in Hybrid.AGE_VARIANTS else SIZE
static var sources: Dictionary = {}
static var baked: Dictionary = {}
static var bake_origin := "none"
static var array_batch_meshes: Dictionary={}
static var last_light_factor: float=-1.0
static var gpu_shadow_materials: Dictionary={}
static var gpu_shadow_basis:=Basis.IDENTITY
# Candidate is enabled only after in-game A/B visual review. All existing full
# color/shadow resources remain byte-for-byte unchanged.
const WOOD_TRIAL_DEFAULT := false
static var wood_impostor_enabled := WOOD_TRIAL_DEFAULT
static var wood_baked: Dictionary={}
const WOOD_CACHE_LIMIT := 8
static var wood_lazy := false
static var wood_recent: Array[String]=[]
static var active_wood_shadows: Dictionary={}
static var wood_light_basis := Basis.IDENTITY
static var wood_light_ready := false

# Session-only pilot; stable family IDs and original source/bakes stay intact.
const NORTHERN_PATH := "res://voxel3d/baked/northern-pilot.res"
static var northern_enabled := false
static var northern_batch_enabled := true
static var northern_library: MeshLibrary
static var northern_meshes: Dictionary={}

static func northern_family(family: String) -> bool:
	return family in Hybrid.OAK_VARIANTS or family in Hybrid.PINE_VARIANTS or (family.begins_with("birch_") and family.ends_with("_age2"))

static func prepare_northern() -> bool:
	if northern_library!=null and not northern_meshes.is_empty(): return true
	if not ResourceLoader.exists(NORTHERN_PATH): return false
	var library:=load(NORTHERN_PATH) as MeshLibrary
	if library==null or library.get_item_list().size()!=30: return false
	var resolved: Dictionary={}
	for family: String in BAKE_FAMILIES:
		if not northern_family(family): continue
		var full:=library.find_item_by_name(family)
		var wood:=library.find_item_by_name(family+":wood")
		if full<0 or wood<0: return false
		var full_mesh:=library.get_item_mesh(full)
		var wood_mesh:=library.get_item_mesh(wood)
		if full_mesh==null or wood_mesh==null or not full_mesh.has_meta("northern_crown_bounds"): return false
		resolved[family]={"full":full_mesh,"wood":wood_mesh}
	northern_meshes=resolved
	northern_library=library
	return true

static func apply_northern(root: Node3D) -> void:
	var family:=str(root.get_meta("voxel_tree_v2",""))
	var node:=root.get_node_or_null("NorthernPilot") as MeshInstance3D
	var enabled:=northern_enabled and northern_family(family) and prepare_northern()
	if enabled and node==null:
		node=MeshInstance3D.new()
		node.name="NorthernPilot"
		node.mesh=northern_meshes[family]["full"]
		root.add_child(node)
		var stem:=MeshInstance3D.new()
		stem.name="NorthernWood"
		stem.mesh=northern_meshes[family]["wood"]
		# Full mesh remains the sole shadow caster, including when crown is hidden.
		stem.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(stem)
	elif not enabled and node!=null:
		root.get_node("NorthernWood").free()
		node.free()
		root.set_meta("northern_batched",false)
	set_occluded(root,bool(root.get_meta("voxel_canopy_hidden",false)))

static func source(family: String) -> Dictionary:
	assert(family in BAKE_FAMILIES)
	if not sources.has(family):
		sources[family] = Hybrid.source(family)
	return sources[family]

static func spawn(root: Node3D, family: String) -> MeshInstance3D:
	var data := source(family)
	root.set_meta("voxel_tree_v2", family)
	var wood := MeshInstance3D.new()
	wood.name = "VoxelWood"
	wood.mesh = data["wood"]
	root.add_child(wood)
	var crown := MeshInstance3D.new()
	crown.name = "VoxelFoliage"
	crown.mesh = data["foliage"]
	root.add_child(crown)
	if northern_enabled: apply_northern(root)
	install(root)
	return crown

# The quarter-turn sends original +X downward. Keep the authored trunk intact
# and break only ground-facing protrusions near its underside. Disconnected
# broken tips are removed. Geometry stays on the original 5cm integer lattice.
static var fallen_cache: Dictionary = {}
static var fallen_projection_cache: Dictionary = {}

static func fallen_basis(turn: int) -> Basis:
	return Basis(Vector3.UP,posmod(turn,4)*PI*0.5)*Basis(Vector3.FORWARD,PI*0.5)

static func fallen_cells(family: String) -> Dictionary:
	if fallen_cache.has(family): return fallen_cache[family]["cells"]
	var data := Hybrid.read_source(family)
	var cells: Dictionary = {}
	var trunk: Dictionary = {}
	var profile: Dictionary = {}
	var low := 2147483647
	var seed := Vector3i.ZERO
	var seed_distance := INF
	for row: Array in data["wood_voxels"]:
		var c := Vector3i(int(row[0]),int(row[1]),int(row[2]))
		cells[c]=true
		var distance := float(c.x*c.x+c.y*c.y)
		if c.z<low or (c.z==low and distance<seed_distance):
			low=c.z
			seed=c
			seed_distance=distance
	for part: Dictionary in data.get("wood_parts",[]):
		if str(part.get("id",""))!="trunk": continue
		for row: Array in part["cells"]:
			var c := Vector3i(int(row[0]),int(row[1]),int(row[2]))
			if cells.has(c): trunk[c]=true
	var support := -2147483647
	if trunk.is_empty():
		# The five oak legacy hybrid sources have no semantic parts. Their
		# straight central stem is inferred from the first 60cm of wood.
		for c: Vector3i in cells:
			if c.z<low+12: support=maxi(support,c.x)
		for c: Vector3i in cells:
			if c.x<=support and c.x>=-maxi(2,support+1) and absi(c.y)<=maxi(2,support+1):
				trunk[c]=true
	else:
		for c: Vector3i in trunk:
			support=maxi(support,c.x)
	for c: Vector3i in trunk:
		profile[c.z]=maxi(int(profile.get(c.z,-2147483647)),c.x)
	var candidates: Dictionary = {}
	for c: Vector3i in cells:
		# One or two cells beyond local trunk underside, irregular along the
		# branch rather than a single perfectly flat cut plane.
		var rough := posmod(c.z*13+floori(float(c.y)/2.0)*7,2)
		var limit := mini(support+2,int(profile.get(c.z,support))+1+rough)
		if trunk.has(c) or c.x<=limit: candidates[c]=true
	# Retain only face-connected wood rooted at the original basal stem.
	var kept: Dictionary = {seed:true}
	var pending: Array[Vector3i] = [seed]
	while not pending.is_empty():
		var c: Vector3i = pending.pop_back()
		for d: Vector3i in Hybrid.FACE_DIRS:
			var n := c+d
			if candidates.has(n) and not kept.has(n):
				kept[n]=true
				pending.append(n)
	fallen_cache[family]={"cells":kept,"mesh":null}
	return kept

static func fallen_mesh(family: String) -> ArrayMesh:
	var cells := fallen_cells(family)
	if fallen_cache[family]["mesh"]==null:
		fallen_cache[family]["mesh"]=Hybrid.build_wood(family,cells)
	return fallen_cache[family]["mesh"]

static func fallen_projection(family: String, turn: int) -> Dictionary:
	var key := family+":"+str(posmod(turn,4))
	if fallen_projection_cache.has(key): return fallen_projection_cache[key]
	var rotation := fallen_basis(turn)
	var columns: Dictionary = {}
	for cell: Vector3i in fallen_cells(family):
		var point := rotation*Hybrid.godot_axis((Vector3(cell)+Vector3.ONE*0.5)*Hybrid.UNIT)
		var col := Vector2i(floori(point.x/0.2),floori(point.z/0.2))
		var span := Vector2(point.y-Hybrid.UNIT*0.5,point.y+Hybrid.UNIT*0.5)
		if columns.has(col):
			var prev: Vector2 = columns[col]
			span=Vector2(minf(prev.x,span.x),maxf(prev.y,span.y))
		columns[col]=span
	fallen_projection_cache[key]=columns
	return columns

static func spawn_fallen(root: Node3D, family: String, turn: int, lift: float) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name="FallenWood"
	visual.mesh=fallen_mesh(family)
	visual.basis=fallen_basis(turn)
	visual.position.y=lift
	root.add_child(visual)
	root.set_meta("fallen_source",family)
	root.set_meta("fallen_turn",posmod(turn,4))
	return visual

# Loose branches are connected fragments of the ground-facing wood removed
# from the same tree. Keep original cell coordinates, bark UVs and 5cm cubes.
static var branch_cache: Dictionary = {}

static var packed_branch_hits := 0
static var generated_branch_hits := 0

# The same verified library stores standing meshes and the two original
# deterministic branch fragments. Missing old packs retain source fallback.
static func packed_branch_data(family: String, style: int) -> Variant:
	var path := Hybrid.PACKED_TREE_DIR+family+".res"
	if not ResourceLoader.exists(path): return null
	var library := ResourceLoader.load(path,"MeshLibrary",ResourceLoader.CACHE_MODE_IGNORE) as MeshLibrary
	var index := posmod(style,2)
	var key := "branch_style_"+str(index)
	if library==null or not library.has_meta(key): return null
	var meta: Variant=library.get_meta(key)
	if not meta is Dictionary: return null
	if meta.is_empty(): return {}
	if not library.get_item_list().has(2+index) or not meta.get("cells") is Dictionary or not meta.get("basis") is Basis: return null
	var mesh := library.get_item_mesh(2+index) as ArrayMesh
	if mesh==null or mesh.get_surface_count()!=1: return null
	Hybrid.init_materials()
	var species := "willow" if family.begins_with("willow_") else ("birch" if family.begins_with("birch_") else "")
	mesh.surface_set_material(0,Hybrid.bark_material if species.is_empty() else Hybrid.species_materials[species]["bark"])
	return {"cells":meta["cells"],"basis":meta["basis"],"mesh":mesh}

static func branch_data(family: String, style: int) -> Dictionary:
	var key := family+":"+str(posmod(style,2))
	if branch_cache.has(key): return branch_cache[key]
	var packed: Variant=packed_branch_data(family,style)
	if packed is Dictionary:
		packed_branch_hits+=1
		branch_cache[key]=packed
		return packed
	generated_branch_hits+=1
	return generate_branch_data(family,style)

static func generate_branch_data(family: String, style: int) -> Dictionary:
	var key := family+":"+str(posmod(style,2))
	var kept := fallen_cells(family)
	var original := Hybrid.read_source(family)
	var candidates: Dictionary = {}
	for row: Array in original["wood_voxels"]:
		var c := Vector3i(int(row[0]),int(row[1]),int(row[2]))
		if not kept.has(c): candidates[c]=true
	if candidates.is_empty():
		branch_cache[key]={}
		return {}
	var ordered: Array = candidates.keys()
	ordered.sort_custom(func(a: Vector3i,b: Vector3i): return a.x>b.x if a.x!=b.x else (a.z>b.z if a.z!=b.z else a.y>b.y))
	var best: Dictionary = {}
	var best_score := -INF
	var best_low := Vector3i.ZERO
	var best_high := Vector3i.ZERO
	# Sample distal tips at deterministic positions; choose a short slender
	# connected fragment, never a scaled trunk or disconnected voxel scatter.
	var trials := mini(12,ordered.size())
	for i: int in range(trials):
		var seed: Vector3i = ordered[posmod(floori(float(i)*ordered.size()/trials)+posmod(style,2)*maxi(1,floori(float(ordered.size())/7.0)),ordered.size())]
		var cells: Dictionary = {seed:true}
		var queue: Array[Vector3i] = [seed]
		var lo := seed
		var hi := seed
		var cursor := 0
		while cursor<queue.size() and cells.size()<64:
			var c := queue[cursor]
			cursor+=1
			for d: Vector3i in Hybrid.FACE_DIRS:
				var n := c+d
				if not candidates.has(n) or cells.has(n): continue
				var next_lo := Vector3i(mini(lo.x,n.x),mini(lo.y,n.y),mini(lo.z,n.z))
				var next_hi := Vector3i(maxi(hi.x,n.x),maxi(hi.y,n.y),maxi(hi.z,n.z))
				var span := next_hi-next_lo+Vector3i.ONE
				if maxi(span.x,maxi(span.y,span.z))>10 or mini(span.x,mini(span.y,span.z))>4: continue
				lo=next_lo
				hi=next_hi
				cells[n]=true
				queue.append(n)
				if cells.size()>=64: break
		var extent := hi-lo+Vector3i.ONE
		var length := maxi(extent.x,maxi(extent.y,extent.z))
		var thickness := mini(extent.x,mini(extent.y,extent.z))
		var score := float(length)*4.0-float(thickness)*2.5-float(cells.size())*0.035
		if score>best_score:
			best_score=score
			best=cells
			best_low=lo
			best_high=hi
	if best.size()<4:
		branch_cache[key]={}
		return {}
	var extent := best_high-best_low+Vector3i.ONE
	# The smallest dimension faces up, making the twig lie on its side.
	var pose := Basis.IDENTITY
	if extent.x<=extent.y and extent.x<=extent.z:
		pose=Basis(Vector3.FORWARD,PI*0.5)
	elif extent.y<=extent.z:
		pose=Basis(Vector3.RIGHT,PI*0.5)
	var mesh := Hybrid.build_wood(family,best)
	var result := {"cells":best,"mesh":mesh,"basis":pose}
	branch_cache[key]=result
	return result

static func branch_pose(data: Dictionary, turn: int) -> Transform3D:
	var base: Basis = data["basis"]
	var basis := Basis(Vector3.UP,posmod(turn,8)*PI/4.0)*base
	var mesh: Mesh = data["mesh"]
	var bounds: AABB = Transform3D(basis,Vector3.ZERO)*mesh.get_aabb()
	var middle := bounds.get_center()
	return Transform3D(basis,Vector3(-middle.x,-bounds.position.y+0.005,-middle.z))

## Project all corners of the source bounds to fit a square, padded capture.
static func frame(mesh: Mesh, direction: Vector3) -> Dictionary:
	return frame_bounds(mesh.get_aabb(),direction)

static func frame_bounds(bounds: AABB, direction: Vector3) -> Dictionary:
	var center := bounds.get_center()
	var basis := Basis.looking_at(-direction.normalized(), Vector3.UP)
	var half := 0.0
	for i: int in range(8):
		var p := basis.inverse() * (bounds.get_endpoint(i) - center)
		half = maxf(half, maxf(absf(p.x), absf(p.y)))
	return {"center": center, "basis": basis, "span": half * 2.24}

static func capture(host: Node, mesh: Mesh, direction: Vector3, light_basis: Basis, is_shadow: bool, resolution: int = SIZE, pose: Transform3D = Transform3D.IDENTITY, fixed_frame: Dictionary = {}) -> Dictionary:
	var host_ref: WeakRef = weakref(host)
	if not capture_host_alive(host_ref): return {}
	var fit := frame_bounds(pose*mesh.get_aabb(), direction)
	if not fixed_frame.is_empty():
		fit["span"]=float(fixed_frame["span"])
		fit["center"]=fixed_frame["center"]
	var vp := SubViewport.new()
	vp.size = Vector2i(resolution, resolution)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0, 0, 0, 0)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#e0dfca")
	env.environment.ambient_light_energy = BAKE_AMBIENT_ENERGY
	vp.add_child(env)
	var light := DirectionalLight3D.new()
	light.basis = light_basis
	light.light_color = Color("#fff0d5")
	light.light_energy = BAKE_SUN_ENERGY
	light.shadow_enabled = not is_shadow
	light.directional_shadow_max_distance = 24.0
	vp.add_child(light)
	var model := MeshInstance3D.new()
	model.mesh = mesh
	model.transform=pose
	vp.add_child(model)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(fit["span"])
	cam.far = 24.0
	vp.add_child(cam)
	var center: Vector3 = fit["center"]
	cam.position = center + direction.normalized() * 10.0
	cam.look_at(center, Vector3.UP)
	cam.current = true
	var vp_ref: WeakRef = weakref(vp)
	for frame: int in range(2):
		await RenderingServer.frame_post_draw
		var live := vp_ref.get_ref() as SubViewport
		if not capture_host_alive(host_ref) or not is_instance_valid(live):
			if is_instance_valid(live): live.queue_free()
			return {}
	var live_vp := vp_ref.get_ref() as SubViewport
	if not is_instance_valid(live_vp): return {}
	var img: Image = live_vp.get_texture().get_image()
	live_vp.queue_free()
	if img == null or img.is_empty():
		return {}
	img.convert(Image.FORMAT_RGBA8)
	var used := img.get_used_rect()
	var minimum := 6 if resolution<=AGE_SIZE else 20
	if used.size.x < minimum or used.size.y < minimum or used.position.x <= 0 or used.position.y <= 0 or used.end.x >= resolution or used.end.y >= resolution:
		return {}
	img.fix_alpha_edges()
	img.generate_mipmaps()
	var material := ShaderMaterial.new()
	material.shader = preload("res://voxel3d/voxel_tree_impostor.gdshader")
	material.set_shader_parameter("tree_image", ImageTexture.create_from_image(img))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * float(fit["span"])
	quad.material = material
	fit["mesh"] = quad
	fit["image"] = img
	return fit

# The existing visual CI job produces these textures from the approved source
# meshes. Export uses the exact same resources, so mobile need not read back a
# framebuffer or render tens of thousands of source triangles to create cards.
# Group by resolution: no padding, resampling, or duplicate GPU copies.
# A batch quad is unit-sized; per-family individual quads retain their size.
static func array_group(kind: String,resolution: int) -> String:
	return kind+":"+str(resolution)

static func make_array_group(key: String,images: Array[Image]) -> Texture2DArray:
	if OS.get_environment("TAMU_TREE_LEGACY_BATCH")=="1": return null
	var tex:=Texture2DArray.new()
	if tex.create_from_images(images)!=OK: return null
	var mat:=ShaderMaterial.new()
	mat.shader=preload("res://voxel3d/voxel_tree_array.gdshader")
	mat.set_shader_parameter("tree_images",tex)
	mat.set_shader_parameter("use_instance_layer",true)
	var quad:=QuadMesh.new()
	quad.size=Vector2.ONE
	quad.material=mat
	array_batch_meshes[key]=quad
	print("TAMU_TREE_ARRAY_PACKED ",key," layers=",images.size())
	return tex

# Opt-in shared material for GPU-rotated array shadow cards only. Color cards,
# source meshes and the non-array fallback retain their original shader.
static func gpu_shadow_material(mesh: Mesh) -> ShaderMaterial:
	var key:=mesh.get_instance_id()
	if gpu_shadow_materials.has(key): return gpu_shadow_materials[key]
	var quad:=mesh as QuadMesh
	var original:=quad.material as ShaderMaterial
	var mat:=ShaderMaterial.new()
	mat.shader=preload("res://voxel3d/voxel_tree_gpu_shadow.gdshader")
	mat.set_shader_parameter("tree_images",original.get_shader_parameter("tree_images"))
	apply_gpu_shadow_basis(mat)
	gpu_shadow_materials[key]=mat
	return mat

static func apply_gpu_shadow_basis(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("shadow_x",gpu_shadow_basis.x)
	mat.set_shader_parameter("shadow_y",gpu_shadow_basis.y)
	mat.set_shader_parameter("shadow_z",gpu_shadow_basis.z)

static func set_gpu_shadow_basis(basis: Basis) -> void:
	if gpu_shadow_basis==basis: return
	gpu_shadow_basis=basis
	for mat: ShaderMaterial in gpu_shadow_materials.values(): apply_gpu_shadow_basis(mat)

static func individual_material(img: Image,tex: Texture2DArray,layer: int) -> ShaderMaterial:
	var mat:=ShaderMaterial.new()
	if tex!=null:
		mat.shader=preload("res://voxel3d/voxel_tree_array.gdshader")
		mat.set_shader_parameter("tree_images",tex)
		mat.set_shader_parameter("individual_layer",float(layer))
	else:
		mat.shader=preload("res://voxel3d/voxel_tree_impostor.gdshader")
		mat.set_shader_parameter("tree_image",ImageTexture.create_from_image(img))
	return mat

static func load_packaged() -> bool:
	var loaded: Dictionary={}
	var groups: Dictionary={}
	var bounds_by_family: Dictionary={}
	var light_basis:=Basis.from_euler(BAKE_LIGHT*PI/180.0)
	array_batch_meshes.clear()
	gpu_shadow_materials.clear()
	last_light_factor=-1.0
	for family: String in BAKE_FAMILIES:
		bounds_by_family[family]=source(family)["full"].get_aabb() if family in Hybrid.VARIANTS else Hybrid.bounds(family)
		loaded[family]={}
		for kind: String in ["color","shadow"]:
			var key:=array_group(kind,bake_size(family,kind))
			if not groups.has(key): groups[key]=[]
			groups[key].append([family,kind])
	# Only one resolution group of CPU images is needed at a time on Android.
	for key: String in groups:
		var images: Array[Image]=[]
		var entries: Array=groups[key]
		for entry: Array in entries:
			var family: String=entry[0]; var kind: String=entry[1]
			var resolution:=bake_size(family,kind)
			var path:="res://voxel3d/baked/"+family+"-"+kind+".res"
			if not ResourceLoader.exists(path): array_batch_meshes.clear(); return false
			var img:=ResourceLoader.load(path,"Image",ResourceLoader.CACHE_MODE_IGNORE) as Image
			if img==null or img.is_empty() or img.get_size()!=Vector2i(resolution,resolution) or not img.has_mipmaps():
				array_batch_meshes.clear(); return false
			var used:=img.get_used_rect()
			var minimum:=6 if resolution==AGE_SIZE else 20
			if used.size.x<minimum or used.size.y<minimum or used.position.x<=0 or used.position.y<=0 or used.end.x>=resolution or used.end.y>=resolution:
				array_batch_meshes.clear(); return false
			images.append(img)
		var tex:=make_array_group(key,images)
		for layer: int in range(entries.size()):
			var family: String=entries[layer][0]; var kind: String=entries[layer][1]
			var fit:=frame_bounds(bounds_by_family[family],VIEW_DIR if kind=="color" else light_basis.z)
			var quad:=QuadMesh.new()
			quad.size=Vector2.ONE*float(fit["span"])
			quad.material=individual_material(images[layer],tex,layer)
			fit["mesh"]=quad
			if tex!=null:
				fit["array_key"]=key
				fit["array_layer"]=layer
			if not OS.has_feature("android"): fit["image"]=images[layer]
			loaded[family][kind]=fit
	baked=loaded
	bake_origin="packaged"
	print("TAMU_TREE_PACKAGED_OK")
	return true

# Runtime bake fallback uses the original individual textures until all
# captures complete. Swap to the same arrays, then release old materials.
static func group_runtime_bakes() -> void:
	var groups: Dictionary={}
	array_batch_meshes.clear()
	gpu_shadow_materials.clear()
	last_light_factor=-1.0
	for family: String in baked:
		for kind: String in ["color","shadow"]:
			var key:=array_group(kind,bake_size(family,kind))
			if not groups.has(key): groups[key]=[]
			groups[key].append([family,kind])
	for key: String in groups:
		var entries: Array=groups[key]
		var images: Array[Image]=[]
		for entry: Array in entries: images.append(baked[entry[0]][entry[1]]["image"])
		var tex:=make_array_group(key,images)
		if tex==null: continue
		for layer: int in range(entries.size()):
			var fit: Dictionary=baked[entries[layer][0]][entries[layer][1]]
			var quad: QuadMesh=fit["mesh"]
			quad.material=individual_material(images[layer],tex,layer)
			fit["array_key"]=key
			fit["array_layer"]=layer
	if OS.has_feature("android"):
		for pair: Dictionary in baked.values():
			for kind: String in ["color","shadow"]: pair[kind].erase("image")

static func has_array_pair(family: String) -> bool:
	return baked.has(family) and baked[family]["color"].has("array_key") and baked[family]["shadow"].has("array_key")

static func batch_key(family: String,sector: Vector2i) -> String:
	if has_array_pair(family):
		return str(baked[family]["color"]["array_key"])+":"+str(baked[family]["shadow"]["array_key"])+":"+str(sector)
	return family+":"+str(sector)

static func batch_mesh(family: String,kind: String) -> Mesh:
	if has_array_pair(family): return array_batch_meshes[baked[family][kind]["array_key"]]
	return baked[family][kind]["mesh"]

static func capture_host_alive(host_ref: WeakRef) -> bool:
	var node := host_ref.get_ref() as Node
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()

## Called once from the persistent game node; headless tests use source meshes.
static func prepare(host: Node) -> bool:
	var host_ref: WeakRef = weakref(host)
	if not capture_host_alive(host_ref): return false
	if baked.size() == BAKE_FAMILIES.size():
		return await prepare_wood_if_requested(host)
	if load_packaged():
		return await prepare_wood_if_requested(host)
	var light_basis := Basis.from_euler(BAKE_LIGHT * PI / 180.0)
	for family: String in BAKE_FAMILIES:
		var resolution := bake_size(family)
		var mesh: Mesh = source(family)["full"] if sources.has(family) or family in Hybrid.VARIANTS else Hybrid.source(family)["full"]
		var color := await capture(host, mesh, VIEW_DIR, light_basis, false,resolution)
		# Cancel a destroyed game without clearing the replacement game's shared bake cache.
		if not capture_host_alive(host_ref): return false
		var shadow := await capture(host, mesh, light_basis.z, light_basis, true,bake_size(family,"shadow"))
		if not capture_host_alive(host_ref): return false
		if not sources.has(family): Hybrid.cache.erase(family)
		if color.is_empty() or shadow.is_empty():
			baked.clear()
			push_warning("TAMU_TREE_BAKE_FAILED " + family + "; using actual voxel mesh")
			return false
		baked[family] = {"color": color, "shadow": shadow}
		print("TAMU_TREE_BAKE_OK ", family)
	group_runtime_bakes()
	bake_origin = "runtime"
	return await prepare_wood_if_requested(host)

static func install(root: Node3D) -> void:
	var family := str(root.get_meta("voxel_tree_v2", ""))
	if not baked.has(family) or root.has_node("VoxelImpostor"):
		return
	for kind: String in ["color", "shadow"]:
		var data: Dictionary = baked[family][kind]
		var node := MeshInstance3D.new()
		node.name = "VoxelImpostor" if kind == "color" else "VoxelShadow"
		node.mesh = data["mesh"]
		node.position = data["center"]
		node.basis = data["basis"]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kind == "color" else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		root.add_child(node)
	set_occluded(root, bool(root.get_meta("voxel_canopy_hidden", false)))

static func set_occluded(root: Node3D, hidden: bool) -> void:
	root.set_meta("voxel_canopy_hidden", hidden)
	var card := root.get_node_or_null("VoxelImpostor") as MeshInstance3D
	var shadow := root.get_node_or_null("VoxelShadow") as MeshInstance3D
	var wood := root.get_node("VoxelWood") as MeshInstance3D
	var crown := root.get_node("VoxelFoliage") as MeshInstance3D
	var pilot:=root.get_node_or_null("NorthernPilot") as MeshInstance3D
	if pilot!=null:
		# Native source trunk survives occlusion; the same full mesh casts the
		# same shadow. No alternate old tree and no double-cast wood shadow.
		if card!=null and card.visible: card.hide()
		if shadow!=null and shadow.visible: shadow.hide()
		for name: String in ["VoxelWoodImpostor","VoxelWoodShadow"]:
			var old:=root.get_node_or_null(name) as Node3D
			if old!=null and old.visible: old.hide()
		active_wood_shadows.erase(root.get_instance_id())
		if wood.visible: wood.hide()
		if crown.visible: crown.hide()
		var stem:=root.get_node("NorthernWood") as MeshInstance3D
		if stem.visible!=hidden: stem.visible=hidden
		var casting:=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if hidden else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if pilot.cast_shadow!=casting: pilot.cast_shadow=casting
		var visible_now:=hidden or not bool(root.get_meta("northern_batched",false))
		if pilot.visible!=visible_now: pilot.visible=visible_now
		return
	if card == null:
		wood.visible = true
		crown.visible = not hidden
		return
	var individual := not bool(root.get_meta("voxel_batched",false))
	card.visible = individual and not hidden
	shadow.visible = individual and not hidden
	var family:=str(root.get_meta("voxel_tree_v2"))
	var use_wood_card:=hidden and wood_impostor_enabled
	if use_wood_card and wood_lazy:
		use_wood_card=ensure_wood_family(family,wood.mesh.get_aabb())
	else: use_wood_card=use_wood_card and wood_baked.has(family)
	if use_wood_card: install_wood_cards(root)
	var wood_card:=root.get_node_or_null("VoxelWoodImpostor") as MeshInstance3D
	var wood_shadow:=root.get_node_or_null("VoxelWoodShadow") as MeshInstance3D
	if is_instance_valid(wood_card) and is_instance_valid(wood_shadow):
		wood_card.visible=use_wood_card
		wood_shadow.visible=use_wood_card
		if use_wood_card:
			if wood_light_ready: wood_shadow.global_basis=wood_light_basis
			var mat:=wood_card.mesh.material as ShaderMaterial
			mat.set_shader_parameter("light_factor",clampf(last_light_factor,0.4,1.0) if last_light_factor>=0.0 else 1.0)
			active_wood_shadows[root.get_instance_id()]=weakref(wood_shadow)
		else:
			active_wood_shadows.erase(root.get_instance_id())
			if wood_lazy:
				wood_card.mesh=null
				wood_shadow.mesh=null
				trim_wood_cache()
	else: use_wood_card=false
	wood.visible = hidden and not use_wood_card
	crown.visible = false

## Fixed-view baked lighting is approximated with a shared day/night tint.
## The light-facing shadow silhouette rotates with the sun; its baked shape is fixed.
static func set_lighting(daylight: float) -> void:
	var factor:=clampf(0.40 + daylight * 0.60, 0.40, 1.0)
	if factor==last_light_factor: return
	last_light_factor=factor
	for key: String in array_batch_meshes:
		if key.begins_with("color:"):
			var shared_quad: QuadMesh=array_batch_meshes[key]
			shared_quad.material.set_shader_parameter("light_factor",factor)
	for data: Dictionary in baked.values():
		var quad: QuadMesh = data["color"]["mesh"]
		var material := quad.material as ShaderMaterial
		material.set_shader_parameter("light_factor",factor)
	# Only materials for the small currently occluded set require a tint write.
	var touched: Dictionary={}
	for id: int in active_wood_shadows.keys():
		var shadow: Variant=active_wood_shadows[id].get_ref()
		if not is_instance_valid(shadow):
			active_wood_shadows.erase(id); continue
		var card: MeshInstance3D=shadow.get_parent().get_node("VoxelWoodImpostor")
		var mat: ShaderMaterial=card.mesh.material
		if touched.has(mat.get_instance_id()): continue
		touched[mat.get_instance_id()]=true
		mat.set_shader_parameter("light_factor",factor)

# The first 256px mature trial softened fine branches at 14m zoom.
# Higher resolution is limited to occlusion-only resources; the full canopy
# resources and their approved filtering remain unchanged.
static func wood_bake_size(family: String,kind: String) -> int:
	var small:=family.ends_with("_age0") or family.ends_with("_age1")
	if kind=="wood_shadow": return 128 if small else 256
	return 256 if small else 512

static func load_wood_fit(family: String,kind: String,bounds: AABB) -> Dictionary:
	var direction:=Basis.from_euler(BAKE_LIGHT*PI/180.0).z if kind=="wood_shadow" else VIEW_DIR
	var resolution:=wood_bake_size(family,kind)
	var path:="res://voxel3d/baked/"+family+"-"+kind+".res"
	if not ResourceLoader.exists(path): return {}
	var pixels:=ResourceLoader.load(path,"Image",ResourceLoader.CACHE_MODE_IGNORE) as Image
	if pixels==null or pixels.is_empty() or pixels.get_size()!=Vector2i(resolution,resolution) or not pixels.has_mipmaps(): return {}
	var used:=pixels.get_used_rect()
	if used.size.x<6 or used.size.y<6 or used.position.x<=0 or used.position.y<=0 or used.end.x>=resolution or used.end.y>=resolution: return {}
	var fit:=frame_bounds(bounds,direction)
	var quad:=QuadMesh.new()
	quad.size=Vector2.ONE*float(fit["span"])
	quad.material=individual_material(pixels,null,0)
	fit["mesh"]=quad
	if not wood_lazy and not OS.has_feature("android"): fit["image"]=pixels
	return fit

# In normal packaged play, do not allocate all 160 images at startup.
# Keep up to eight recent families plus any that are actually visible.
static func ensure_wood_family(family: String,bounds: AABB) -> bool:
	if not wood_baked.has(family):
		var pair: Dictionary={}
		for kind: String in ["wood_color","wood_shadow"]:
			var fit:=load_wood_fit(family,kind,bounds)
			if fit.is_empty(): return false
			pair[kind]=fit
		wood_baked[family]=pair
	wood_recent.erase(family)
	wood_recent.append(family)
	trim_wood_cache(family)
	return true

static func trim_wood_cache(keep: String="") -> void:
	if not wood_lazy: return
	var active: Dictionary={}
	for id: int in active_wood_shadows.keys():
		var node: Variant=active_wood_shadows[id].get_ref()
		if not is_instance_valid(node):
			active_wood_shadows.erase(id); continue
		active[str(node.get_parent().get_meta("voxel_tree_v2"))]=true
	for family: String in wood_recent.duplicate():
		if wood_baked.size()<=WOOD_CACHE_LIMIT: break
		if family==keep or active.has(family): continue
		wood_baked.erase(family)
		wood_recent.erase(family)

static func prepare_wood_if_requested(host: Node) -> bool:
	var host_ref: WeakRef = weakref(host)
	if not capture_host_alive(host_ref): return false
	var review:=OS.get_environment("TAMU_WOOD_IMPOSTOR_BAKE")=="1"
	if not review:
		wood_lazy=ResourceLoader.exists("res://voxel3d/baked/"+str(BAKE_FAMILIES[0])+"-wood_color.res")
		return true
	wood_lazy=false
	if wood_baked.size()==BAKE_FAMILIES.size(): return true
	var loaded: Dictionary={}
	var light_basis:=Basis.from_euler(BAKE_LIGHT*PI/180.0)
	var packaged:=ResourceLoader.exists("res://voxel3d/baked/"+str(BAKE_FAMILIES[0])+"-wood_color.res")
	if OS.get_environment("TAMU_REQUIRE_PACKAGED")=="1" and not packaged: return false
	for family: String in BAKE_FAMILIES:
		loaded[family]={}
		var bounds:=Hybrid.wood_bounds(family)
		for kind: String in ["wood_color","wood_shadow"]:
			var is_shadow:=kind=="wood_shadow"
			var direction:=light_basis.z if is_shadow else VIEW_DIR
			var resolution:=wood_bake_size(family,kind)
			var fit: Dictionary
			if packaged:
				fit=load_wood_fit(family,kind,bounds)
				if fit.is_empty(): return false
			else:
				var had_source:=sources.has(family)
				var had_hybrid:=Hybrid.cache.has(family)
				var mesh: Mesh=source(family)["wood"]
				# The packed and runtime routes must use exactly the same frame.
				if not mesh.get_aabb().is_equal_approx(bounds):
					push_error("TAMU_WOOD_BOUNDS_MISMATCH "+family)
					return false
				fit=await capture(host,mesh,direction,light_basis,is_shadow,resolution)
				if not capture_host_alive(host_ref): return false
				if not had_source: sources.erase(family)
				if not had_hybrid: Hybrid.cache.erase(family)
				if fit.is_empty():
					push_error("TAMU_WOOD_CAPTURE_FAILED "+family+" "+kind)
					return false
			if OS.has_feature("android"): fit.erase("image")
			loaded[family][kind]=fit
	wood_baked=loaded
	print("TAMU_WOOD_IMPOSTORS_READY ",wood_baked.size()," packaged=",packaged)
	return true

# Allocate two individual cards only when this tree first hides its canopy.
# The normal full-tree MultiMesh, collision and authored mesh remain untouched.
static func install_wood_cards(root: Node3D) -> void:
	var family:=str(root.get_meta("voxel_tree_v2"))
	if not wood_baked.has(family): return
	for kind: String in ["wood_color","wood_shadow"]:
		var data: Dictionary=wood_baked[family][kind]
		var name:="VoxelWoodImpostor" if kind=="wood_color" else "VoxelWoodShadow"
		var node:=root.get_node_or_null(name) as MeshInstance3D
		if node==null:
			node=MeshInstance3D.new()
			node.name=name
			node.visible=false
			node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kind=="wood_color" else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			root.add_child(node)
		node.mesh=data["mesh"]
		node.position=data["center"]
		node.basis=data["basis"]

static func set_wood_shadow_basis(basis: Basis) -> void:
	if wood_light_ready and wood_light_basis==basis: return
	wood_light_basis=basis
	wood_light_ready=true
	for id: int in active_wood_shadows.keys():
		var node: Variant=active_wood_shadows[id].get_ref()
		if not is_instance_valid(node):
			active_wood_shadows.erase(id); continue
		node.global_basis=basis

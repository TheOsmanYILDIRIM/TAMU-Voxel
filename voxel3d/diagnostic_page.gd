extends "res://voxel3d/world.gd"
# Diagnostic-only: resource identity and occupancy survive without old tree
# mesh, source generation, collision shape, impostor or fallback.
var native_root: Node3D
var native_count:=0
var native_groups:=0
var plants_requested:=false
var plants_ready:=true
var plants_shadow:=true

func spawn_object(id: String,kind: String,p: Vector2i,block: bool=true,family_override: String="") -> StaticBody3D:
	if kind!="tree": return super.spawn_object(id,kind,p,block,family_override)
	var body:=StaticBody3D.new()
	body.collision_layer=0
	body.collision_mask=0
	var former: String=["oak","pine","autumn","young","old"][posmod(p.x*17+p.y*11,5)]
	if p==Vector2i(2,0): former="oak"
	if family_override in VoxelTrees.FAMILIES: former=family_override
	var family: String={"pine":"pine","young":"pine","oak":"oak","autumn":"birch","old":"willow","willow":"willow","birch":"birch"}[former]
	body.set_meta("id",id)
	body.set_meta("kind","tree")
	body.set_meta("cell",p)
	body.set_meta("tree_family",family)
	body.set_meta("voxel_tree_v2",VoxelTrees.Hybrid.variant(p,family))
	objects_root.add_child(body)
	body.position=center(p)
	objects[id]=body
	object_revision+=1
	if block: occupied[p]=id
	return body

func native_trees(on: bool) -> bool:
	if is_instance_valid(native_root): native_root.free()
	native_root=null
	native_count=0
	native_groups=0
	if not on: return true
	if not VoxelTrees.prepare_northern(): return false
	native_root=Node3D.new()
	native_root.name="NativeTreesOnly"
	add_child(native_root)
	var groups: Dictionary={}
	for body: Node3D in objects.values():
		if not is_instance_valid(body) or not body.has_meta("voxel_tree_v2"): continue
		var family:=str(body.get_meta("voxel_tree_v2"))
		if not VoxelTrees.northern_family(family): continue
		var tile:=Vector2i(floori(body.position.x/16.0),floori(body.position.z/16.0))
		var key:=family+":"+str(tile)
		if not groups.has(key): groups[key]={"family":family,"transforms":[]}
		groups[key].transforms.append(body.transform)
		native_count+=1
	for row: Dictionary in groups.values():
		var mesh:=VoxelTrees.northern_library.get_item_mesh(VoxelTrees.northern_library.find_item_by_name(row.family))
		if row.transforms.size()==1:
			var node:=MeshInstance3D.new()
			node.mesh=mesh
			native_root.add_child(node)
			node.transform=row.transforms[0]
		else:
			var mm:=MultiMesh.new()
			mm.transform_format=MultiMesh.TRANSFORM_3D
			mm.mesh=mesh
			mm.instance_count=row.transforms.size()
			for i: int in range(mm.instance_count): mm.set_instance_transform(i,row.transforms[i])
			var batch:=MultiMeshInstance3D.new()
			batch.multimesh=mm
			native_root.add_child(batch)
		native_groups+=1
	return true

func set_plants(on: bool) -> void:
	if on==plants_requested: return
	plants_requested=on
	if on:
		plants_ready=false
		rebuild_decor(Vector2i(999,999),0,true)
	else:
		if is_instance_valid(decor_root): decor_root.free()
		if is_instance_valid(vegetation): vegetation.free()
		decor_root=null
		vegetation=null
		decor_build_batches.clear()
		decor_build_keys.clear()
		decor_build_pending=false
		decoration_count=0
		decoration_base_count=0
		plants_ready=true

func advance_plants() -> void:
	if not plants_requested or plants_ready: return
	plants_ready=advance_decor_build()
	if not plants_shadow: set_plant_shadows(false)

func set_plant_shadows(on: bool) -> void:
	plants_shadow=on
	if is_instance_valid(vegetation):
		for row: Dictionary in vegetation.batches.values():
			if is_instance_valid(row.shadows): row.shadows.visible=on

func stop_diagnostic_nav() -> void:
	if nav_index_job!=null:
		nav_index_job.cancel()
		nav_index_job.thread.wait_to_finish()
		nav_index_job=null
	for row: Dictionary in nav_jobs.values(): row.job.cancel()
	for row: Dictionary in nav_jobs.values(): row.job.thread.wait_to_finish()
	nav_jobs.clear()
	nav_pending.clear()
	nav_results.clear()
	nav_index.clear()
	nav_snapshot.clear()
	nav_peers.clear()
	mob_step_reservations.clear()
	nav_index_attempted=-1

func missing_trees() -> Array:
	var missing: Array=[]
	for id: String in objects:
		var body: Node3D=objects[id]
		if body.has_meta("voxel_tree_v2") and not VoxelTrees.northern_family(str(body.get_meta("voxel_tree_v2"))):
			missing.append({"id":id,"variant":str(body.get_meta("voxel_tree_v2"))})
	for slot: int in range(4):
		missing.append({"id":"surface:fallen_tree:"+str(slot),"reason":"slot omitted; old footprint not generated"})
	return missing

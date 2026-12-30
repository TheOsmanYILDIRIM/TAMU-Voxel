extends SceneTree
# Offline build-time normalization only. No runtime scaling or generated variant geometry.
const Trees=preload("res://voxel3d/voxel_trees.gd")
const ASSET="res://voxel3d/data/northern_forest/northern_tree_preview.glb"
var failures:=0
func _initialize() -> void: call_deferred("run")
func check(ok: bool,why: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+why)
# Source UV islands from the pinned GLB (pixel coordinates in the exact 512 atlas).
# Each triangle belongs entirely to one authored island; no vertex, UV, normal,
# or texture is modified by the partition. Pine upper brown branch island is wood.
func is_wood(species: String, uv: Vector2) -> bool:
	var p:=uv*512.0
	match species:
		"oak": return p.y>35.0 and p.y<45.0
		"pine": return (p.x>70.0 and p.x<75.0 and p.y>53.0 and p.y<58.0) or (p.x>293.0 and p.x<299.0 and p.y>4.0 and p.y<12.0)
		"birch": return p.y>35.0 and p.y<43.0
	return false

func subset(arrays: Array, indices: PackedInt32Array, material: Material, full: ArrayMesh) -> ArrayMesh:
	# Keep source index winding and exact vertex attributes, compact unused vertices.
	var verts: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var tangents: PackedFloat32Array=arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT]!=null else PackedFloat32Array()
	var result: Array=[]
	result.resize(Mesh.ARRAY_MAX)
	var v:=PackedVector3Array()
	var n:=PackedVector3Array()
	var tex:=PackedVector2Array()
	var tan:=PackedFloat32Array()
	var ind:=PackedInt32Array()
	var remap: Dictionary={}
	for original: int in indices:
		if not remap.has(original):
			remap[original]=v.size()
			v.append(verts[original])
			n.append(norms[original])
			tex.append(uv[original])
			if not tangents.is_empty():
				for k: int in range(4): tan.append(tangents[original*4+k])
		ind.append(int(remap[original]))
	result[Mesh.ARRAY_VERTEX]=v
	result[Mesh.ARRAY_NORMAL]=n
	result[Mesh.ARRAY_TEX_UV]=tex
	result[Mesh.ARRAY_INDEX]=ind
	if not tan.is_empty(): result[Mesh.ARRAY_TANGENT]=tan
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,result)
	mesh.surface_set_material(0,material)
	# Godot packs normals/tangents on upload. Compare both emitted surfaces
	# (same raw attributes, same engine encoding), not packed vs raw normals.
	var reference:=full.surface_get_arrays(0)
	var rv: PackedVector3Array=reference[Mesh.ARRAY_VERTEX]
	var rn: PackedVector3Array=reference[Mesh.ARRAY_NORMAL]
	var ru: PackedVector2Array=reference[Mesh.ARRAY_TEX_UV]
	var rt: PackedFloat32Array=reference[Mesh.ARRAY_TANGENT] if reference[Mesh.ARRAY_TANGENT]!=null else PackedFloat32Array()
	var emitted:=mesh.surface_get_arrays(0)
	var ei: PackedInt32Array=emitted[Mesh.ARRAY_INDEX]
	var ev: PackedVector3Array=emitted[Mesh.ARRAY_VERTEX]
	var en: PackedVector3Array=emitted[Mesh.ARRAY_NORMAL]
	var eu: PackedVector2Array=emitted[Mesh.ARRAY_TEX_UV]
	check(ei.size()==indices.size(),"subset triangle count")
	var et: PackedFloat32Array=emitted[Mesh.ARRAY_TANGENT] if emitted[Mesh.ARRAY_TANGENT]!=null else PackedFloat32Array()
	check(et.is_empty()==rt.is_empty(),"same tangent availability")
	for i: int in range(ei.size()):
		var o:=indices[i]
		var e:=ei[i]
		check(ev[e]==rv[o] and ev[e]==verts[o],"exact position parity")
		check(en[e]==rn[o],"exact encoded normal parity")
		check(eu[e]==ru[o] and eu[e]==uv[o],"exact UV parity")
		if not rt.is_empty() and not et.is_empty():
			for j: int in range(4): check(et[e*4+j]==rt[o*4+j],"exact encoded tangent parity")
	return mesh

func run() -> void:
	var source:=load(ASSET) as PackedScene
	check(source!=null,"exact pilot GLB imported")
	if source==null:
		quit(1)
		return
	var scene:=source.instantiate() as Node3D
	root.add_child(scene)
	var parts: Dictionary={}
	var shared: StandardMaterial3D
	var atlas: PackedByteArray
	for species: String in ["oak","pine","birch"]:
		var model:=scene.find_child(species+"_adult_preview",true,false) as Node3D
		check(model!=null,"model "+species)
		if model==null: continue
		var children:=model.find_children("*","MeshInstance3D",true,false)
		check(children.size()==1,"one authored mesh "+species)
		if children.size()!=1: continue
		var mi:=children[0] as MeshInstance3D
		check(mi.mesh.get_surface_count()==1,"single material "+species)
		var mat:=mi.mesh.surface_get_material(0) as StandardMaterial3D
		check(mat!=null and mat.albedo_texture!=null and mat.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED,"opaque authored atlas")
		if mat==null or mat.albedo_texture==null: continue
		var image:=mat.albedo_texture.get_image()
		if image.is_compressed(): image.decompress()
		check(image.get_size()==Vector2i(512,512),"original atlas dimensions")
		if shared==null:
			atlas=image.get_data()
			shared=mat.duplicate() as StandardMaterial3D
			shared.albedo_texture=ImageTexture.create_from_image(image)
		else:
			check(atlas==image.get_data() and shared.albedo_color==mat.albedo_color and shared.roughness==mat.roughness and shared.metallic==mat.metallic and shared.cull_mode==mat.cull_mode,"identical authored atlas and material "+species)
		var data:=mi.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array=data[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array=data[Mesh.ARRAY_NORMAL]
		var transform:=Transform3D(Basis.IDENTITY,-model.global_position)*mi.global_transform
		var basis:=transform.basis.inverse().transposed()
		var bounds:=AABB(transform*vertices[0],Vector3.ZERO)
		for i: int in range(vertices.size()):
			vertices[i]=transform*vertices[i]
			normals[i]=(basis*normals[i]).normalized()
			bounds=bounds.expand(vertices[i])
		data[Mesh.ARRAY_VERTEX]=vertices
		data[Mesh.ARRAY_NORMAL]=normals
		if data[Mesh.ARRAY_TANGENT]!=null:
			var tangents: PackedFloat32Array=data[Mesh.ARRAY_TANGENT]
			for i: int in range(0,tangents.size(),4):
				var tangent: Vector3=(transform.basis*Vector3(tangents[i],tangents[i+1],tangents[i+2])).normalized()
				tangents[i]=tangent.x; tangents[i+1]=tangent.y; tangents[i+2]=tangent.z
			data[Mesh.ARRAY_TANGENT]=tangents
		parts[species]={"arrays":data,"bounds":bounds}
	var library:=MeshLibrary.new()
	var info: Dictionary={}
	for family: String in Trees.BAKE_FAMILIES:
		if not Trees.northern_family(family): continue
		var species:=family.split("_")[0]
		if not parts.has(species): continue
		var old: AABB=Trees.source(family).full.get_aabb()
		var part: Dictionary=parts[species]
		var bounds: AABB=part.bounds
		var scale_factor:=old.end.y/bounds.size.y
		var arrays: Array=part.arrays.duplicate(true)
		var verts: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		for i: int in range(verts.size()): verts[i]=(verts[i]-Vector3(0,bounds.position.y,0))*scale_factor
		arrays[Mesh.ARRAY_VERTEX]=verts
		var mesh:=ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(0,shared)
		var full_indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
		var uv: PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
		var wood_indices:=PackedInt32Array()
		var crown_indices:=PackedInt32Array()
		var crown_bounds:=AABB()
		var first_crown:=true
		for i: int in range(0,full_indices.size(),3):
			var woody:=is_wood(species,uv[full_indices[i]])
			for k: int in range(3):
				var idx:=full_indices[i+k]
				check(is_wood(species,uv[idx])==woody,"authored island triangle uniformity "+family)
				if woody: wood_indices.append(idx)
				else:
					crown_indices.append(idx)
					if first_crown:
						crown_bounds=AABB(verts[idx],Vector3.ZERO)
						first_crown=false
					else: crown_bounds=crown_bounds.expand(verts[idx])
		var expected: int={"oak":90,"pine":215,"birch":202}[species]
		check(wood_indices.size()==expected*3 and wood_indices.size()+crown_indices.size()==full_indices.size(),"exact pinned wood/crown triangle coverage "+family)
		var wood_mesh:=subset(arrays,wood_indices,shared,mesh)
		check(absf(wood_mesh.get_aabb().position.y)<0.0001,"same native base pivot "+family)
		mesh.set_meta("northern_crown_bounds",crown_bounds)
		var fit:=mesh.get_aabb()
		check(absf(fit.position.y)<0.0001 and absf(fit.end.y-old.end.y)<0.0001,"original physical height and base "+family)
		var item:=library.get_last_unused_item_id()
		library.create_item(item)
		library.set_item_name(item,family)
		library.set_item_mesh(item,mesh)
		var wood_item:=library.get_last_unused_item_id()
		library.create_item(wood_item)
		library.set_item_name(wood_item,family+":wood")
		library.set_item_mesh(wood_item,wood_mesh)
		var indices:=mesh.surface_get_array_index_len(0)
		info[family]={"source":species,"old_bounds":str(old),"new_bounds":str(fit),"uniform_offline_factor":scale_factor,"triangles":(indices if indices>0 else mesh.surface_get_array_len(0))/3,"wood_triangles":wood_indices.size()/3,"crown_triangles":crown_indices.size()/3,"crown_bounds":str(crown_bounds)}
	check(library.get_item_list().size()==30,"15 existing adult IDs with exact full and wood subsets")
	if failures==0:
		DirAccess.make_dir_recursive_absolute("res://voxel3d/baked")
		check(ResourceSaver.save(library,Trees.NORTHERN_PATH,ResourceSaver.FLAG_COMPRESS)==OK,"offline mesh library saved")
	print("NORTHERN_BAKE_REPORT ",JSON.stringify(info))
	print("NORTHERN_BAKE_FAILURES=",failures)
	scene.free()
	quit(0 if failures==0 else 1)

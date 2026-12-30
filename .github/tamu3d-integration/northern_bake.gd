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
		var fit:=mesh.get_aabb()
		check(absf(fit.position.y)<0.0001 and absf(fit.end.y-old.end.y)<0.0001,"original physical height and base "+family)
		var item:=library.get_last_unused_item_id()
		library.create_item(item)
		library.set_item_name(item,family)
		library.set_item_mesh(item,mesh)
		var indices:=mesh.surface_get_array_index_len(0)
		info[family]={"source":species,"old_bounds":str(old),"new_bounds":str(fit),"uniform_offline_factor":scale_factor,"triangles":(indices if indices>0 else mesh.surface_get_array_len(0))/3}
	check(library.get_item_list().size()==15,"15 existing adult IDs, three shapes")
	if failures==0:
		DirAccess.make_dir_recursive_absolute("res://voxel3d/baked")
		check(ResourceSaver.save(library,Trees.NORTHERN_PATH,ResourceSaver.FLAG_COMPRESS)==OK,"offline mesh library saved")
	print("NORTHERN_BAKE_REPORT ",JSON.stringify(info))
	print("NORTHERN_BAKE_FAILURES=",failures)
	scene.free()
	quit(0 if failures==0 else 1)

extends RefCounted
## A01/A02 active hybrid trees: authored 5cm wood and two crossed cards per cluster.
const VARIANTS := ["oak_hybrid_06","oak_hybrid_07","oak_hybrid_08","oak_hybrid_09","oak_hybrid_10","pine_hybrid_01","pine_hybrid_02","pine_hybrid_03","pine_hybrid_04","pine_hybrid_05"]
const OAK_VARIANTS := ["oak_hybrid_06","oak_hybrid_07","oak_hybrid_08","oak_hybrid_09","oak_hybrid_10"]
const PINE_VARIANTS := ["pine_hybrid_01","pine_hybrid_02","pine_hybrid_03","pine_hybrid_04","pine_hybrid_05"]
const AGE_VARIANTS := ["willow_01_age0","willow_01_age1","willow_01_age2","willow_01_age3","willow_02_age0","willow_02_age1","willow_02_age2","willow_02_age3","willow_03_age0","willow_03_age1","willow_03_age2","willow_03_age3","willow_04_age0","willow_04_age1","willow_04_age2","willow_04_age3","willow_05_age0","willow_05_age1","willow_05_age2","willow_05_age3","birch_01_age0","birch_01_age1","birch_01_age2","birch_01_age3","birch_02_age0","birch_02_age1","birch_02_age2","birch_02_age3","birch_03_age0","birch_03_age1","birch_03_age2","birch_03_age3","birch_04_age0","birch_04_age1","birch_04_age2","birch_04_age3","birch_05_age0","birch_05_age1","birch_05_age2","birch_05_age3","oak_01_age0","oak_01_age1","oak_01_age3","oak_02_age0","oak_02_age1","oak_02_age3","oak_03_age0","oak_03_age1","oak_03_age3","oak_04_age0","oak_04_age1","oak_04_age3","oak_05_age0","oak_05_age1","oak_05_age3","pine_01_age0","pine_01_age1","pine_01_age3","pine_02_age0","pine_02_age1","pine_02_age3","pine_03_age0","pine_03_age1","pine_03_age3","pine_04_age0","pine_04_age1","pine_04_age3","pine_05_age0","pine_05_age1","pine_05_age3"]
const ALL_VARIANTS := ["oak_hybrid_06","oak_hybrid_07","oak_hybrid_08","oak_hybrid_09","oak_hybrid_10","pine_hybrid_01","pine_hybrid_02","pine_hybrid_03","pine_hybrid_04","pine_hybrid_05","willow_01_age0","willow_01_age1","willow_01_age2","willow_01_age3","willow_02_age0","willow_02_age1","willow_02_age2","willow_02_age3","willow_03_age0","willow_03_age1","willow_03_age2","willow_03_age3","willow_04_age0","willow_04_age1","willow_04_age2","willow_04_age3","willow_05_age0","willow_05_age1","willow_05_age2","willow_05_age3","birch_01_age0","birch_01_age1","birch_01_age2","birch_01_age3","birch_02_age0","birch_02_age1","birch_02_age2","birch_02_age3","birch_03_age0","birch_03_age1","birch_03_age2","birch_03_age3","birch_04_age0","birch_04_age1","birch_04_age2","birch_04_age3","birch_05_age0","birch_05_age1","birch_05_age2","birch_05_age3","oak_01_age0","oak_01_age1","oak_01_age3","oak_02_age0","oak_02_age1","oak_02_age3","oak_03_age0","oak_03_age1","oak_03_age3","oak_04_age0","oak_04_age1","oak_04_age3","oak_05_age0","oak_05_age1","oak_05_age3","pine_01_age0","pine_01_age1","pine_01_age3","pine_02_age0","pine_02_age1","pine_02_age3","pine_03_age0","pine_03_age1","pine_03_age3","pine_04_age0","pine_04_age1","pine_04_age3","pine_05_age0","pine_05_age1","pine_05_age3"]
const UNIT := 0.05
const FACE_DIRS := [Vector3i(1,0,0),Vector3i(-1,0,0),Vector3i(0,1,0),Vector3i(0,-1,0),Vector3i(0,0,1),Vector3i(0,0,-1)]
const FACE_POINTS := [
	[Vector3(1,0,0),Vector3(1,1,0),Vector3(1,1,1),Vector3(1,0,1)],
	[Vector3(0,1,0),Vector3(0,0,0),Vector3(0,0,1),Vector3(0,1,1)],
	[Vector3(1,1,0),Vector3(0,1,0),Vector3(0,1,1),Vector3(1,1,1)],
	[Vector3(0,0,0),Vector3(1,0,0),Vector3(1,0,1),Vector3(0,0,1)],
	[Vector3(0,0,1),Vector3(1,0,1),Vector3(1,1,1),Vector3(0,1,1)],
	[Vector3(0,1,0),Vector3(1,1,0),Vector3(1,0,0),Vector3(0,0,0)]
]
static var cache: Dictionary = {}
static var bark_material: StandardMaterial3D
static var leaf_material: StandardMaterial3D
static var pine_leaf_material: StandardMaterial3D
static var species_materials: Dictionary = {}

static func variant(cell: Vector2i, family: String = "oak") -> String:
	if family in ["willow","birch","oak","pine"]:
		if family=="oak" and cell==Vector2i(2,0): return OAK_VARIANTS[0]
		# Independent deterministic age and variant; age is a visual stage, not a new species.
		var v := 1 + posmod(cell.x*31+cell.y*47,5)
		var stage_roll := posmod(cell.x*73+cell.y*19+cell.x*cell.y*37+floori(float(cell.x)/5.0)*17+floori(float(cell.y)/5.0)*29,10)
		var stage := 0 if stage_roll==0 else (1 if stage_roll<4 else (2 if stage_roll<8 else 3))
		if stage==2 and family=="oak": return OAK_VARIANTS[v-1]
		if stage==2 and family=="pine": return PINE_VARIANTS[v-1]
		return "%s_%02d_age%d" % [family,v,stage]
	if family == "pine": return PINE_VARIANTS[posmod(cell.x*31+cell.y*47, PINE_VARIANTS.size())]
	if cell == Vector2i(2,0): return OAK_VARIANTS[0]
	return OAK_VARIANTS[posmod(cell.x*31+cell.y*47,OAK_VARIANTS.size())]

static func read_source(family: String) -> Dictionary:
	assert(family in ALL_VARIANTS)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://voxel3d/data/"+family+".json"))
	assert(data is Dictionary and is_equal_approx(float(data["voxel_size_m"]), UNIT) and data["up_axis"] == "Z")
	return data

static func v3(a: Array) -> Vector3:
	return Vector3(float(a[0]),float(a[1]),float(a[2]))

# Preserve the original right-handed Z-up -> Godot Y-up transform, including the ground pivot.
static func godot_axis(p: Vector3) -> Vector3:
	return Vector3(p.x,p.z,-p.y)

static func init_materials() -> void:
	if bark_material != null: return
	bark_material = StandardMaterial3D.new()
	bark_material.albedo_texture = preload("res://voxel3d/data/hybrid_oak_bark.png")
	bark_material.roughness = 1.0
	bark_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	bark_material.texture_repeat = true
	leaf_material = StandardMaterial3D.new()
	leaf_material.albedo_texture = preload("res://voxel3d/data/hybrid_oak_leaf.png")
	leaf_material.roughness = 1.0
	leaf_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	leaf_material.texture_repeat = false
	leaf_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	leaf_material.alpha_scissor_threshold = 0.5
	leaf_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	pine_leaf_material = leaf_material.duplicate() as StandardMaterial3D
	pine_leaf_material.albedo_texture = preload("res://voxel3d/data/hybrid_pine_leaf.png")
	for species: String in ["willow","birch"]:
		var bark := bark_material.duplicate() as StandardMaterial3D
		bark.albedo_texture = load("res://voxel3d/data/"+species+"_bark.png") as Texture2D
		var leaves := leaf_material.duplicate() as StandardMaterial3D
		leaves.albedo_texture = load("res://voxel3d/data/"+species+"_leaf.png") as Texture2D
		assert(bark.albedo_texture != null and leaves.albedo_texture != null)
		species_materials[species] = {"bark":bark,"leaf":leaves}

static func add_quad(tool: SurfaceTool, points: Array[Vector3], normal: Vector3, uv: Array[Vector2]) -> void:
	# Godot uses clockwise front-face winding (glTF uses counterclockwise).
	for j: int in [0,2,1,0,3,2]:
		tool.set_normal(godot_axis(normal))
		tool.set_uv(uv[j])
		tool.add_vertex(godot_axis(points[j]))

# Analytic AABB uses the same source coordinates and card math as source(),
# avoiding allocation of all 40 large mesh arrays during packaged startup.
static func wood_bounds(family: String) -> AABB:
	return wood_bounds_from_data(read_source(family))

static func wood_bounds_from_data(data: Dictionary) -> AABB:
	var first := true
	var box := AABB()
	for row: Array in data["wood_voxels"]:
		var pos := godot_axis(v3(row)*UNIT)
		var cell_box := AABB(pos-Vector3(0,0,UNIT),Vector3.ONE*UNIT)
		box = cell_box if first else box.merge(cell_box)
		first = false
	return box

static func bounds(family: String) -> AABB:
	var data := read_source(family)
	var box:=wood_bounds_from_data(data)
	for cluster: Dictionary in data["leaf_clusters"]:
		var anchor := v3(cluster["anchor_m"])
		var axis := v3(cluster["axis"]).normalized()
		var basis := axis.cross(Vector3(0,1,0)).normalized()
		var other := axis.cross(basis)
		var w := float(cluster["width_m"])
		var h := float(cluster["height_m"])
		for k: int in range(2):
			var t := float(cluster["rotation_rad"])+k*PI/2.0
			var u := basis*cos(t)+other*sin(t)
			for point: Vector3 in [anchor-u*w*0.5,anchor+u*w*0.5,anchor+u*w*0.5+axis*h,anchor-u*w*0.5+axis*h]:
				box=box.expand(godot_axis(point))
	return box

const PACKED_TREE_DIR := "res://voxel3d/baked/tree-source/"
static var packed_source_hits := 0
static var generated_source_hits := 0

static func packed_parts(family: String) -> Array[ArrayMesh]:
	var path := PACKED_TREE_DIR+family+".res"
	if not ResourceLoader.exists(path): return []
	var library := ResourceLoader.load(path,"MeshLibrary",ResourceLoader.CACHE_MODE_IGNORE) as MeshLibrary
	if library==null: return []
	var items := library.get_item_list()
	if not items.has(0) or not items.has(1): return []
	var wood := library.get_item_mesh(0) as ArrayMesh
	var foliage := library.get_item_mesh(1) as ArrayMesh
	if wood==null or foliage==null or wood.get_surface_count()!=1 or foliage.get_surface_count()!=1: return []
	# Generated files contain geometry only. Always use current source materials.
	init_materials()
	var species := "willow" if family.begins_with("willow_") else ("birch" if family.begins_with("birch_") else "")
	wood.surface_set_material(0,bark_material if species.is_empty() else species_materials[species]["bark"])
	foliage.surface_set_material(0,(pine_leaf_material if family.begins_with("pine_") else leaf_material) if species.is_empty() else species_materials[species]["leaf"])
	return [wood,foliage]

static func source(family: String) -> Dictionary:
	if cache.has(family): return cache[family]
	var parts := packed_parts(family)
	if parts.is_empty():
		parts=generate_parts(family)
		generated_source_hits+=1
	else:
		packed_source_hits+=1
	var full := ArrayMesh.new()
	for part: ArrayMesh in parts:
		full.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,part.surface_get_arrays(0))
		full.surface_set_material(full.get_surface_count()-1,part.surface_get_material(0))
	cache[family] = {"wood":parts[0],"foliage":parts[1],"full":full}
	return cache[family]

static func generate_parts(family: String) -> Array[ArrayMesh]:
	init_materials()
	var data := read_source(family)
	var cells: Dictionary = {}
	for row: Array in data["wood_voxels"]:
		cells[Vector3i(int(row[0]),int(row[1]),int(row[2]))] = true
	var species := "willow" if family.begins_with("willow_") else ("birch" if family.begins_with("birch_") else "")
	var leaves: StandardMaterial3D = (pine_leaf_material if family.begins_with("pine_") else leaf_material) if species.is_empty() else species_materials[species]["leaf"]
	var wood := build_wood(family,cells)
	var leaf_tool := SurfaceTool.new()
	leaf_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	leaf_tool.set_material(leaves)
	for cluster: Dictionary in data["leaf_clusters"]:
		var anchor := v3(cluster["anchor_m"])
		var axis := v3(cluster["axis"]).normalized()
		var basis := axis.cross(Vector3(0,1,0)).normalized()
		var other := axis.cross(basis)
		var w := float(cluster["width_m"])
		var h := float(cluster["height_m"])
		assert(int(cluster["planes"]) == 2)
		for k: int in range(2):
			var t := float(cluster["rotation_rad"]) + k*PI/2.0
			var u := basis*cos(t)+other*sin(t)
			var points: Array[Vector3] = [anchor-u*w*0.5, anchor+u*w*0.5, anchor+u*w*0.5+axis*h, anchor-u*w*0.5+axis*h]
			var uv: Array[Vector2] = [Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,0)]
			if species=="willow": uv=[Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1)]
			add_quad(leaf_tool, points, u.cross(axis), uv)
	leaf_tool.index()
	var foliage := leaf_tool.commit()
	return [wood,foliage]

# Shared mesher: standing and trimmed fallen cells have identical UVs/materials.
static func build_wood(family: String, cells: Dictionary) -> ArrayMesh:
	init_materials()
	var wood_tool := SurfaceTool.new()
	wood_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var species := "willow" if family.begins_with("willow_") else ("birch" if family.begins_with("birch_") else "")
	var bark: StandardMaterial3D = bark_material if species.is_empty() else species_materials[species]["bark"]
	wood_tool.set_material(bark)
	# One mask per plane. UVs are affine in source coordinates, so merging
	# coplanar rectangles retains exactly the original bark mapping and normals.
	for i: int in range(FACE_DIRS.size()):
		var n: Vector3i=FACE_DIRS[i]
		var axis: int=i/2
		var u: int=(axis+1)%3
		var v: int=(axis+2)%3
		var planes: Dictionary={}
		for cell: Vector3i in cells:
			if cells.has(cell+n): continue
			var layer: int=cell[axis]
			if not planes.has(layer): planes[layer]={}
			planes[layer][Vector2i(cell[u],cell[v])]=true
		for layer: int in planes:
			var mask: Dictionary=planes[layer]
			# Start in deterministic coordinate order to maximize rectangle runs.
			var keys: Array=mask.keys()
			keys.sort_custom(func(a: Vector2i,b: Vector2i)->bool: return a.y<b.y or (a.y==b.y and a.x<b.x))
			for q: Vector2i in keys:
				if not mask.has(q): continue
				var width:=1
				while mask.has(q+Vector2i(width,0)): width+=1
				var height:=1
				while true:
					var full:=true
					for x: int in range(width):
						if not mask.has(q+Vector2i(x,height)): full=false; break
					if not full: break
					height+=1
				for y: int in range(height):
					for x: int in range(width): mask.erase(q+Vector2i(x,y))
				var cell:=Vector3i.ZERO
				cell[axis]=layer; cell[u]=q.x; cell[v]=q.y
				var points: Array[Vector3]=[]
				var uv: Array[Vector2]=[]
				for offset: Vector3 in FACE_POINTS[i]:
					var p:=Vector3(cell)+offset
					p[u]=float(cell[u])+offset[u]*width
					p[v]=float(cell[v])+offset[v]*height
					points.append(p*UNIT)
					uv.append(Vector2((p.y if n.x!=0 else p.x)/(10.0 if species=="birch" else 8.0),-(p.z if n.z==0 else p.y)/(20.0 if species=="birch" else 12.0)))
				add_quad(wood_tool,points,Vector3(n),uv)
	wood_tool.index()
	return wood_tool.commit()

# Regression helper: verify every merged quad covers exactly the original unit
# faces once, with the original affine UVs, normal and winding.
static func wood_surface_matches(family: String,cells: Dictionary,mesh: ArrayMesh) -> bool:
	var expected: Dictionary={}
	for cell: Vector3i in cells:
		for i: int in range(6):
			if not cells.has(cell+FACE_DIRS[i]): expected[Vector4i(cell.x,cell.y,cell.z,i)]=true
	var arrays:=mesh.surface_get_arrays(0)
	var points: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	if indices.size()%6!=0 or indices.size()>expected.size()*6: return false
	for j: int in range(0,indices.size(),6):
		var normal:=normals[indices[j]]
		var source_normal:=Vector3i(roundi(normal.x),roundi(-normal.z),roundi(normal.y))
		var side:=FACE_DIRS.find(source_normal)
		if side<0: return false
		var axis: int=side/2
		var u: int=(axis+1)%3; var v: int=(axis+2)%3
		var lo:=Vector3i(2147483647,2147483647,2147483647)
		var hi:=Vector3i(-2147483647,-2147483647,-2147483647)
		for k: int in range(j,j+6):
			var index:=indices[k]
			var p:=points[index]/UNIT
			var source:=Vector3(p.x,-p.z,p.y)
			var cell:=Vector3i(roundi(source.x),roundi(source.y),roundi(source.z))
			if source.distance_to(Vector3(cell))>0.001 or normals[index].dot(normal)<0.999: return false
			var birch:=family.begins_with("birch_")
			var target_uv:=Vector2((source.y if source_normal.x!=0 else source.x)/(10.0 if birch else 8.0),-(source.z if source_normal.z==0 else source.y)/(20.0 if birch else 12.0))
			if target_uv.distance_to(uv[index])>0.001: return false
			lo=Vector3i(mini(lo.x,cell.x),mini(lo.y,cell.y),mini(lo.z,cell.z))
			hi=Vector3i(maxi(hi.x,cell.x),maxi(hi.y,cell.y),maxi(hi.z,cell.z))
		if lo[axis]!=hi[axis] or hi[u]<=lo[u] or hi[v]<=lo[v]: return false
		for k: int in [j,j+3]:
			var cross: Vector3=(points[indices[k+2]]-points[indices[k]]).cross(points[indices[k+1]]-points[indices[k]])
			if cross.normalized().dot(normal)<0.99: return false
			if absf(cross.length()/UNIT/UNIT-float((hi[u]-lo[u])*(hi[v]-lo[v])))>0.01: return false
		for y: int in range(lo[v],hi[v]):
			for x: int in range(lo[u],hi[u]):
				var cell:=Vector3i.ZERO
				cell[axis]=lo[axis]-(1 if source_normal[axis]>0 else 0)
				cell[u]=x; cell[v]=y
				var key:=Vector4i(cell.x,cell.y,cell.z,side)
				if not expected.has(key): return false
				expected.erase(key)
	return expected.is_empty()

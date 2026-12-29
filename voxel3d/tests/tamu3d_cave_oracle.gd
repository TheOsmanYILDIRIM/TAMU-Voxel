extends RefCounted
# Only this reference fixture loads native Voxel Tools.
const S=preload("res://voxel3d/scale.gd")
const Rules=preload("res://voxel3d/world_rules.gd")
const Generator=preload("res://voxel3d/terrain.gd")
const Backend=preload("res://voxel3d/tamu3d_cave_backend.gd")

func make_facts(seed_number: int,legacy: bool,page: Vector2i) -> RefCounted:
	var gen:=Generator.new()
	gen.configure(seed_number,true,{},legacy,page)
	return gen

func make_reference(source: RefCounted) -> Node3D:
	var root:=Node3D.new()
	var palette:=VoxelColorPalette.new()
	palette.set_color(0,Color(0,0,0,0))
	var colors: Array[Color]=Rules.COLORS.duplicate()
	if source.legacy: colors[3]=Color("#887957")
	for i: int in range(colors.size()): palette.set_color(i+1,colors[i])
	var mesher:=VoxelMesherCubes.new()
	mesher.palette=palette
	mesher.color_mode=VoxelMesherCubes.COLOR_SHADER_PALETTE
	mesher.greedy_meshing_enabled=true
	var mat:=Backend.material(source.legacy)
	mat.shader=preload("res://voxel3d/terrain.gdshader")
	# Same original shader and uniforms, not the candidate copy.
	for name: String in Backend.DETAILS: mat.set_shader_parameter(name,load("res://voxel3d/"+name+".png"))
	mat.set_shader_parameter("terrain_v4",not source.legacy)
	mat.set_shader_parameter("grass_detail_strength",1.0)
	mat.set_shader_parameter("grass_tile_metres",2.0)
	mesher.opaque_material=mat
	var terrain:=VoxelTerrain.new()
	terrain.name="Terrain"
	terrain.scale=Vector3.ONE*S.VOXEL_M
	terrain.bounds=AABB(Vector3(-160,0,-160),Vector3(320,32 if source.legacy else 64,320))
	terrain.mesh_block_size=32
	terrain.max_view_distance=512
	terrain.generator=source
	terrain.mesher=mesher
	terrain.stream=VoxelStreamMemory.new()
	terrain.generate_collisions=true
	terrain.collision_layer=1
	root.add_child(terrain)
	var viewer:=VoxelViewer.new()
	viewer.view_distance=100
	root.add_child(viewer)
	viewer.position=Vector3(0,3,0)
	# Exact original world.gd reference row-run water mesh.
	if not source.legacy:
		var data:=water_data_reference(source,{})
		if int(data.quads)>0:
			var arrays: Array=[]; arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX]=data.vertices; arrays[Mesh.ARRAY_COLOR]=data.colors; arrays[Mesh.ARRAY_NORMAL]=data.normals
			var mesh:=ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			var water:=MeshInstance3D.new(); water.mesh=mesh
			var material:=ShaderMaterial.new(); material.shader=preload("res://voxel3d/water.gdshader")
			water.material_override=material; water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(water)
	return root

func ready(root: Node3D,source: RefCounted) -> bool:
	var terrain: VoxelTerrain=root.get_node("Terrain")
	return terrain.is_area_meshed(AABB(Vector3(-150,0,-150),Vector3(300,source.height_limit(),300)))

static func sample_height(gen: RefCounted,delta: Dictionary,p: Vector2i) -> int:
	return clampi(gen.base_height(p)+int(delta.get(S.key(S.nav_from_voxel(p)),0)),1,gen.height_limit())

static func sample_fluid(gen: RefCounted,delta: Dictionary,p: Vector2i) -> int:
	return gen.fluid_at(p,sample_height(gen,delta,p))

static func sample_river_style(gen: RefCounted,delta: Dictionary,p: Vector2i) -> Color:
	var level := sample_fluid(gen,delta,p)
	var depth := clampf(float(absi(level)-sample_height(gen,delta,p)+1)/4.0,0.0,1.0)
	var edge := false
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if sample_fluid(gen,delta,p+d)!=level: edge=true
	return Color(depth,1.0 if edge else 0.0,1.0 if level<0 else 0.0)

static func water_data_reference(gen: RefCounted,delta: Dictionary) -> Dictionary:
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


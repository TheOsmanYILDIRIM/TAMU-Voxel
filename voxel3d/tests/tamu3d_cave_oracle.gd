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
	# Independent old water row-run algorithm (from world.gd reference).
	if not source.legacy:
		var vertices:=PackedVector3Array()
		var colors_fluid:=PackedColorArray()
		var normals:=PackedVector3Array()
		for z: int in range(-160,160):
			for x: int in range(-160,160):
				var p:=Vector2i(x,z)
				var height: int=source.height_at(p)
				var level: int=source.fluid_at(p,height)
				if level==Rules.NO_FLUID: continue
				var edge:=false
				for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
					if source.fluid_at(p+d,source.height_at(p+d))!=level: edge=true
				var color:=Color(clampf(float(absi(level)-height+1)/4.0,0,1),1.0 if edge else 0.0,1.0 if level<0 else 0.0)
				var y:=float(absi(level))*S.VOXEL_M+0.025
				var a:=Vector3(x*S.VOXEL_M,y,z*S.VOXEL_M)
				var b:=a+Vector3.RIGHT*S.VOXEL_M
				var c:=b+Vector3.BACK*S.VOXEL_M
				var d:=a+Vector3.BACK*S.VOXEL_M
				for point: Vector3 in [a,b,c,a,c,d]:
					vertices.append(point); colors_fluid.append(color); normals.append(Vector3.UP)
		if not vertices.is_empty():
			var arrays: Array=[]; arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX]=vertices; arrays[Mesh.ARRAY_COLOR]=colors_fluid; arrays[Mesh.ARRAY_NORMAL]=normals
			var mesh:=ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			var water:=MeshInstance3D.new(); water.mesh=mesh
			var material:=ShaderMaterial.new(); material.shader=preload("res://voxel3d/water.gdshader")
			water.material_override=material; water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(water)
	return root

func ready(root: Node3D,source: RefCounted) -> bool:
	var terrain: VoxelTerrain=root.get_node("Terrain")
	return terrain.is_area_meshed(AABB(Vector3(-150,0,-150),Vector3(300,source.height_limit(),300)))

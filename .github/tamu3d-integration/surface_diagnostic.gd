extends SceneTree
const Rules=preload("res://voxel3d/world_rules.gd")
const S=preload("res://voxel3d/scale.gd")
const DETAILS=["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"]
const SEED=20261205
var out: String
var shared: String
var candidate: bool
var stage: Node3D
var cam: Camera3D
var sun: DirectionalLight3D
var report: Dictionary={"cases":{},"measurements":{}}
var failures:=0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, desc: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+desc)

func choose_cases() -> Array:
	# Coarse Rules.raw scan selects real sectors; full post-hydrology metrics below.
	var rules:=Rules.new(1337)
	var high:=Vector2i.ZERO
	var coast:=Vector2i.ZERO
	var valley:=Vector2i.ZERO
	var best:=-1.0
	var coast_best:=-1.0
	var valley_best:=-1.0
	for z: int in range(-8,9):
		for x: int in range(-8,9):
			var k:=Vector2i(x,z)
			if k==Vector2i.ZERO: continue
			var hs: Array[float]=[]
			for dz: float in [-20.0,0.0,20.0]:
				for dx: float in [-20.0,0.0,20.0]:
					hs.append(rules.raw(x*64.0+dx,z*64.0+dz).x)
			var relief: float=hs.max()-hs.min()
			if hs.min()>0.0 and relief>best:
				best=relief; high=k
			if hs.min()<0.0 and hs.max()>0.0 and relief>coast_best:
				coast_best=relief; coast=k
			var depression: float=(hs[1]+hs[3]+hs[5]+hs[7])*0.25-hs[4]
			if hs[4]>0.0 and depression>valley_best:
				valley_best=depression; valley=k
	check(best>=0.0 and coast_best>=0.0 and valley_best>=0.0,"real varied sectors selected")
	var result: Array=[{"name":"origin","x":0,"z":0,"legacy":false},{"name":"ridge","x":high.x,"z":high.y,"legacy":false},{"name":"coast","x":coast.x,"z":coast.y,"legacy":false},{"name":"valley","x":valley.x,"z":valley.y,"legacy":false},{"name":"v3","x":0,"z":0,"legacy":true}]
	var f:=FileAccess.open(shared+"/cases.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(result))
	return result

func quantiles(values: Array[float]) -> Dictionary:
	values.sort()
	var n:=values.size()
	return {"min":values[0],"p05":values[int((n-1)*0.05)],"p50":values[int((n-1)*0.5)],"p95":values[int((n-1)*0.95)],"max":values[-1]}

func height_metrics(samples: PackedFloat32Array, n: int) -> Dictionary:
	var hs: Array[float]=[]
	var slopes: Array[float]=[]
	var relief: Array[float]=[]
	for z: int in range(n):
		for x: int in range(n):
			var y:=samples[z*n+x]
			check(is_finite(y),"finite height")
			hs.append(y)
			if x<n-1 and z<n-1:
				slopes.append(Vector2(samples[z*n+x+1]-y,samples[(z+1)*n+x]-y).length()/0.4)
			if x>=5 and z>=5 and x+5<n and z+5<n:
				var near: Array[float]=[y,samples[z*n+x-5],samples[z*n+x+5],samples[(z-5)*n+x],samples[(z+5)*n+x]]
				relief.append(near.max()-near.min())
	return {"height_m":quantiles(hs),"slope":quantiles(slopes),"relief_4m":quantiles(relief)}

func digest(data: PackedByteArray) -> String:
	var ctx:=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()

func rss() -> float:
	var f:=FileAccess.open("/proc/self/status",FileAccess.READ)
	while not f.eof_reached():
		var line:=f.get_line()
		if line.begins_with("VmRSS:"): return float(line.trim_prefix("VmRSS:").strip_edges().split(" ",false)[0])*1024.0
	return -1.0

func pose(center: Vector3,size: float,dir: Vector3) -> void:
	cam.size=size
	cam.position=center+dir
	cam.look_at(center,Vector3.FORWARD if absf(dir.normalized().dot(Vector3.UP))>0.99 else Vector3.UP)
	for i: int in range(4): await process_frame
	await RenderingServer.frame_post_draw

func snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image()
	check(im.save_png(out+"/"+tag+".png")==OK,"capture "+tag)

func measure(tag: String) -> void:
	for i: int in range(12):
		await process_frame
		await RenderingServer.frame_post_draw
	var times: Array[float]=[]
	var draws: Array[float]=[]
	var tris: Array[float]=[]
	var memory: Array[float]=[]
	for i: int in range(60):
		var t:=Time.get_ticks_usec()
		await process_frame
		await RenderingServer.frame_post_draw
		times.append((Time.get_ticks_usec()-t)/1000.0)
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		memory.append(rss())
	report.measurements[tag]={"frame_ms":quantiles(times),"draw":quantiles(draws),"tri":quantiles(tris),"rss_bytes":quantiles(memory)}
	await snap(tag)

func build_candidate(k: Vector2i, legacy: bool) -> Dictionary:
	var Source: GDScript=load("res://voxel3d/a2_terrain_sampler.gd")
	var Backend: GDScript=load("res://voxel3d/tamu3d_surface_backend.gd")
	var facts: Dictionary={}
	var dirs: Array[Vector2i]=[Vector2i.ZERO]
	if not legacy: dirs.append_array([Vector2i.LEFT,Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i(-1,-1)])
	for d: Vector2i in dirs:
		var src: Object=Source.new()
		src.call("configure",SEED,false,{},legacy,k+d)
		facts[k+d]=src
	var source: Object=facts[k]
	var page: Dictionary=Backend.prepare_page(facts,{},"surface",k,0)
	check(not page.is_empty(),"real surface page")
	var terrain: Node3D=Backend.new()
	terrain.set("origin_sector",k)
	terrain.set("integration_origin_locked",true)
	terrain.set("legacy_palette",legacy)
	terrain.set("native_collision_enabled",false)
	stage.add_child(terrain)
	terrain.call("set_camera",cam)
	terrain.call("set_view",Vector3(k.x*64.0,0,k.y*64.0),38.0,16.0)
	check(bool(terrain.call("publish_page",page)),"publish real surface")
	for i: int in range(8): await process_frame
	check(terrain.get("active").has(k),"active real surface")
	# Terrain-only: water drawing omitted equally, hydrology unchanged.
	for node: Node3D in terrain.get("water_nodes").values(): node.hide()
	return {"root":terrain,"source":source}

func build_oracle(k: Vector2i,legacy: bool,center: Vector3) -> Dictionary:
	var script: GDScript=load("res://voxel3d/terrain.gd")
	var source: Object=script.new()
	source.call("configure",SEED,false,{},legacy,k)
	var mat:=ShaderMaterial.new()
	mat.shader=load("res://voxel3d/terrain.gdshader")
	for name: String in DETAILS: mat.set_shader_parameter(name,load("res://voxel3d/"+name+".png"))
	mat.set_shader_parameter("grass_detail_strength",1.0)
	mat.set_shader_parameter("grass_tile_metres",2.0)
	mat.set_shader_parameter("terrain_v4",not legacy)
	var palette: Object=ClassDB.instantiate("VoxelColorPalette")
	palette.call("set_color",0,Color(0,0,0,0))
	var colors: Array[Color]=Rules.COLORS.duplicate()
	if legacy: colors[3]=Color("#887957")
	for i: int in range(colors.size()): palette.call("set_color",i+1,colors[i])
	var mesher: Object=ClassDB.instantiate("VoxelMesherCubes")
	mesher.set("palette",palette)
	mesher.set("color_mode",ClassDB.class_get_integer_constant("VoxelMesherCubes","COLOR_SHADER_PALETTE"))
	mesher.set("greedy_meshing_enabled",true)
	mesher.set("opaque_material",mat)
	var terrain: Node3D=ClassDB.instantiate("VoxelTerrain")
	terrain.scale=Vector3.ONE*0.2
	terrain.set("bounds",AABB(Vector3(-160,0,-160),Vector3(320,32 if legacy else Rules.MAX_Y,320)))
	terrain.set("mesh_block_size",S.MESH_SIZE)
	terrain.set("max_view_distance",208)
	terrain.set("generator",source)
	terrain.set("mesher",mesher)
	terrain.set("stream",ClassDB.instantiate("VoxelStreamMemory"))
	terrain.set("generate_collisions",false)
	stage.add_child(terrain)
	var viewer: Node3D=ClassDB.instantiate("VoxelViewer")
	viewer.set("view_distance",38)
	viewer.set("requires_collisions",false)
	stage.add_child(viewer)
	viewer.position=center
	var deadline:=Time.get_ticks_msec()+45000
	var area:=AABB(center/0.2-Vector3(60,8,60),Vector3(120,16,120))
	while not bool(terrain.call("is_area_meshed",area)) and Time.get_ticks_msec()<deadline: await process_frame
	check(bool(terrain.call("is_area_meshed",area)),"native oracle visible area meshed")
	for i: int in range(8): await process_frame
	return {"root":terrain,"source":source}

# Diagnostic shaders are assembled from the currently checked-in production shader.
# No changes to production render resources, A2 facts or runtime code.
func variant_shader(mode: String) -> Shader:
	var code:=FileAccess.get_file_as_string("res://voxel3d/tamu3d_surface.gdshader")
	if mode!="base":
		code=code.replace("varying vec3 v_camera_pos;","varying vec3 v_camera_pos;\nvarying vec3 a1_world_normal;")
		code=code.replace("\t\tv_vertex.y = h;","\t\tv_vertex.y = h;\n\t\tivec2 p=ivec2(round(UV));\n\t\tivec3 c0=get_index_coord(vec2(p));\n\t\tivec3 cx=get_index_coord(vec2(p)+vec2(1.0,0.0));\n\t\tivec3 cz=get_index_coord(vec2(p)+vec2(0.0,1.0));\n\t\tfloat h0=texelFetch(_height_maps,c0,0).r;\n\t\tfloat hx=cx.z<0 ? h0 : texelFetch(_height_maps,cx,0).r;\n\t\tfloat hz=cz.z<0 ? h0 : texelFetch(_height_maps,cz,0).r;\n\t\ta1_world_normal=normalize(vec3(h0-hx,_vertex_spacing,h0-hz));")
		code=code.replace("\t// Recover UVs\n\tvec2 uv = UV;\n\t//vec2 uv2 = UV2;\n\n\t// Lookup offsets, ID and blend weight\n\tconst vec3 offsets = vec3(0, 1, 2);\n\tvec2 index_id = floor(uv);\n\tvec2 weight = min(fract(uv), 1.0 - 1e-7);\n\tvec2 invert = 1.0 - weight;\n\tvec4 weights = vec4(\n\t\tinvert.x * weight.y, // 0\n\t\tweight.x * weight.y, // 1\n\t\tweight.x * invert.y, // 2\n\t\tinvert.x * invert.y  // 3\n\t);\n\n\tvec3 base_ddx = dFdxCoarse(v_vertex);\n\tvec3 base_ddy = dFdyCoarse(v_vertex);\n\t//vec4 base_derivatives = vec4(base_ddx.xz, base_ddy.xz);\n\t// Calculate the effective mipmap for regionspace, and if less than 0,\n\t// skip all extra lookups required for bilinear blend.\n\tfloat region_mip = log2(max(length(base_ddx.xz), length(base_ddy.xz)) * _vertex_density);\n\tbool bilerp = region_mip < 4.0;\n\n\tivec3 index[4];\n\t// control map lookups, used for some normal lookups as well\n\tindex[0] = get_index_coord(index_id + offsets.xy);\n\tindex[1] = get_index_coord(index_id + offsets.yy);\n\tindex[2] = get_index_coord(index_id + offsets.yx);\n\tindex[3] = get_index_coord(index_id + offsets.xx);\n\n\t// Terrain normals\n\tvec3 index_normal[4];\n\tfloat h[4];\n\t// allows additional derivatives, eg world noise, brush previews etc\n\tfloat u = 0.0;\n\tfloat v = 0.0;\n\n\t// Re-use index[] for the first lookups, skipping some math. 3 lookups\n\th[3] = texelFetch(_height_maps, index[3], 0).r; // 0 (0,0)\n\th[2] = texelFetch(_height_maps, index[2], 0).r; // 1 (1,0)\n\th[0] = texelFetch(_height_maps, index[0], 0).r; // 2 (0,1)\n\tindex_normal[3] = normalize(vec3(h[3] - h[2] + u, _vertex_spacing, h[3] - h[0] + v));\n\n\t// Set flat world normal - overriden if bilerp is true\n\tvec3 w_normal = index_normal[3];\n\n\t// Branching smooth normals must be done seperatley for correct normals at all 4 index ids\n\tif (bilerp) {\n\t\t// 5 lookups\n\t\t// Fetch the additional required height values for smooth normals\n\t\th[1] = texelFetch(_height_maps, index[1], 0).r; // 3 (1,1)\n\t\tfloat h_4 = texelFetch(_height_maps, get_index_coord(index_id + offsets.yz), 0).r; // 4 (1,2)\n\t\tfloat h_5 = texelFetch(_height_maps, get_index_coord(index_id + offsets.zy), 0).r; // 5 (2,1)\n\t\tfloat h_6 = texelFetch(_height_maps, get_index_coord(index_id + offsets.zx), 0).r; // 6 (2,0)\n\t\tfloat h_7 = texelFetch(_height_maps, get_index_coord(index_id + offsets.xz), 0).r; // 7 (0,2)\n\n\t\t// Calculate the normal for the remaining index ids.\n\t\tindex_normal[0] = normalize(vec3(h[0] - h[1] + u, _vertex_spacing, h[0] - h_7 + v));\n\t\tindex_normal[1] = normalize(vec3(h[1] - h_5 + u, _vertex_spacing, h[1] - h_4 + v));\n\t\tindex_normal[2] = normalize(vec3(h[2] - h_6 + u, _vertex_spacing, h[2] - h[1] + v));\n\n\t\t// Set interpolated world normal\n\t\tw_normal =\n\t\t\tindex_normal[0] * weights[0] +\n\t\t\tindex_normal[1] * weights[1] +\n\t\t\tindex_normal[2] * weights[2] +\n\t\t\tindex_normal[3] * weights[3] ;\n\t}\n\n","\tvec3 w_normal=normalize(a1_world_normal);\n\n")
	if mode=="blend":
		code=code.replace("\tvec3 authored=palette_color(terrain_id);\n\t// Preserve the original V3 grass-only detail behavior. V4 samples a\n\t// single world-space detail texture per material (two only for ores).\n\tfloat detail_factor=1.0;\n\tbool grass_top=top>0.99 && (terrain_id==1.0 || terrain_id==6.0 || terrain_id==8.0);\n\tvec3 n=abs(world_normal);\n\tvec2 detail_uv=world_pos.xz;\n\tif(n.x>0.9) detail_uv=world_pos.zy;\n\telse if(n.z>0.9) detail_uv=world_pos.xy;\n\tfloat detail=128.0/255.0;\n\tfloat strength=0.0;\n\tif (!diagnostic_simple && grass_detail_strength>0.0 && grass_top) {\n\t\tdetail=texture(grass_detail,world_pos.xz/grass_tile_metres).r;\n\t\tstrength=grass_detail_strength;\n\t} else if (!diagnostic_simple && terrain_v4) {\n\t\tif (terrain_id==1.0 || terrain_id==2.0 || terrain_id==6.0 || terrain_id==7.0 || terrain_id==8.0) {\n\t\t\tdetail=texture(soil_detail,detail_uv/1.2).r;\n\t\t\tstrength=0.95;\n\t\t} else if (terrain_id==4.0 || terrain_id==9.0) {\n\t\t\tdetail=texture(mud_detail,detail_uv/1.2).r;\n\t\t\tstrength=0.85;\n\t\t} else if (terrain_id==10.0) {\n\t\t\tdetail=texture(sand_detail,detail_uv/1.4).r;\n\t\t\tstrength=0.95;\n\t\t} else if (terrain_id==11.0) {\n\t\t\tdetail=texture(gravel_detail,detail_uv/0.8).r;\n\t\t\tstrength=1.0;\n\t\t} else if (terrain_id==16.0) {\n\t\t\tdetail=texture(moss_detail,detail_uv/1.0).r;\n\t\t\tstrength=1.0;\n\t\t} else if (terrain_id==22.0 || terrain_id==24.0) {\n\t\t\tdetail=texture(snow_detail,detail_uv/1.4).r;\n\t\t\tstrength=terrain_id==22.0 ? 0.80 : 0.55;\n\t\t} else if (terrain_id==23.0) {\n\t\t\tdetail=texture(ice_detail,detail_uv/1.2).r;\n\t\t\tstrength=0.90;\n\t\t} else if (terrain_id==3.0 || terrain_id==5.0 || (terrain_id>=12.0 && terrain_id<=15.0) || (terrain_id>=17.0 && terrain_id<=21.0)) {\n\t\t\tdetail=texture(rock_detail,detail_uv/0.7).r;\n\t\t\tstrength=0.65;\n\t\t\tif (terrain_id>=17.0 && terrain_id<=21.0) {\n\t\t\t\tfloat coverage=texture(ore_mask,detail_uv/0.7).r;\n\t\t\t\tvec3 host=vec3(82.0,84.0,94.0)/255.0;\n\t\t\t\t// The existing ID palette is the mineral tint, not the host rock.\n\t\t\t\tauthored=mix(host,authored,coverage);\n\t\t\t}\n\t\t}\n\t}\n\tdetail_factor=1.0+strength*2.0*(detail-128.0/255.0);\n\tvec3 matte=OUTPUT_IS_SRGB ? palette_color(terrain_id) : pow(palette_color(terrain_id),vec3(2.2));\n\tif (terrain_id>=17.0 && terrain_id<=21.0) matte=OUTPUT_IS_SRGB ? authored : pow(authored,vec3(2.2));\n","\tvec3 matte=a1_mix(v_vertex.xz,terrain_id,world_pos,world_normal,top);\n")
		code=code.replace("*detail_factor;\n\tif(terrain_id==25.0)",";\n\tif(terrain_id==25.0)")
		code=code.replace("void fragment() {","bool a1_natural(float id) {\n return (id>=1.0 && id<=6.0) || (id>=8.0 && id<=16.0);\n}\n// Evaluate exactly the same authored palette and detail for each selected ID.\nvec3 a1_material(float terrain_id, vec3 world_pos,vec3 world_normal,float top) {\n\tvec3 authored=palette_color(terrain_id);\n\t// Preserve the original V3 grass-only detail behavior. V4 samples a\n\t// single world-space detail texture per material (two only for ores).\n\tfloat detail_factor=1.0;\n\tbool grass_top=top>0.99 && (terrain_id==1.0 || terrain_id==6.0 || terrain_id==8.0);\n\tvec3 n=abs(world_normal);\n\tvec2 detail_uv=world_pos.xz;\n\tif(n.x>0.9) detail_uv=world_pos.zy;\n\telse if(n.z>0.9) detail_uv=world_pos.xy;\n\tfloat detail=128.0/255.0;\n\tfloat strength=0.0;\n\tif (!diagnostic_simple && grass_detail_strength>0.0 && grass_top) {\n\t\tdetail=texture(grass_detail,world_pos.xz/grass_tile_metres).r;\n\t\tstrength=grass_detail_strength;\n\t} else if (!diagnostic_simple && terrain_v4) {\n\t\tif (terrain_id==1.0 || terrain_id==2.0 || terrain_id==6.0 || terrain_id==7.0 || terrain_id==8.0) {\n\t\t\tdetail=texture(soil_detail,detail_uv/1.2).r;\n\t\t\tstrength=0.95;\n\t\t} else if (terrain_id==4.0 || terrain_id==9.0) {\n\t\t\tdetail=texture(mud_detail,detail_uv/1.2).r;\n\t\t\tstrength=0.85;\n\t\t} else if (terrain_id==10.0) {\n\t\t\tdetail=texture(sand_detail,detail_uv/1.4).r;\n\t\t\tstrength=0.95;\n\t\t} else if (terrain_id==11.0) {\n\t\t\tdetail=texture(gravel_detail,detail_uv/0.8).r;\n\t\t\tstrength=1.0;\n\t\t} else if (terrain_id==16.0) {\n\t\t\tdetail=texture(moss_detail,detail_uv/1.0).r;\n\t\t\tstrength=1.0;\n\t\t} else if (terrain_id==22.0 || terrain_id==24.0) {\n\t\t\tdetail=texture(snow_detail,detail_uv/1.4).r;\n\t\t\tstrength=terrain_id==22.0 ? 0.80 : 0.55;\n\t\t} else if (terrain_id==23.0) {\n\t\t\tdetail=texture(ice_detail,detail_uv/1.2).r;\n\t\t\tstrength=0.90;\n\t\t} else if (terrain_id==3.0 || terrain_id==5.0 || (terrain_id>=12.0 && terrain_id<=15.0) || (terrain_id>=17.0 && terrain_id<=21.0)) {\n\t\t\tdetail=texture(rock_detail,detail_uv/0.7).r;\n\t\t\tstrength=0.65;\n\t\t\tif (terrain_id>=17.0 && terrain_id<=21.0) {\n\t\t\t\tfloat coverage=texture(ore_mask,detail_uv/0.7).r;\n\t\t\t\tvec3 host=vec3(82.0,84.0,94.0)/255.0;\n\t\t\t\t// The existing ID palette is the mineral tint, not the host rock.\n\t\t\t\tauthored=mix(host,authored,coverage);\n\t\t\t}\n\t\t}\n\t}\n\tdetail_factor=1.0+strength*2.0*(detail-128.0/255.0);\n\tvec3 matte=OUTPUT_IS_SRGB ? palette_color(terrain_id) : pow(palette_color(terrain_id),vec3(2.2));\n\tif (terrain_id>=17.0 && terrain_id<=21.0) matte=OUTPUT_IS_SRGB ? authored : pow(authored,vec3(2.2));\n\n return matte*detail_factor;\n}\nvec3 a1_mix(vec2 pos,float center_id,vec3 world_pos,vec3 world_normal,float top) {\n vec3 primary=a1_material(center_id,world_pos,world_normal,top);\n if (!a1_natural(center_id)) return primary;\n // Sample categorical IDs on a 60cm global grid, never interpolate ID values.\n vec2 jitter=vec2(soft_noise(world_pos.xz*2.1),soft_noise(world_pos.xz*2.1+vec2(17.0,11.0)))-0.5;\n vec2 q=(world_pos.xz+jitter*0.14)/0.6;\n vec2 p=floor(q); vec2 t=fract(q);\n t=t*t*(3.0-2.0*t);\n vec4 w=vec4((1.0-t.x)*(1.0-t.y),t.x*(1.0-t.y),(1.0-t.x)*t.y,t.x*t.y);\n vec2 origin=a1_origin_m;\n vec4 ids=vec4(a1_id(p*0.6-origin),a1_id((p+vec2(1.0,0.0))*0.6-origin),a1_id((p+vec2(0.0,1.0))*0.6-origin),a1_id((p+1.0)*0.6-origin));\n float second=center_id;\n float strongest=0.0;\n for(int i=0;i<4;i++){\n  if(ids[i]!=center_id && a1_natural(ids[i]) && w[i]>strongest){second=ids[i]; strongest=w[i];}\n }\n if(second==center_id) return primary;\n float amount=0.0;\n for(int i=0;i<4;i++){if(ids[i]==second) amount+=w[i];}\n return mix(primary,a1_material(second,world_pos,world_normal,top),amount);\n}\n\nvoid fragment() {")
	var shader:=Shader.new()
	shader.code=code
	return shader

func set_variant(backend: Node3D,shader: Shader,legacy: bool) -> void:
	var native: Node3D=backend.get("terrain")
	var mat: Object=native.get("material")
	mat.set("shader_override",shader)
	for name: String in DETAILS: mat.call("set_shader_param",name,load("res://voxel3d/"+name+".png"))
	mat.call("set_shader_param","terrain_v4",not legacy)
	mat.call("set_shader_param","diagnostic_simple",false)
	mat.call("set_shader_param","grass_detail_strength",1.0)
	mat.call("set_shader_param","grass_tile_metres",2.0)
	backend.call("_refresh_materials")
	for i: int in range(4): await process_frame

func run() -> void:
	out=OS.get_environment("SURFACE_DIAG_OUTPUT")
	shared=OS.get_environment("SURFACE_DIAG_SHARED")
	candidate=ClassDB.class_exists("Terrain3D")
	check(candidate!=ClassDB.class_exists("VoxelTerrain"),"one native extension")
	var cases: Array=choose_cases() if candidate else JSON.parse_string(FileAccess.get_file_as_string(shared+"/cases.json"))
	var shaders: Dictionary={}
	if candidate:
		for mode: String in ["base","vertex","blend"]: shaders[mode]=variant_shader(mode)
	for item: Dictionary in cases:
		var k:=Vector2i(int(item.x),int(item.z))
		var legacy: bool=item.legacy
		var tag: String=item.name
		stage=Node3D.new()
		root.add_child(stage)
		var env:=WorldEnvironment.new()
		env.environment=Environment.new()
		env.environment.background_mode=Environment.BG_COLOR
		env.environment.background_color=Color("#797c80")
		env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color=Color("#e0dfca")
		env.environment.ambient_light_energy=0.62
		stage.add_child(env)
		sun=DirectionalLight3D.new()
		sun.rotation_degrees=Vector3(-60,-40,0)
		sun.light_color=Color("#fff0d5")
		sun.light_energy=0.82
		sun.shadow_enabled=true
		sun.directional_shadow_max_distance=28.0
		stage.add_child(sun)
		cam=Camera3D.new()
		cam.projection=Camera3D.PROJECTION_ORTHOGONAL
		stage.add_child(cam)
		cam.current=true
		var initial_y:=12.0
		if not candidate:
			var c: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(shared+"/candidate/report.json"))
			initial_y=float(c.cases[tag].center_y)
		var info: Dictionary
		if candidate: info=await build_candidate(k,legacy)
		else: info=await build_oracle(k,legacy,Vector3(0,initial_y,0))
		var src: Object=info.source
		var center:=Vector3(0,float(src.call("base_height",Vector2i.ZERO))*0.2,0)
		var terrain: Node3D=info.root
		var base: PackedByteArray=src.get("base_levels")
		var ids: PackedByteArray=src.get("land_types")
		var raw:=PackedFloat32Array()
		var gameplay:=PackedFloat32Array()
		var render:=PackedFloat32Array()
		var n:=151
		for z: int in range(n):
			for x: int in range(n):
				var p:=Vector2i(-150+x*2,-150+z*2)
				var point:=Vector3((p.x+0.5)*0.2,0,(p.y+0.5)*0.2)
				gameplay.append(float(src.call("base_height",p))*0.2)
				if candidate:
					raw.append(float(src.call("raw_height_m",p)))
					render.append(float(terrain.call("visual_height",point+Vector3(k.x*64.0,0,k.y*64.0))))
		var stats: Dictionary={"sector":[k.x,k.y],"legacy":legacy,"center_y":center.y,"base_sha":digest(base),"id_sha":digest(ids),"gameplay":height_metrics(gameplay,n)}
		if candidate:
			stats["raw"]=height_metrics(raw,n)
			stats["actual_native_render"]=height_metrics(render,n)
		report.cases[tag]=stats
		for height: int in [960,1200]:
			root.size=Vector2i(540,height)
			for i: int in range(4): await process_frame
			check(root.get_visible_rect().size.is_equal_approx(Vector2(540,height)),"exact viewport")
			for zoom: float in [14.0,24.0]:
				var name:=tag+"-"+str(height)+"-"+str(int(zoom))
				await pose(center,zoom,Vector3(17,17.4,17))
				await measure(name+"-normal")
				if candidate and tag in ["origin","ridge","coast"]:
					for mode: String in ["vertex","blend","base"]:
						await set_variant(terrain,shaders[mode],legacy)
						await measure(name+"-trial-"+mode)
				if tag=="ridge" or tag=="coast":
					sun.shadow_enabled=false
					await measure(name+"-no-shadow")
					sun.shadow_enabled=true
			if height==960:
				for i: int in range(4):
					var dir:=Vector3(17,17.4,17).rotated(Vector3.UP,float(i)*PI*0.5)
					await pose(center,24.0,dir)
					await snap(tag+"-yaw"+str(i))
				await pose(center,24.0,Vector3(0,40,0))
				await snap(tag+"-top")
				await pose(center,24.0,Vector3(35,8,35))
				await snap(tag+"-low")
				if candidate and tag in ["origin","ridge","coast"]:
					await set_variant(terrain,shaders["blend"],legacy)
					await snap(tag+"-blend-low")
					await pose(center,24.0,Vector3(0,40,0))
					await snap(tag+"-blend-top")
					for yaw: int in range(4):
						await pose(center,24.0,Vector3(17,17.4,17).rotated(Vector3.UP,float(yaw)*PI*0.5))
						await snap(tag+"-blend-yaw"+str(yaw))
					await set_variant(terrain,shaders["base"],legacy)
		stage.queue_free()
		await process_frame
		await process_frame
	report["candidate"]=candidate
	report["failures"]=failures
	var f:=FileAccess.open(out+"/report.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(report,"  "))
	print("SURFACE_DIAG_REPORT ",JSON.stringify(report))
	print("SURFACE_DIAG_OK" if failures==0 else "SURFACE_DIAG_FAILED")
	quit(0 if failures==0 else 1)

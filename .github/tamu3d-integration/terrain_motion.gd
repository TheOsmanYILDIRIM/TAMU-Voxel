extends SceneTree
const Runtime=preload("res://voxel3d/tamu3d_runtime.gd")
const Source=preload("res://voxel3d/a2_terrain_sampler.gd")
const SEED=20261205
const RIDGE=Vector2i(-2,6)
const EAST=Vector2i(-1,6)
const DETAILS=["grass_detail","rock_detail","soil_detail","sand_detail","mud_detail","gravel_detail","moss_detail","ore_mask","snow_detail","ice_detail"]
class FactsPage extends Node3D:
	var sector: Vector2i
	var generator: Source
	var heights: Dictionary={}
var stage: Node3D
var cam: Camera3D
var runtime: Runtime
var out: String
var failures:=0
var rows: Dictionary={}
var facts: Dictionary={}
var base: Dictionary={}
var debug_shader: Shader
var ordinary_shader: Shader
var scale_shader: Shader
func _initialize() -> void: call_deferred("run")
func check(ok: bool,label: String) -> void:
	if not ok:
		failures+=1
		push_error("INTEGRATION_FAIL "+label)
func digest(bytes: PackedByteArray) -> String:
	var ctx:=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()
func world_offset(k: Vector2i) -> Vector3:
	return Vector3(k.x*64.0,0,k.y*64.0)
func frame_at(origin: Vector2i, at: Vector3, view: Vector3, direction: Vector3, zoom: float) -> void:
	cam.size=zoom
	var local:=view-world_offset(origin)
	cam.position=local+direction
	cam.look_at(local,Vector3.FORWARD if absf(direction.normalized().dot(Vector3.UP))>0.99 else Vector3.UP)
	runtime.set_frame(origin,at-world_offset(origin),38.0,40.0,cam,false)
	for i: int in range(6): await process_frame
func set_shader(shader: Shader, mode: int=0) -> void:
	var mat: Object=runtime.surface.terrain.get("material")
	mat.set("shader_override",shader)
	for name: String in DETAILS: mat.call("set_shader_param",name,load("res://voxel3d/"+name+".png"))
	mat.call("set_shader_param","terrain_v4",true)
	mat.call("set_shader_param","diagnostic_simple",false)
	mat.call("set_shader_param","grass_detail_strength",1.0)
	mat.call("set_shader_param","grass_tile_metres",2.0)
	runtime.surface._refresh_materials()
	if shader==debug_shader: mat.call("set_shader_param","a1_probe_mode",mode)
	for node: Node3D in runtime.surface.water_nodes.values(): node.visible=shader==ordinary_shader
	for i: int in range(4): await process_frame
func snap(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image()
	check(im.save_png(out+"/"+tag+".png")==OK,"capture "+tag)
func data_snapshot() -> Dictionary:
	var result: Dictionary={}
	for key: Vector2i in [RIDGE,EAST]:
		var src: Source=facts[key]
		var page: Dictionary=runtime.surface.pages[key]
		var bytes:=PackedByteArray()
		for buf: PackedFloat32Array in page.region_heights: bytes.append_array(buf.to_byte_array())
		var native_bytes:=PackedByteArray()
		if runtime.surface.active.has(key):
			var native: Dictionary=runtime.surface.terrain.get("data").call("get_regions_all")
			var loc: Vector2i=(key-runtime.surface.origin_sector)*2-Vector2i.ONE
			for z: int in range(2):
				for x: int in range(2):
					var region: Object=native.get(loc+Vector2i(x,z))
					check(region!=null,"native region exists")
					if region!=null:
						var im: Image=region.get("height_map")
						native_bytes.append_array(im.get_data())
		var row: Dictionary={"base":digest(src.base_levels),"raw":digest(src.raw_levels_m.to_byte_array()),"ids":digest(src.land_types),"render_ids":digest(page.ids),"region_buffers":digest(bytes),"native_maps":digest(native_bytes)}
		if not native_bytes.is_empty(): check(bytes==native_bytes,"native uploaded height bytes "+str(key))
		result[str(key)]=row
	return result
func sample_points() -> Array:
	var out_rows: Array=[]
	for x: float in [-12.25,-4.25,0.25,4.25,12.25,30.75,31.75,32.25,33.25,40.25]:
		var point:=world_offset(RIDGE)+Vector3(x,0,0.25)
		var key:=RIDGE if x<32.0 else EAST
		var p:=Vector2i(floori((point.x-key.x*64.0)/0.2),floori((point.z-key.y*64.0)/0.2))
		var src: Source=facts[key]
		var level:=src.base_height(p)
		var h:=runtime.render_height(point)
		check(is_finite(h),"native sample finite "+str(x))
		out_rows.append({"point":str(point),"raw":src.raw_height_m(p),"gameplay":level*0.2,"id":src.surface_type(p,level),"native_data_height":h})
	return out_rows
func record(tag: String) -> void:
	var f:=data_snapshot()
	var samples:=sample_points()
	rows[tag]={"maps":f,"samples":samples,"origin":str(runtime.origin),"anchor":str(runtime.anchor),"focus":str(runtime.surface.focus.position),"camera":str(cam.position),"stats":runtime.surface.statistics()}
	check(f==base.maps and samples==base.samples,"fixed facts and native heights "+tag)
func timed(tag: String) -> void:
	for i: int in range(8): await RenderingServer.frame_post_draw
	var times: Array[float]=[]
	var tris: Array[float]=[]
	var draws: Array[float]=[]
	for i: int in range(45):
		var began:=Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		times.append(float(Time.get_ticks_usec()-began)/1000.0)
		tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	times.sort(); tris.sort(); draws.sort()
	rows[tag]={"p50":times[22],"p95":times[42],"tri_p50":tris[22],"draw_p50":draws[22],"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC)}
	
func trial_mesh(size_value: int,center: Vector3) -> void:
	# Native clipmap topology remains stitched, morph unchanged. Only trial
	# mesh extent changes, never production; 0.5m spacing and 4 LOD preserved.
	var native:=runtime.surface.terrain
	native.set("mesh_size",size_value)
	check(int(native.get("mesh_size"))==size_value and int(native.get("mesh_lods"))==4 and is_equal_approx(float(native.get("vertex_spacing")),0.5),"native mesh trial settings")
	var prefix:="mesh"+str(size_value)
	await frame_at(RIDGE,center,center,Vector3(17,17.4,17),24.0)
	await set_shader(ordinary_shader)
	await timed(prefix+"-24")
	await snap(prefix+"-normal")
	for mode: int in [1,2,3,4]:
		await set_shader(debug_shader,mode)
		for x: float in [0.0,12.0,24.0,0.0]:
			var at:=center+Vector3(x,0,0)
			await frame_at(RIDGE,at,center,Vector3.UP*60,24.0)
			await snap(prefix+"-probe"+str(mode)+"-"+str(x)+("-return" if x==0.0 and rows.has(prefix+"-seen-"+str(mode)) else ""))
			rows[prefix+"-seen-"+str(mode)]=true
	await set_shader(ordinary_shader)
	for zoom: float in [14.0,24.0]:
		for yaw: int in range(4):
			await frame_at(RIDGE,center,center,Vector3(17,17.4,17).rotated(Vector3.UP,float(yaw)*PI*0.5),zoom)
			await snap(prefix+"-"+str(int(zoom))+"-yaw"+str(yaw))
		await frame_at(RIDGE,center,center,Vector3.UP*60,zoom)
		await snap(prefix+"-"+str(int(zoom))+"-top")
	var seam:=world_offset(RIDGE)+Vector3(32.0,center.y,0.0)
	await frame_at(RIDGE,seam,seam,Vector3.UP*60,24.0)
	await snap(prefix+"-seam")
	# Native coordinate rebase creates a new object at stock mesh32, so set
	# the trial extent on that object again; verify retained facts exactly.
	await frame_at(EAST,seam,seam,Vector3.UP*60,24.0)
	runtime.surface.terrain.set("mesh_size",size_value)
	for i: int in range(8): await process_frame
	await snap(prefix+"-seam-rebased")
	record(prefix+"-rebase")
	await frame_at(RIDGE,center,center,Vector3.UP*60,24.0)

func run() -> void:
	out=OS.get_environment("MOTION_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	stage=Node3D.new()
	root.add_child(stage)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(1,0,1)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color("#e0dfca")
	env.environment.ambient_light_energy=0.62
	stage.add_child(env)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-66,-40,0)
	sun.light_color=Color("#fff0d5")
	sun.light_energy=0.82
	sun.shadow_enabled=true
	sun.directional_shadow_max_distance=28.0
	stage.add_child(sun)
	cam=Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.current=true
	stage.add_child(cam)
	runtime=Runtime.new()
	stage.add_child(runtime)
	runtime.configure(SEED,false,false,RIDGE)
	runtime.set_frame(RIDGE,Vector3.ZERO,38,40,cam,false)
	# Generate exactly the real 2 pages and their cardinal/NW halos, not a whole game.
	var needed: Dictionary={}
	for k: Vector2i in [RIDGE,EAST]:
		for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(-1,-1)]: needed[k+d]=true
	for k: Vector2i in needed:
		var src:=Source.new()
		check(src.configure_cached(SEED,false,{},false,k,runtime.cache,runtime.cache.epoch()),"immutable facts "+str(k))
		facts[k]=src
	for k: Vector2i in [RIDGE,EAST]:
		var page:=FactsPage.new()
		page.sector=k
		page.generator=facts[k]
		stage.add_child(page)
		runtime.register_page(page)
	var center:=world_offset(RIDGE)+Vector3(0,float(facts[RIDGE].base_height(Vector2i.ZERO))*0.2,0)
	cam.position=center-world_offset(RIDGE)+Vector3.UP*60
	cam.look_at(center-world_offset(RIDGE),Vector3.FORWARD)
	runtime.set_frame(RIDGE,center-world_offset(RIDGE),38,40,cam,true)
	var deadline:=Time.get_ticks_msec()+120000
	while Time.get_ticks_msec()<deadline:
		if runtime.surface.active.has(RIDGE) and runtime.surface.active.has(EAST) and runtime.worker==null and runtime.pending_surface.is_empty() and runtime.surface.queue.is_empty(): break
		await process_frame
	check(runtime.surface.active.has(RIDGE) and runtime.surface.active.has(EAST) and runtime.errors.is_empty(),"two native pages settled")
	if failures>0:
		quit(1)
		return
	base={"maps":data_snapshot(),"samples":sample_points()}
	ordinary_shader=load("res://voxel3d/tamu3d_surface.gdshader")
	var code:=ordinary_shader.code
	check(code.contains("ROUGHNESS=1.0;") and code.contains("render_mode blend_mix"),"exact shader instrumentation anchors")
	# Only the diagnostic output changes. The actual vertex/morph and UV logic are unchanged.
	code=code.replace("render_mode blend_mix","render_mode unshaded,blend_mix")
	code=code.replace("varying vec3 a1_world_normal;","varying vec3 a1_world_normal;\nvarying float a1_probe_scale;")
	code=code.replace("float scale = MODEL_MATRIX[0][0];","float scale = MODEL_MATRIX[0][0]; a1_probe_scale=scale;")
	code=code.replace("uniform bool terrain_v4=false;","uniform int a1_probe_mode=0;\nuniform bool terrain_v4=false;")
	code=code.replace("ROUGHNESS=1.0;","ROUGHNESS=1.0;\n if(a1_probe_mode==1){ float q=floor(v_vertex.y*1000.0+0.5); ALBEDO=vec3(floor(q/256.0),mod(q,256.0),0.0)/255.0; } else if(a1_probe_mode==2){ ALBEDO=world_normal*0.5+0.5; } else if(a1_probe_mode==3){ ALBEDO=vec3(terrain_id/255.0,0.0,0.0); } else if(a1_probe_mode==4){ ALBEDO=vec3(a1_probe_scale/4.0,0.0,0.0); }")
	debug_shader=Shader.new()
	debug_shader.code=code
	# Repeat actual matched renderer with unmodified shader math. An explicit
	# fixed focus control isolates camera-only changes from moving clipmap.
	await set_shader(debug_shader,1)
	await frame_at(RIDGE,center,center,Vector3.UP*60,24.0)
	await snap("fixed-focus-start")
	for i: int in range(60): await process_frame
	await snap("fixed-focus-wait")
	for size_value: int in [32,64,128]:
		await trial_mesh(size_value,center)
	var f:=FileAccess.open(out+"/report.json",FileAccess.WRITE)
	f.store_string(JSON.stringify({"failures":failures,"base":base,"observations":rows,"runtime":runtime.statistics()}))
	print("TAMU_MOTION_FAILURES=",failures)
	stage.free()
	quit(0 if failures==0 else 1)
